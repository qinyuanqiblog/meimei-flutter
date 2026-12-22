import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/adaptive/adaptive_scope.dart';
import '../../core/adaptive/form_factor.dart';
import '../../core/adaptive/orientation_policy.dart';
import '../../core/device/device_control.dart';
import '../../core/theme/meimei_palette.dart';
import '../../data/models/movie_models.dart';
import '../../data/movie_api.dart';
import '../../state/history_store.dart';
import '../../state/player_settings_store.dart';
import '../../state/skip_markers_store.dart';
import 'dlna_cast.dart';
import 'player_clock.dart';
import 'player_thumb_shape.dart';

const _aspectPrefsKey = 'meimei_player_aspect';

/// Cinema player: Bilibili-like chrome, H5-like skip UX.
class MeimeiPlayer extends StatefulWidget {
  const MeimeiPlayer({
    super.key,
    required this.movie,
    required this.sources,
    required this.sourceIndex,
    required this.episode,
    required this.onSourceChanged,
    required this.onEpisodeChanged,
    this.onOpenSourceSheet,
    this.onRegisterCast,
    this.onRegisterPause,
    this.fillsAvailable = false,
  });

  final Movie movie;
  final List<PlaySource> sources;
  final int sourceIndex;
  final int episode;
  final ValueChanged<int> onSourceChanged;
  final ValueChanged<int> onEpisodeChanged;
  final VoidCallback? onOpenSourceSheet;

  /// Parent (e.g. detail dock) can bind a cast action without GlobalKey.
  final void Function(Future<void> Function() cast)? onRegisterCast;

  /// Parent can pause local playback (e.g. trailer dialog) without GlobalKey.
  final void Function(Future<void> Function() pause)? onRegisterPause;

  /// When true, expand to parent constraints (tablet landscape split / dock).
  final bool fillsAvailable;

  @override
  State<MeimeiPlayer> createState() => _MeimeiPlayerState();
}

enum _DragGesture { none, seek, volume, brightness }

enum _SleepMode { off, m15, m30, m60, endOfEpisode }

extension on _SleepMode {
  String get label => switch (this) {
        _SleepMode.off => '关',
        _SleepMode.m15 => '15分钟',
        _SleepMode.m30 => '30分钟',
        _SleepMode.m60 => '60分钟',
        _SleepMode.endOfEpisode => '播完本集',
      };
}

enum _AspectMode { contain, ratio16_9, ratio4_3, cover }

extension on _AspectMode {
  String get label => switch (this) {
        _AspectMode.contain => '默认',
        _AspectMode.ratio16_9 => '16:9',
        _AspectMode.ratio4_3 => '4:3',
        _AspectMode.cover => '满屏',
      };
}

const _biliPink = Color(0xFFFB7299);

class _MeimeiPlayerState extends State<MeimeiPlayer>
    with WidgetsBindingObserver {
  Player? _player;
  VideoController? _videoController;
  final List<StreamSubscription<dynamic>> _playerSubs = [];

  bool _mediaReady = false;
  bool _playing = false;
  bool _buffering = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Duration _buffered = Duration.zero;
  double _videoAspect = 16 / 9;
  String? _playUrl;
  ui.Image? _thumbImage;

  Timer? _sleepTimer;
  _SleepMode _sleepMode = _SleepMode.off;

  bool _loading = true;
  String? _error;
  Timer? _progressTimer;
  Timer? _hideControlsTimer;
  Timer? _chipTimer;
  Timer? _seekRetryTimer;
  Timer? _outroCountdownTimer;
  Timer? _lockHintTimer;

  bool _switching = false;
  bool _handledOutro = false;
  bool _showSkipIntroBtn = false;
  bool _controlsVisible = true;
  bool _fullscreen = false;
  /// Phone UX: auto enter FS on landscape / exit on portrait.
  bool _sawPortrait = false;
  bool _orientationBusy = false;
  bool _fsExiting = false;
  /// Portrait-tap FS: started by forcing landscape.
  bool _fsForcedFromPortrait = false;
  /// After settle, orientations allow portrait again (free rotate).
  bool _fsOrientUnlocked = false;
  /// User has been in landscape *after* unlock (real landscape watch).
  /// Only then does rotating back to portrait exit fullscreen.
  bool _fsUserConfirmedLandscape = false;
  /// System orientation lock (or unlock-still-portrait): keep landscape
  /// until the user exits fullscreen — never allow portrait / rotate-exit.
  bool _fsKeepLandscapeUntilExit = false;
  DateTime? _autoFsCoolUntil;
  /// Ignore portrait auto-exit while immersive/metrics settle after enter.
  DateTime? _ignoreAutoOrientExitUntil;
  Timer? _fsOrientSettleTimer;
  /// Fullscreen-only: hide chrome + disable gestures until unlocked.
  bool _screenLocked = false;
  /// Briefly show unlock button after tap while locked.
  bool _lockHintVisible = false;
  bool _moreOpen = false;
  bool _sleepMenuOpen = false;
  bool _speedMenuOpen = false;
  bool _aspectMenuOpen = false;
  bool _episodeOpen = false;
  bool _scrubbing = false;
  bool _userPaused = false;
  bool _wakelockOn = false;
  _AspectMode _aspectMode = _AspectMode.contain;
  int _episodeSegmentIndex = 0;

  int _sourceIndex = 0;
  int _episode = 1;
  static const _episodeSegmentSize = 30;
  final Set<int> _failedSources = {};
  static const _maxAutoFailover = 3;
  int _autoFailoverCount = 0;
  bool _loadInFlight = false;
  bool _handlingError = false;
  DateTime? _bufferStartedAt;
  bool _bufferTipShown = false;

  bool _alive = true;
  int _attachGen = 0;
  /// Bumps on every load request so a newer episode/source cancels the old one.
  int _loadGen = 0;
  final ValueNotifier<int> _uiEpoch = ValueNotifier<int>(0);
  /// Pending one-shot resume/intro seek for slow streams whose duration
  /// arrives after `open()` / `play()`.
  int? _pendingSeekTarget;
  int _pendingSeekGen = 0;
  bool _pendingSeekIssued = false;
  String? _pendingSeekTip;
  VoidCallback? _pendingSeekUndo;

  MovieApi? _api;
  HistoryStore? _history;
  SkipMarkersStore? _skipStore;

  String? _chipText;
  bool _chipUndo = false;
  VoidCallback? _chipUndoAction;
  MovieSkipMarker? _undoMarker;

  double _speed = 1;
  double _volume = 1;
  double _brightness = 1;
  double _scrubSeconds = 0;
  int _outroCountdown = 0; // >0 shows banner

  _DragGesture _dragGesture = _DragGesture.none;
  double _gestureStartVolume = 1;
  double _gestureStartBrightness = 1;
  double _gestureStartPos = 0;
  Offset? _gestureOrigin;
  int _gestureGen = 0;
  bool _volumeSyncedForDrag = true;
  bool _brightnessSyncedForDrag = true;
  bool _brightnessModified = false;

  static const _speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  @override
  void setState(VoidCallback fn) {
    if (!_alive) return;
    super.setState(fn);
    _uiEpoch.value++;
  }

  @override
  void initState() {
    super.initState();
    _sourceIndex = widget.sourceIndex;
    _episode = widget.episode;
    unawaited(_loadThumbImage());
    if (DeviceControl.isSupported) {
      unawaited(_syncDeviceControls());
    }
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_alive || !mounted) return;
      _api = context.read<MovieApi>();
      _history = context.read<HistoryStore>();
      _skipStore = context.read<SkipMarkersStore>();
      final metrics = AdaptiveScope.maybeOf(context);
      // Only arm auto-FS after we've seen portrait — avoids entering FS when
      // the detail page opens already in landscape.
      if (metrics != null && !metrics.isLandscape) {
        _sawPortrait = true;
      }
      OrientationPolicy.allowAll();
      unawaited(_restoreAspectMode());
      widget.onRegisterCast?.call(_openDlnaCast);
      widget.onRegisterPause?.call(_pauseForExternal);
      _loadAndPlay();
    });
  }

  Future<void> _syncDeviceControls({bool includeBrightness = true}) async {
    final gen = ++_gestureGen;
    final vol = await DeviceControl.getVolume();
    final bri = includeBrightness ? await DeviceControl.getBrightness() : null;
    if (!_alive || gen != _gestureGen) return;
    if (vol != null) _volume = vol;
    if (bri != null) {
      _brightness = DeviceControl.isSupported ? bri : bri.clamp(0.2, 1.0);
    }
    _volumeSyncedForDrag = true;
    _brightnessSyncedForDrag = true;
  }

  Future<void> _pauseForExternal() async {
    _userPaused = true;
    await _player?.pause();
    _syncWakelock(playing: false);
    if (_canUseContext) setState(() {});
  }

  Future<void> _loadThumbImage() async {
    try {
      final data = await rootBundle.load('assets/images/player_thumb.png');
      final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(),
        targetWidth: 96,
        targetHeight: 96,
      );
      final frame = await codec.getNextFrame();
      if (!_alive || !mounted) {
        frame.image.dispose();
        return;
      }
      setState(() => _thumbImage = frame.image);
    } catch (_) {
      // Fall back to round theme thumb if asset missing.
    }
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_alive || !mounted) return;
      _handleOrientationForFullscreen();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(_persistProgress(_history));
      if (_brightnessModified && state != AppLifecycleState.inactive) {
        unawaited(DeviceControl.resetBrightness());
        // Keep flag so we can re-apply on resume if still in player.
      }
    } else if (state == AppLifecycleState.resumed) {
      if (DeviceControl.isSupported) {
        unawaited(() async {
          if (_brightnessModified) {
            await DeviceControl.setBrightness(_brightness);
          }
          await _syncDeviceControls(includeBrightness: !_brightnessModified);
        }());
      }
    }
  }

  Future<void> _restoreAspectMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_aspectPrefsKey);
      if (raw == null || !_alive) return;
      final matched = _AspectMode.values.where((e) => e.name == raw);
      if (matched.isEmpty) return;
      if (_canUseContext) setState(() => _aspectMode = matched.first);
    } catch (_) {}
  }

  Future<void> _persistAspectMode(_AspectMode mode) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_aspectPrefsKey, mode.name);
    } catch (_) {}
  }

  @override
  void didUpdateWidget(covariant MeimeiPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final episodeChanged = oldWidget.episode != widget.episode;
    final sourceChanged = oldWidget.sourceIndex != widget.sourceIndex;
    if (!episodeChanged && !sourceChanged) return;

    if (episodeChanged) {
      // Persist the previous episode before _episode flips, so the next
      // episode cannot inherit the old position via a progress timer race.
      _progressTimer?.cancel();
      _progressTimer = null;
      _cancelSeekRetry();
      // Keep sleep timer across episodes (only clear "end of this episode").
      if (_sleepMode == _SleepMode.endOfEpisode) {
        _cancelSleepTimer(clearMode: true);
      }
      unawaited(_persistProgressForEpisode(oldWidget.episode));
      _episode = widget.episode;
      _sourceIndex = widget.sourceIndex;
      _resetEpisodeSkipState();
      _failedSources.clear();
      _autoFailoverCount = 0;
      _loadAndPlay();
      return;
    }

    if (_sourceIndex == widget.sourceIndex) return;
    unawaited(_persistProgress(_history));
    _sourceIndex = widget.sourceIndex;
    final count = _source?.episodeCount ?? 0;
    if (count > 0 && _episode > count) {
      final clamped = count;
      _episode = clamped;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_alive || !mounted) return;
        widget.onEpisodeChanged(clamped);
      });
    }
    _resetEpisodeSkipState();
    _failedSources.remove(_sourceIndex);
    _autoFailoverCount = 0;
    _loadAndPlay();
  }

  void _resetEpisodeSkipState() {
    // Stay blocked until the new episode finishes loading — otherwise the
    // previous video's outro position can fire another next-episode jump.
    _handledOutro = true;
    _showSkipIntroBtn = false;
    _outroCountdown = 0;
    _outroCountdownTimer?.cancel();
    _outroCountdownTimer = null;
  }

  @override
  void dispose() {
    _alive = false;
    WidgetsBinding.instance.removeObserver(this);
    _progressTimer?.cancel();
    _hideControlsTimer?.cancel();
    _chipTimer?.cancel();
    _seekRetryTimer?.cancel();
    _outroCountdownTimer?.cancel();
    _lockHintTimer?.cancel();
    _fsOrientSettleTimer?.cancel();
    _cancelSleepTimer();
    _attachGen++;
    _loadGen++;
    final history = _history;
    final source = _source;
    final episode = _episode;
    final movie = widget.movie;
    final progressSec = _position.inMilliseconds / 1000.0;
    final durationSec = _duration.inMilliseconds / 1000.0;
    final skip = _skipStore?.of(movie.id);
    // Skip zero-progress dispose writes during load/resume races — HistoryStore
    // also guards, but avoid needless cloud reports.
    if (_mediaReady &&
        _player != null &&
        history != null &&
        source != null &&
        !_loadInFlight &&
        progressSec >= 1) {
      unawaited(
        history.saveProgress(
          movieId: movie.id,
          title: movie.title,
          coverUrl: movie.coverUrl,
          episodeIndex: episode,
          sourceId: source.id,
          episodeName: '第$episode集',
          progress: progressSec,
          duration: durationSec,
          outroStart: skip?.outroStart?.toDouble(),
        ),
      );
    }
    _cancelPlayerSubscriptions();
    _thumbImage?.dispose();
    _thumbImage = null;
    _player?.dispose();
    _player = null;
    _videoController = null;
    _uiEpoch.dispose();
    unawaited(WakelockPlus.disable());
    if (_brightnessModified) {
      unawaited(DeviceControl.resetBrightness());
      _brightnessModified = false;
    }
    if (_fullscreen) {
      OrientationPolicy.allowAll();
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    super.dispose();
  }

  void _syncWakelock({required bool playing}) {
    if (playing == _wakelockOn) return;
    _wakelockOn = playing;
    if (playing) {
      unawaited(WakelockPlus.enable());
    } else {
      unawaited(WakelockPlus.disable());
    }
  }

  bool get _canUseContext => _alive && mounted;

  PlaySource? get _source =>
      widget.sources.isEmpty
          ? null
          : widget.sources[_sourceIndex.clamp(0, widget.sources.length - 1)];

  void _showChip(
    String text, {
    bool undo = false,
    VoidCallback? onUndo,
    int ms = 2800,
  }) {
    if (!_canUseContext) return;
    setState(() {
      _chipText = text;
      _chipUndo = undo;
      _chipUndoAction = onUndo;
    });
    _chipTimer?.cancel();
    _chipTimer = Timer(Duration(milliseconds: ms), () {
      if (!_alive || !mounted) return;
      setState(() {
        _chipText = null;
        _chipUndo = false;
        _chipUndoAction = null;
      });
    });
  }

  bool get _anyMenuOpen =>
      _moreOpen ||
      _sleepMenuOpen ||
      _speedMenuOpen ||
      _aspectMenuOpen ||
      _episodeOpen;

  bool get _isSeekOrBuffering {
    if (_player == null || !_mediaReady) return false;
    if (_scrubbing || _seekRetryTimer != null || _loadInFlight) return true;
    return _buffering;
  }

  /// Bottom/center chrome: treat seek/buffer as still "playing" unless user paused.
  bool get _showAsPlaying {
    if (_userPaused) return false;
    if (_isSeekOrBuffering) return true;
    return _playing;
  }

  void _closeMenus() {
    _moreOpen = false;
    _sleepMenuOpen = false;
    _speedMenuOpen = false;
    _aspectMenuOpen = false;
    _episodeOpen = false;
  }

  void _openSleepMenu() {
    _hideControlsTimer?.cancel();
    setState(() {
      _closeMenus();
      _sleepMenuOpen = true;
      _controlsVisible = true;
    });
  }

  void _switchSourceFromPanel(int index) {
    if (index < 0 || index >= widget.sources.length) return;
    if (index == _sourceIndex) return;
    unawaited(_persistProgress(_history));
    _failedSources.remove(index);
    _autoFailoverCount = 0;
    _sourceIndex = index;
    final nextCount = widget.sources[index].episodeCount;
    if (nextCount > 0 && _episode > nextCount) {
      _episode = nextCount;
      widget.onEpisodeChanged(_episode);
    }
    _resetEpisodeSkipState();
    widget.onSourceChanged(index);
    _closeMenus();
    setState(() => _controlsVisible = true);
    _loadAndPlay();
  }

  void _scheduleHideControls() {
    _hideControlsTimer?.cancel();
    // Menus stay open until the user dismisses them — never auto-close.
    if (_screenLocked || !_controlsVisible || _anyMenuOpen || _scrubbing) {
      return;
    }
    _hideControlsTimer = Timer(const Duration(seconds: 3), () {
      if (!_alive || !mounted) return;
      if (_screenLocked || _anyMenuOpen || _scrubbing) return;
      // Hide while user expects playback (including brief buffer/seek stalls).
      if (!_userPaused) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _scheduleHideLockHint() {
    _lockHintTimer?.cancel();
    if (!_screenLocked || !_lockHintVisible) return;
    _lockHintTimer = Timer(const Duration(seconds: 3), () {
      if (!_alive || !mounted || !_screenLocked) return;
      setState(() => _lockHintVisible = false);
    });
  }

  void _lockScreen() {
    if (!_fullscreen) return;
    _hideControlsTimer?.cancel();
    _lockHintTimer?.cancel();
    setState(() {
      _screenLocked = true;
      _lockHintVisible = false;
      _controlsVisible = false;
      _closeMenus();
      _scrubbing = false;
      _dragGesture = _DragGesture.none;
      _gestureOrigin = null;
    });
    // Lock display orientation too (B站式：锁住后转手机画面不变).
    final ff = AdaptiveScope.maybeOf(context)?.formFactor ?? AppFormFactor.phone;
    if (_windowIsLandscape) {
      unawaited(OrientationPolicy.lockLandscapeForPlayback(ff));
    } else {
      unawaited(OrientationPolicy.lockPortraitPhone(ff));
    }
  }

  void _unlockScreen() {
    _lockHintTimer?.cancel();
    setState(() {
      _screenLocked = false;
      _lockHintVisible = false;
      _controlsVisible = true;
    });
    _scheduleHideControls();
    if (!_fullscreen || !_canUseContext) return;
    final ff = AdaptiveScope.maybeOf(context)?.formFactor ?? AppFormFactor.phone;
    if (_fsKeepLandscapeUntilExit ||
        (_fsForcedFromPortrait && !_fsOrientUnlocked)) {
      unawaited(OrientationPolicy.lockLandscapeForPlayback(ff));
    } else if (_fsOrientUnlocked || _fsUserConfirmedLandscape) {
      unawaited(OrientationPolicy.playerFullscreenAllowPortraitExit(ff));
    } else {
      unawaited(OrientationPolicy.allowAll());
    }
  }

  void _toggleControls() {
    if (_screenLocked) {
      setState(() => _lockHintVisible = !_lockHintVisible);
      if (_lockHintVisible) {
        _scheduleHideLockHint();
      } else {
        _lockHintTimer?.cancel();
      }
      return;
    }
    setState(() {
      // Tap while a menu is open: close the menu first, keep chrome visible.
      if (_anyMenuOpen) {
        _closeMenus();
        _controlsVisible = true;
      } else {
        _controlsVisible = !_controlsVisible;
      }
    });
    if (_controlsVisible) _scheduleHideControls();
  }

  Future<void> _setSpeed(double speed) async {
    _speed = speed;
    await _player?.setRate(speed);
    if (_canUseContext) setState(() {});
  }

  void _cancelSleepTimer({bool clearMode = false}) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    if (clearMode) _sleepMode = _SleepMode.off;
  }

  void _armSleepMinutes(int minutes) {
    _cancelSleepTimer();
    _sleepTimer = Timer(Duration(minutes: minutes), _onSleepTimerFired);
  }

  void _onSleepTimerFired() {
    if (!_alive || !mounted) return;
    _sleepTimer = null;
    _sleepMode = _SleepMode.off;
    _userPaused = true;
    unawaited(_player?.pause());
    _syncWakelock(playing: false);
    _showChip('已定时关闭');
    setState(() {});
  }

  void _handleEndOfEpisodeSleep() {
    _handledOutro = true;
    _outroCountdownTimer?.cancel();
    _outroCountdownTimer = null;
    _outroCountdown = 0;
    _sleepMode = _SleepMode.off;
    _userPaused = true;
    unawaited(_player?.pause());
    _syncWakelock(playing: false);
    _showChip('已定时关闭（本集）');
    setState(() {});
  }

  void _setSleepMode(_SleepMode mode) {
    _cancelSleepTimer();
    _sleepMode = mode;
    switch (mode) {
      case _SleepMode.off:
        break;
      case _SleepMode.m15:
        _armSleepMinutes(15);
        _showChip('15 分钟后关闭');
        break;
      case _SleepMode.m30:
        _armSleepMinutes(30);
        _showChip('30 分钟后关闭');
        break;
      case _SleepMode.m60:
        _armSleepMinutes(60);
        _showChip('60 分钟后关闭');
        break;
      case _SleepMode.endOfEpisode:
        _showChip('将在本集播完后关闭');
        break;
    }
    setState(() {});
  }

  Future<void> _openDlnaCast() async {
    if (!_canUseContext) return;
    final url = _playUrl;
    if (url == null || url.isEmpty || !_mediaReady) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请等待视频就绪后再投屏')),
      );
      return;
    }
    await showDlnaCastSheet(
      context,
      videoUrl: url,
      title: widget.movie.title,
      onCastStarted: () {
        unawaited(_persistProgress(_history));
        _userPaused = true;
        unawaited(_player?.pause());
        _syncWakelock(playing: false);
        if (_canUseContext) setState(() {});
      },
    );
  }

  void _cancelPlayerSubscriptions() {
    for (final sub in _playerSubs) {
      unawaited(sub.cancel());
    }
    _playerSubs.clear();
  }

  void _subscribePlayerStreams(Player player) {
    final strm = player.stream;
    _playerSubs.add(
      strm.playing.listen((playing) {
        if (!_alive || !mounted) return;
        _playing = playing;
        _syncWakelock(playing: playing && !_userPaused);
        _onPlaybackTick();
        setState(() {});
      }),
    );
    _playerSubs.add(
      strm.buffering.listen((buffering) {
        if (!_alive || !mounted) return;
        _buffering = buffering;
        _onPlaybackTick();
        setState(() {});
      }),
    );
    _playerSubs.add(
      strm.position.listen((position) {
        if (!_alive || !mounted) return;
        _position = position;
        _checkPendingSeek(player);
        _onPlaybackTick();
        setState(() {});
      }),
    );
    _playerSubs.add(
      strm.duration.listen((duration) {
        if (!_alive || !mounted) return;
        _duration = duration;
        _checkPendingSeek(player);
        setState(() {});
      }),
    );
    _playerSubs.add(
      strm.buffer.listen((buffer) {
        if (!_alive || !mounted) return;
        _buffered = buffer;
        setState(() {});
      }),
    );
    _playerSubs.add(
      strm.width.listen((w) {
        if (!_alive || !mounted) return;
        _updateVideoAspect(w, player);
      }),
    );
    _playerSubs.add(
      strm.height.listen((h) {
        if (!_alive || !mounted) return;
        _updateVideoAspect(null, player, height: h);
      }),
    );
    _playerSubs.add(
      strm.completed.listen((done) {
        if (!done || !_alive || !mounted) return;
        if (_sleepMode == _SleepMode.endOfEpisode) {
          _handleEndOfEpisodeSleep();
          return;
        }
        if (_handledOutro) return;
        _handledOutro = true;
        unawaited(_persistProgress(_history));
        final source = _source;
        if (source != null && _episode < source.episodeCount) {
          _goNextEpisode();
        } else {
          _showChip('已播完');
        }
      }),
    );
    _playerSubs.add(
      strm.error.listen((_) {
        if (!_alive || !mounted) return;
        // Allow errors after Media is attached even while reportOpen is in flight.
        if (_handlingError || _switching) return;
        if (_loadInFlight && !_mediaReady) return;
        _handlingError = true;
        unawaited(() async {
          try {
            await _onSourceFailed('播放出错', autoFailover: true);
          } finally {
            _handlingError = false;
          }
        }());
      }),
    );
  }

  void _updateVideoAspect(int? width, Player player, {int? height}) {
    final w = width ?? player.state.width;
    final h = height ?? player.state.height;
    if (w == null || h == null || w <= 0 || h <= 0) return;
    final aspect = w / h;
    if ((aspect - _videoAspect).abs() < 0.01) return;
    setState(() => _videoAspect = aspect);
  }

  Future<void> _loadAndPlay({bool autoFailover = true}) async {
    if (!_canUseContext) return;
    final source = _source;
    if (source == null) {
      setState(() {
        _loading = false;
        _error = '暂无播放线路';
      });
      return;
    }

    final loadGen = ++_loadGen;
    final episode = _episode;
    _loadInFlight = true;
    _cancelSeekRetry();
    setState(() {
      _loading = true;
      _error = null;
      _closeMenus();
    });

    final api = _api ?? context.read<MovieApi>();
    final history = _history ?? context.read<HistoryStore>();
    final skipStore = _skipStore ?? context.read<SkipMarkersStore>();
    _api = api;
    _history = history;
    _skipStore = skipStore;

    bool stillCurrent() => _alive && mounted && loadGen == _loadGen;

    await api.reportPlayEvent(
      movieId: widget.movie.id,
      event: 'play_start',
      playSourceId: source.id,
      siteId: source.siteId,
    );
    if (!stillCurrent()) return;

    try {
      final play = await api.getPlayUrl(
        widget.movie.id,
        sourceId: source.id,
        episode: episode,
      );
      if (!stillCurrent()) return;
      if (!play.success || play.playUrl == null || play.playUrl!.isEmpty) {
        throw ApiPlayException('线路暂不可用');
      }

      // Resolve resume against history *before* reportOpen.
      final existing = history.find(widget.movie.id);
      final skip = skipStore.of(widget.movie.id);
      var resumeSec = 0;
      if (existing != null && existing.episodeIndex == episode) {
        resumeSec = getValidResumeSeconds(
          existing.progress,
          existing.duration,
          outroStart: skip?.outroStart?.toDouble(),
        );
      }

      // Prefer Media.start so libmpv seeks on load (HLS-safe).
      int? targetSec;
      String? tip;
      VoidCallback? tipUndo;
      if (resumeSec > 0) {
        targetSec = resumeSec;
        tip = '已为您定位至 ${formatPlayerClock(resumeSec)}';
      } else if (skip?.autoSkipIntro == true &&
          skip?.introEnd != null &&
          skip!.introEnd! >= 5) {
        final intro = skip.introEnd!;
        targetSec = intro;
        tip = '已跳过片头 ${formatPlayerClock(intro)}';
        tipUndo = () {
          unawaited(_seekOnce(0));
        };
      }

      await _attachUrl(
        play.playUrl!,
        autoplay: false,
        start: targetSec != null ? Duration(seconds: targetSec) : null,
      );
      if (!stillCurrent()) return;

      await history.reportOpen(
        movie: widget.movie,
        episodeIndex: episode,
        sourceId: source.id,
        episodeName: play.episodeName ?? '第$episode集',
      );
      if (!stillCurrent()) return;

      unawaited(
        api.reportPlayEvent(
          movieId: widget.movie.id,
          event: 'play_ok',
          playSourceId: source.id,
          siteId: source.siteId,
        ),
      );

      // Give Media(start:) a brief window while paused so fast streams start
      // right at target without a 00:00 flash; slow streams fall back to the
      // one-shot duration-ready hook once playback starts.
      var landed = false;
      if (targetSec != null) {
        final p = _player;
        if (p != null) {
          landed = await _waitQuickStart(p, targetSec, loadGen);
          if (!stillCurrent()) return;
          if (!landed) {
            _armPendingSeek(
              targetSec: targetSec,
              attachGen: _attachGen,
              tip: tip,
              onUndo: tipUndo,
            );
          }
        }
      }

      if (!stillCurrent()) return;
      _userPaused = false;
      await _player?.play();
      _handledOutro = false;
      _loadInFlight = false;
      _bufferStartedAt = null;
      _bufferTipShown = false;
      if (stillCurrent()) {
        setState(() => _loading = false);
        _scheduleHideControls();
        if (landed && tip != null) {
          _showChip(tip, undo: tipUndo != null, onUndo: tipUndo);
        } else if (!landed && _player != null) {
          _checkPendingSeek(_player!);
        }
      }
    } catch (e) {
      if (loadGen != _loadGen) return;
      unawaited(
        api.reportPlayEvent(
          movieId: widget.movie.id,
          event: 'play_error',
          playSourceId: source.id,
          siteId: source.siteId,
          meta: {'error': '$e'},
        ),
      );
      _loadInFlight = false;
      if (!stillCurrent()) return;
      await _onSourceFailed('$e', autoFailover: autoFailover);
    }
  }

  /// Keep play errors user-facing; never leak host / exception dumps.
  static String _friendlyPlayError(String message) {
    final m = message.trim();
    if (m.isEmpty) return '网络异常';
    const allowed = {
      '暂无播放线路',
      '线路不可用，请换线或稍后重试',
      '暂时播不了，请稍后重试',
      '网络异常',
    };
    if (allowed.contains(m)) return m;
    if (m.length <= 18 &&
        !m.contains('://') &&
        !m.contains('Exception') &&
        !m.contains('Error') &&
        !m.contains('http') &&
        !RegExp(r'[A-Za-z]{4,}').hasMatch(m)) {
      return m;
    }
    return '网络异常';
  }

  Future<void> _onSourceFailed(
    String message, {
    required bool autoFailover,
  }) async {
    _failedSources.add(_sourceIndex);
    final canAuto = autoFailover &&
        !_switching &&
        widget.sources.length > 1 &&
        _autoFailoverCount < _maxAutoFailover;
    if (canAuto) {
      _autoFailoverCount++;
      final switched = await _tryNextSource(manual: false);
      if (switched) return;
    }
    if (!_canUseContext) return;
    final exhausted = _autoFailoverCount >= _maxAutoFailover ||
        _failedSources.length >= widget.sources.length;
    setState(() {
      _loading = false;
      _error = exhausted
          ? '暂时播不了，请稍后重试'
          : _friendlyPlayError(message);
    });
  }

  Future<bool> _tryNextSource({bool manual = false}) async {
    if (!_canUseContext || widget.sources.length <= 1) return false;
    final candidates = [
      for (var i = 0; i < widget.sources.length; i++)
        if (!_failedSources.contains(i) && i != _sourceIndex) i,
    ];
    if (candidates.isEmpty) {
      if (manual) _showChip('没有更多可用线路');
      return false;
    }

    _switching = true;
    final from = _source;
    final next = candidates.first;
    final to = widget.sources[next];
    final api = _api ?? context.read<MovieApi>();
    _showChip(
      manual
          ? '切换到 ${to.label}'
          : '线路不可用，正在切换（$_autoFailoverCount/$_maxAutoFailover）…',
    );
    await api.reportPlayEvent(
      movieId: widget.movie.id,
      event: 'source_switch',
      fromSiteId: from?.siteId,
      toSiteId: to.siteId,
      playSourceId: to.id,
    );
    if (!_canUseContext) {
      _switching = false;
      return false;
    }
    _sourceIndex = next;
    widget.onSourceChanged(next);
    _switching = false;
    await _loadAndPlay(
      autoFailover: !manual || _autoFailoverCount < _maxAutoFailover,
    );
    return true;
  }

  void _retryCurrent({bool resetBudget = false}) {
    if (resetBudget) {
      _autoFailoverCount = 0;
      _failedSources.clear();
    } else {
      _failedSources.remove(_sourceIndex);
    }
    _loadAndPlay(autoFailover: true);
  }

  Future<void> _attachUrl(
    String url, {
    bool autoplay = true,
    Duration? start,
  }) async {
    _progressTimer?.cancel();
    _progressTimer = null;
    _seekRetryTimer?.cancel();
    final gen = ++_attachGen;

    _cancelPlayerSubscriptions();
    await _player?.dispose();
    _player = null;
    _videoController = null;
    _mediaReady = false;
    _playing = false;
    _buffering = false;
    _position = Duration.zero;
    _duration = Duration.zero;
    _buffered = Duration.zero;
    _videoAspect = 16 / 9;
    if (!_alive || gen != _attachGen) return;
    if (!mounted) return;
    final settings = context.read<PlayerSettingsStore>();
    final hw = settings.hardwareAcceleration;
    var hwdec = settings.effectiveHwdec;
    String? vo;
    if (!kIsWeb && Platform.isAndroid) {
      vo = settings.effectiveAndroidVo;
      // mediacodec_embed requires matching hwdec + hardware acceleration.
      if (vo == 'mediacodec_embed') {
        if (!hw || hwdec == 'no') {
          vo = null;
        } else {
          hwdec = 'mediacodec';
        }
      }
    }

    final player = Player(
      configuration: PlayerConfiguration(
        bufferSize: settings.bufferSize,
        osc: false,
        // Predidit fork: skip HLS-inserted TS ad segments (avoids restart-at-0).
        adBlocker: true,
      ),
    );
    final videoController = VideoController(
      player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: hw && hwdec != 'no',
        hwdec: hwdec,
        vo: vo,
      ),
    );
    _subscribePlayerStreams(player);

    try {
      // System volume path: keep demuxer volume at 100 and drive STREAM_MUSIC.
      final playerVol = DeviceControl.isSupported ? 100.0 : (_volume * 100);
      await player.setVolume(playerVol);
      await player.setRate(_speed);
      await player.open(
        Media(url, start: start),
        play: autoplay,
      );
    } catch (_) {
      _cancelPlayerSubscriptions();
      await player.dispose();
      rethrow;
    }
    if (!_alive || gen != _attachGen) {
      _cancelPlayerSubscriptions();
      await player.dispose();
      return;
    }

    _player = player;
    _videoController = videoController;
    _playUrl = url;
    _mediaReady = true;

    final history = _history;
    _progressTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!_alive || gen != _attachGen) return;
      _persistProgress(history);
    });
    if (_canUseContext) setState(() {});
  }

  void _cancelSeekRetry() {
    _seekRetryTimer?.cancel();
    _seekRetryTimer = null;
    _pendingSeekTarget = null;
    _pendingSeekIssued = false;
    _pendingSeekTip = null;
    _pendingSeekUndo = null;
  }

  /// Single seek for scrub / gesture — no aggressive retry storm on HLS.
  Future<void> _seekOnce(int seconds) async {
    final p = _player;
    if (p == null || !_mediaReady) return;
    _cancelSeekRetry();
    final dur = _duration.inSeconds;
    final target = dur > 0 ? seconds.clamp(0, dur) : seconds;
    await p.seek(Duration(seconds: target));
  }

  /// Brief pause-state settle (~1.8s max) so fast streams land via Media.start
  /// before play() reveals video.
  Future<bool> _waitQuickStart(Player p, int seconds, int loadGen) async {
    for (var i = 0; i < 12; i++) {
      if (!_alive || _player != p || loadGen != _loadGen) return false;
      final dur = _duration.inSeconds > 0
          ? _duration.inSeconds
          : p.state.duration.inSeconds;
      final target = dur > 0 ? seconds.clamp(0, dur) : seconds;
      final pos = p.state.position.inSeconds;
      if (dur > 0 && (pos - target).abs() <= 4) {
        return true;
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    return false;
  }

  void _armPendingSeek({
    required int targetSec,
    required int attachGen,
    String? tip,
    VoidCallback? onUndo,
  }) {
    _pendingSeekTarget = targetSec;
    _pendingSeekGen = attachGen;
    _pendingSeekIssued = false;
    _pendingSeekTip = tip;
    _pendingSeekUndo = onUndo;
  }

  void _checkPendingSeek(Player p) {
    final targetRaw = _pendingSeekTarget;
    if (targetRaw == null) return;
    if (_player != p || _pendingSeekGen != _attachGen || !_mediaReady) {
      _cancelSeekRetry();
      return;
    }
    final dur = _duration.inSeconds > 0
        ? _duration.inSeconds
        : p.state.duration.inSeconds;
    if (dur <= 0) return;

    final target = targetRaw.clamp(0, dur);
    final pos = _position.inSeconds > 0
        ? _position.inSeconds
        : p.state.position.inSeconds;
    if ((pos - target).abs() <= 5) {
      final tip = _pendingSeekTip;
      final undo = _pendingSeekUndo;
      _cancelSeekRetry();
      if (tip != null) {
        _showChip(tip, undo: undo != null, onUndo: undo);
      }
      return;
    }

    if (_pendingSeekIssued) return;
    _pendingSeekIssued = true;
    final gen = _attachGen;
    unawaited(p.seek(Duration(seconds: target)));
    // Single follow-up check in case the first seek collided with initial HLS demux.
    _seekRetryTimer?.cancel();
    _seekRetryTimer = Timer(const Duration(milliseconds: 1600), () {
      if (!_alive || _player != p || gen != _attachGen) return;
      final stillTarget = _pendingSeekTarget;
      if (stillTarget == null) return;
      final curPos = p.state.position.inSeconds;
      final clamped = stillTarget.clamp(0, dur);
      if ((curPos - clamped).abs() <= 5) {
        final tip = _pendingSeekTip;
        final undo = _pendingSeekUndo;
        _cancelSeekRetry();
        if (tip != null) {
          _showChip(tip, undo: undo != null, onUndo: undo);
        }
        return;
      }
      unawaited(p.seek(Duration(seconds: clamped)));
    });
  }

  void _onPlaybackTick() {
    if (!_alive || !mounted) return;
    if (_player == null || !_mediaReady) return;

    final pos = _position.inSeconds;
    final dur = _duration.inSeconds;
    final playing = _playing;
    final skip = _skipStore?.of(widget.movie.id);
    final introEnd = skip?.introEnd;
    final outroStart = skip?.outroStart;

    // Keep "跳过片头" visible for the whole intro range until past it.
    final showIntro = introEnd != null &&
        introEnd >= 5 &&
        pos < introEnd - 1 &&
        (playing || _controlsVisible || !_userPaused);
    if (showIntro != _showSkipIntroBtn) {
      setState(() => _showSkipIntroBtn = showIntro);
    }

    // Weak-network tip after buffering ~5s while user expects playback.
    if (!_userPaused && _buffering && !_loadInFlight) {
      _bufferStartedAt ??= DateTime.now();
      if (!_bufferTipShown &&
          DateTime.now().difference(_bufferStartedAt!) >=
              const Duration(seconds: 5)) {
        _bufferTipShown = true;
        _showChip('网络不佳，正在缓冲…');
      }
    } else {
      _bufferStartedAt = null;
      _bufferTipShown = false;
    }

    // Soft outro: ignore while loading/switching so the previous episode's
    // position cannot fire another next-episode jump.
    if (_outroCountdownTimer != null) {
      // Cancel countdown if paused or user scrubbed back before outro.
      if (_userPaused ||
          !playing ||
          (outroStart != null && pos < outroStart - 2)) {
        _outroCountdownTimer?.cancel();
        _outroCountdownTimer = null;
        if (_outroCountdown != 0) {
          setState(() => _outroCountdown = 0);
        }
        // Allow re-trigger when they reach outro again.
        if (outroStart != null && pos < outroStart - 2) {
          _handledOutro = false;
        }
      }
    } else if (!_loadInFlight &&
        !_switching &&
        !_handledOutro &&
        skip?.autoSkipOutro != false &&
        outroStart != null &&
        playing &&
        !_userPaused &&
        !(dur > 0 && dur < outroStart + 20) &&
        pos >= outroStart &&
        _outroCountdown == 0) {
      _startOutroCountdown();
    }
  }

  void _startOutroCountdown() {
    final source = _source;
    final hasNext = source != null && _episode < source.episodeCount;
    if (!hasNext) {
      _handledOutro = true;
      unawaited(_persistProgress(_history));
      _showChip('已到片尾');
      return;
    }

    setState(() => _outroCountdown = 5);
    _outroCountdownTimer?.cancel();
    _outroCountdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!_alive || !mounted) {
        t.cancel();
        return;
      }
      if (_userPaused || !_playing) {
        // Freeze countdown while paused — _onPlaybackTick will cancel if needed.
        return;
      }
      if (_outroCountdown <= 1) {
        t.cancel();
        _outroCountdownTimer = null;
        _handledOutro = true;
        setState(() => _outroCountdown = 0);
        if (_sleepMode == _SleepMode.endOfEpisode) {
          _handleEndOfEpisodeSleep();
        } else {
          _goNextEpisode();
        }
        return;
      }
      setState(() => _outroCountdown -= 1);
    });
  }

  void _cancelOutroCountdown() {
    _outroCountdownTimer?.cancel();
    _outroCountdownTimer = null;
    _handledOutro = true; // don't re-trigger this episode
    setState(() => _outroCountdown = 0);
    _showChip('已取消自动下一集');
  }

  void _goNextEpisode() {
    final source = _source;
    if (source == null || _episode >= source.episodeCount) return;
    _jumpToEpisode(_episode + 1, tip: '正在播放下一集');
  }

  void _jumpToEpisode(int next, {String? tip}) {
    final source = _source;
    if (source == null) return;
    if (next < 1 || next > source.episodeCount) return;
    if (next == _episode) {
      setState(() => _episodeOpen = false);
      return;
    }
    if (tip != null) _showChip(tip);
    final current = _episode;
    // Freeze progress / outro ticks before the episode index flips.
    _progressTimer?.cancel();
    _progressTimer = null;
    _cancelSeekRetry();
    _outroCountdownTimer?.cancel();
    _outroCountdownTimer = null;
    _handledOutro = true;
    _outroCountdown = 0;
    // Keep minute-based sleep across episodes; clear only "本集播完".
    if (_sleepMode == _SleepMode.endOfEpisode) {
      _cancelSleepTimer(clearMode: true);
    }
    unawaited(_persistProgressForEpisode(current));
    setState(() {
      _episode = next;
      _episodeSegmentIndex = _segmentIndexForEpisode(next, source.episodeCount);
      _closeMenus();
    });
    widget.onEpisodeChanged(next);
  }

  /// 0-based segment list; group when episodeCount > 40 (same as detail page).
  List<({int start, int end, String label})> _episodeSegments(int count) {
    if (count <= 0) return const [];
    if (count <= 40) {
      return [(start: 0, end: count - 1, label: '1-$count')];
    }
    final segs = <({int start, int end, String label})>[];
    for (var i = 0; i < count; i += _episodeSegmentSize) {
      final end = (i + _episodeSegmentSize - 1).clamp(0, count - 1);
      segs.add((start: i, end: end, label: '${i + 1}-${end + 1}'));
    }
    return segs;
  }

  int _segmentIndexForEpisode(int episode1Based, int count) {
    final segs = _episodeSegments(count);
    if (segs.isEmpty) return 0;
    final zero = (episode1Based - 1).clamp(0, count - 1);
    final i = segs.indexWhere((s) => zero >= s.start && zero <= s.end);
    return i >= 0 ? i : 0;
  }

  void _openEpisodePanel() {
    _hideControlsTimer?.cancel();
    final count = _source?.episodeCount ?? 0;
    final multiSource = widget.sources.length > 1;
    if (count <= 1 && !multiSource) return;
    setState(() {
      final open = !_episodeOpen;
      _closeMenus();
      _episodeOpen = open;
      if (open) {
        _episodeSegmentIndex = _segmentIndexForEpisode(_episode, count);
        _controlsVisible = true;
      }
    });
  }

  Future<void> _manualSkipIntro() async {
    final intro = _skipStore?.of(widget.movie.id)?.introEnd;
    if (intro == null) return;
    final from = _position.inSeconds;
    setState(() => _showSkipIntroBtn = false);
    await _seekOnce(intro);
    _showChip(
      '已跳过片头 ${formatPlayerClock(intro)}',
      undo: true,
      onUndo: () {
        unawaited(_seekOnce(from));
      },
    );
  }

  Future<void> _persistProgress(
    HistoryStore? history, {
    double? overrideProgress,
  }) async {
    await _persistProgressForEpisode(
      _episode,
      history: history,
      overrideProgress: overrideProgress,
    );
  }

  Future<void> _persistProgressForEpisode(
    int episode, {
    HistoryStore? history,
    double? overrideProgress,
  }) async {
    if (!_alive) return;
    final store = history ?? _history;
    if (store == null) return;
    final source = _source;
    if (_player == null || !_mediaReady || source == null) return;
    if (_loadInFlight) return;
    final progress = overrideProgress ?? (_position.inMilliseconds / 1000.0);
    if (progress < 1) return;
    final skip = _skipStore?.of(widget.movie.id);
    await store.saveProgress(
      movieId: widget.movie.id,
      title: widget.movie.title,
      coverUrl: widget.movie.coverUrl,
      episodeIndex: episode,
      sourceId: source.id,
      episodeName: '第$episode集',
      progress: progress,
      duration: _duration.inMilliseconds / 1000.0,
      outroStart: skip?.outroStart?.toDouble(),
    );
  }

  Future<void> _togglePlay() async {
    final p = _player;
    if (p == null) return;
    if (_showAsPlaying) {
      _userPaused = true;
      await p.pause();
      _syncWakelock(playing: false);
      unawaited(_persistProgress(_history));
    } else {
      _userPaused = false;
      await p.play();
      _syncWakelock(playing: true);
    }
    if (_canUseContext) {
      setState(() => _controlsVisible = true);
      _scheduleHideControls();
    }
  }

  bool get _isPhoneForm {
    final metrics = AdaptiveScope.maybeOf(context);
    if (metrics == null) return false;
    // Use phone only — avoid TV/desktop. Tablet keeps manual FS button.
    return metrics.formFactor == AppFormFactor.phone;
  }

  bool get _windowIsLandscape {
    final size = MediaQuery.sizeOf(context);
    return size.width > size.height;
  }

  AppFormFactor get _playerFormFactor =>
      AdaptiveScope.maybeOf(context)?.formFactor ?? AppFormFactor.phone;

  /// After portrait-tap force, open rotate-back once settle is done.
  /// Skipped when system orientation lock keeps landscape until exit.
  void _scheduleUnlockOrientationsForConfirm(AppFormFactor ff) {
    _fsOrientSettleTimer?.cancel();
    if (_fsKeepLandscapeUntilExit) return;
    _fsOrientSettleTimer = Timer(const Duration(milliseconds: 1200), () {
      if (!_alive || !_fullscreen || _screenLocked) return;
      if (_fsKeepLandscapeUntilExit) return;
      _fsOrientUnlocked = true;
      // Require a real landscape metrics change after unlock before
      // treating rotate-back-to-portrait as "exit fullscreen".
      _fsUserConfirmedLandscape = false;
      _ignoreAutoOrientExitUntil =
          DateTime.now().add(const Duration(milliseconds: 900));
      unawaited(OrientationPolicy.playerFullscreenAllowPortraitExit(ff));
    });
  }

  /// Stay landscape for this FS session; ignore portrait / rotate-exit.
  void _keepLandscapeUntilFullscreenExit(AppFormFactor ff) {
    _fsKeepLandscapeUntilExit = true;
    _fsOrientUnlocked = false;
    _fsUserConfirmedLandscape = false;
    _fsOrientSettleTimer?.cancel();
    unawaited(OrientationPolicy.lockLandscapeForPlayback(ff));
  }

  /// Phone: landscape while watching → fullscreen; portrait → exit (unless locked).
  void _handleOrientationForFullscreen() {
    if (_orientationBusy || !_canUseContext) return;
    if (!_isPhoneForm) return;

    final landscape = _windowIsLandscape;
    if (!landscape) {
      _sawPortrait = true;
      if (!_fullscreen) return;
      if (_screenLocked) return;
      // System lock / keep-landscape: ignore portrait entirely.
      if (_fsKeepLandscapeUntilExit) {
        unawaited(
          OrientationPolicy.lockLandscapeForPlayback(_playerFormFactor),
        );
        return;
      }

      final ignoreUntil = _ignoreAutoOrientExitUntil;
      if (ignoreUntil != null && DateTime.now().isBefore(ignoreUntil)) {
        return;
      }

      // Portrait-tap path: orientations not unlocked yet → ignore.
      if (_fsForcedFromPortrait && !_fsOrientUnlocked) return;

      // Opened portrait after unlock but never confirmed landscape watch →
      // treat as system orientation lock: stay landscape until manual exit.
      // (Do NOT reschedule unlock — that caused landscape↔portrait thrash.)
      if (_fsForcedFromPortrait &&
          _fsOrientUnlocked &&
          !_fsUserConfirmedLandscape) {
        _keepLandscapeUntilFullscreenExit(_playerFormFactor);
        return;
      }

      // Confirmed landscape watch (or started in landscape) → exit on portrait.
      if (!_fsUserConfirmedLandscape) return;

      _orientationBusy = true;
      unawaited(
        _exitFullscreen().whenComplete(() {
          _orientationBusy = false;
        }),
      );
      return;
    }

    if (_fullscreen) {
      // Count as "横屏看过" only after free rotate is allowed — not while
      // lockLandscape is still forcing a landscape window on an upright phone.
      if (_fsOrientUnlocked && !_fsKeepLandscapeUntilExit) {
        _fsUserConfirmedLandscape = true;
      }
      return;
    }

    if (!_sawPortrait) return;
    final cool = _autoFsCoolUntil;
    if (cool != null && DateTime.now().isBefore(cool)) return;

    if (_player == null || !_mediaReady) return;
    if (_loading || _error != null || _loadInFlight) return;
    if (_userPaused) return;

    // Only gate the *start* of enter — never hold busy across Navigator.push.
    _orientationBusy = true;
    unawaited(
      _enterFullscreen().whenComplete(() {
        _orientationBusy = false;
      }),
    );
  }

  Future<void> _enterFullscreen() async {
    if (_fullscreen || _fsExiting || !_canUseContext) return;
    final ff = _playerFormFactor;
    final alreadyLandscape = _windowIsLandscape;
    final autoRotate = alreadyLandscape
        ? true
        : await OrientationPolicy.isAutoRotateEnabled();
    if (!_canUseContext || !mounted) return;

    _fsForcedFromPortrait = !alreadyLandscape;
    _fsKeepLandscapeUntilExit = !alreadyLandscape && !autoRotate;
    _fsOrientUnlocked = alreadyLandscape;
    // Landscape-started sessions are already "confirmed".
    // System-lock portrait-tap: never confirm / rotate-exit.
    _fsUserConfirmedLandscape = alreadyLandscape;
    _ignoreAutoOrientExitUntil =
        DateTime.now().add(const Duration(milliseconds: 1200));
    setState(() {
      _fullscreen = true;
      _controlsVisible = true;
    });
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _fsOrientSettleTimer?.cancel();
    if (alreadyLandscape) {
      await OrientationPolicy.playerFullscreenAllowPortraitExit(ff);
    } else {
      // Portrait tap → force landscape. System lock: keep until exit.
      // Free rotate: later unlock so real landscape watch can rotate-exit.
      await OrientationPolicy.lockLandscapeForPlayback(ff);
      if (!_fsKeepLandscapeUntilExit) {
        _scheduleUnlockOrientationsForConfirm(ff);
      }
    }
    if (!_canUseContext || !mounted) {
      _fullscreen = false;
      _fsForcedFromPortrait = false;
      _fsOrientUnlocked = false;
      _fsUserConfirmedLandscape = false;
      _fsKeepLandscapeUntilExit = false;
      return;
    }

    final nav = Navigator.of(context);
    final routeFuture = nav.push<void>(
      PageRouteBuilder<void>(
        opaque: true,
        barrierColor: Colors.black,
        pageBuilder: (ctx, animation, secondaryAnimation) {
          return PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (didPop) return;
              if (_screenLocked) {
                // Keep screen locked on edge-swipe / back; flash unlock button.
                setState(() => _lockHintVisible = true);
                _scheduleHideLockHint();
                return;
              }
              if (_anyMenuOpen) {
                setState(() {
                  _closeMenus();
                  _controlsVisible = true;
                });
                return;
              }
              unawaited(_exitFullscreen());
            },
            child: Scaffold(
              backgroundColor: Colors.black,
              body: _PlayerSurface(state: this, expand: true),
            ),
          );
        },
      ),
    );
    // Critical: release orientation gate so portrait can call _exitFullscreen
    // while this route is still showing.
    _orientationBusy = false;

    await routeFuture;
    if (!_alive) return;
    _fsOrientSettleTimer?.cancel();
    await OrientationPolicy.allowAll();
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    if (mounted) {
      _lockHintTimer?.cancel();
      setState(() {
        _fullscreen = false;
        _fsExiting = false;
        _fsForcedFromPortrait = false;
        _fsOrientUnlocked = false;
        _fsUserConfirmedLandscape = false;
        _fsKeepLandscapeUntilExit = false;
        _ignoreAutoOrientExitUntil = null;
        _screenLocked = false;
        _lockHintVisible = false;
        _controlsVisible = true;
        _closeMenus();
      });
      _scheduleHideControls();
    }
  }

  Future<void> _exitFullscreen() async {
    if (!_fullscreen || _fsExiting || !_canUseContext) return;
    if (!Navigator.of(context).canPop()) return;
    _fsExiting = true;
    // Suppress immediate re-enter if still landscape after manual exit.
    _autoFsCoolUntil = DateTime.now().add(
      Duration(milliseconds: _windowIsLandscape ? 1500 : 600),
    );
    // Next frame avoids _dependents.isEmpty when exit races immersive metrics.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_alive || !mounted) return;
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    });
  }

  void _markIntro() {
    final store = _skipStore;
    if (_player == null || store == null) return;
    final sec = _position.inSeconds;
    if (sec < 5) {
      _showChip('请先播到片头结束位置再标记');
      return;
    }
    final prev = store.of(widget.movie.id);
    if (prev?.outroStart != null && sec >= prev!.outroStart! - 30) {
      _showChip('片头需早于片尾');
      return;
    }
    _undoMarker = prev;
    store.save(
      widget.movie.id,
      MovieSkipMarker(
        introEnd: sec,
        outroStart: prev?.outroStart,
        autoSkipIntro: prev?.autoSkipIntro ?? true,
        autoSkipOutro: prev?.autoSkipOutro ?? true,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    setState(() => _moreOpen = false);
    _showChip(
      prev?.introEnd != null
          ? '片头已更新为 ${formatPlayerClock(sec)}'
          : '已记下片头 ${formatPlayerClock(sec)}',
      undo: true,
      onUndo: _undoMark,
    );
  }

  void _markOutro() {
    final store = _skipStore;
    if (_player == null || store == null) return;
    final sec = _position.inSeconds;
    final dur = _duration.inSeconds;
    if (sec < 30) {
      _showChip('请先播到片尾开始位置再标记');
      return;
    }
    if (dur > 0 && sec > dur - 5) {
      _showChip('再往前一点标记更合适');
      return;
    }
    final prev = store.of(widget.movie.id);
    if (prev?.introEnd != null && sec <= prev!.introEnd! + 30) {
      _showChip('片尾需晚于片头');
      return;
    }
    _undoMarker = prev;
    store.save(
      widget.movie.id,
      MovieSkipMarker(
        introEnd: prev?.introEnd,
        outroStart: sec,
        autoSkipIntro: prev?.autoSkipIntro ?? true,
        autoSkipOutro: prev?.autoSkipOutro ?? true,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    setState(() => _moreOpen = false);
    _showChip(
      prev?.outroStart != null
          ? '片尾已更新为 ${formatPlayerClock(sec)}'
          : '已记下片尾 ${formatPlayerClock(sec)}',
      undo: true,
      onUndo: _undoMark,
    );
  }

  void _toggleAutoSkipIntro(bool value) {
    final store = _skipStore;
    if (store == null) return;
    final prev = store.of(widget.movie.id);
    store.save(
      widget.movie.id,
      MovieSkipMarker(
        introEnd: prev?.introEnd,
        outroStart: prev?.outroStart,
        autoSkipIntro: value,
        autoSkipOutro: prev?.autoSkipOutro ?? true,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    setState(() {});
    _showChip(value ? '已开启自动跳片头' : '已关闭自动跳片头');
  }

  void _toggleAutoSkipOutro(bool value) {
    final store = _skipStore;
    if (store == null) return;
    final prev = store.of(widget.movie.id);
    store.save(
      widget.movie.id,
      MovieSkipMarker(
        introEnd: prev?.introEnd,
        outroStart: prev?.outroStart,
        autoSkipIntro: prev?.autoSkipIntro ?? true,
        autoSkipOutro: value,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    setState(() {});
    _showChip(value ? '已开启片尾自动下一集' : '已关闭片尾自动下一集');
  }

  void _undoMark() {
    final store = _skipStore;
    final snap = _undoMarker;
    if (store == null) return;
    if (snap == null) {
      store.save(
        widget.movie.id,
        MovieSkipMarker(updatedAt: DateTime.now().millisecondsSinceEpoch),
      );
    } else {
      store.save(widget.movie.id, snap);
    }
    _undoMarker = null;
    _showChip('已撤销');
    setState(() {});
  }

  // Horizontal drag = same scrub as progress bar; vertical = brightness/volume.
  void _onPanStart(DragStartDetails d, Size size) {
    if (_screenLocked) return;
    _gestureOrigin = d.localPosition;
    _dragGesture = _DragGesture.none;
    _gestureStartVolume = _volume;
    _gestureStartBrightness = _brightness;
    _gestureStartPos = _scrubbing
        ? _scrubSeconds
        : _position.inMilliseconds / 1000.0;
    _volumeSyncedForDrag = !DeviceControl.isSupported;
    _brightnessSyncedForDrag = !DeviceControl.isSupported;
    if (DeviceControl.isSupported) {
      final gen = ++_gestureGen;
      unawaited(() async {
        final vol = await DeviceControl.getVolume();
        final bri = await DeviceControl.getBrightness();
        if (!_alive || gen != _gestureGen) return;
        if (vol != null) {
          _volume = vol;
          _gestureStartVolume = vol;
        }
        _volumeSyncedForDrag = true;
        if (bri != null) {
          _brightness = bri;
          _gestureStartBrightness = bri;
        }
        _brightnessSyncedForDrag = true;
      }());
    }
  }

  void _onPanUpdate(DragUpdateDetails d, Size size) {
    if (_screenLocked) return;
    final origin = _gestureOrigin;
    if (origin == null || size.width <= 0 || size.height <= 0) return;
    final dx = d.localPosition.dx - origin.dx;
    final dy = d.localPosition.dy - origin.dy;

    if (_dragGesture == _DragGesture.none) {
      if (dx.abs() < 12 && dy.abs() < 12) return;
      if (dx.abs() >= dy.abs()) {
        _dragGesture = _DragGesture.seek;
        _hideControlsTimer?.cancel();
        _cancelSeekRetry();
        setState(() {
          _scrubbing = true;
          _controlsVisible = true;
          _scrubSeconds = _gestureStartPos;
        });
      } else {
        _dragGesture = origin.dx < size.width / 2
            ? _DragGesture.brightness
            : _DragGesture.volume;
      }
    }

    if (_dragGesture == _DragGesture.seek) {
      final dur = _duration.inMilliseconds / 1000.0;
      if (dur <= 0) return;
      // Full-width swipe ≈ scrub across a useful range (same as dragging the bar).
      final delta = dx / size.width * math.min(180, dur);
      final next = (_gestureStartPos + delta).clamp(0.0, dur);
      setState(() => _scrubSeconds = next);
    } else if (_dragGesture == _DragGesture.volume) {
      if (!_volumeSyncedForDrag) return;
      final next = (_gestureStartVolume - dy / size.height).clamp(0.0, 1.0);
      _volume = next;
      if (DeviceControl.isSupported) {
        unawaited(DeviceControl.setVolume(next));
      } else {
        unawaited(_player?.setVolume(next * 100));
      }
      setState(() {});
    } else if (_dragGesture == _DragGesture.brightness) {
      if (!_brightnessSyncedForDrag) return;
      final minBri = DeviceControl.isSupported ? 0.0 : 0.2;
      final next =
          (_gestureStartBrightness - dy / size.height).clamp(minBri, 1.0);
      _brightness = next;
      if (DeviceControl.isSupported) {
        _brightnessModified = true;
        unawaited(DeviceControl.setBrightness(next));
      }
      setState(() {});
    }
  }

  Future<void> _onPanEnd(DragEndDetails d) async {
    if (_screenLocked) {
      _dragGesture = _DragGesture.none;
      _gestureOrigin = null;
      return;
    }
    final wasSeek = _dragGesture == _DragGesture.seek;
    final seekTo = _scrubSeconds;
    setState(() {
      _dragGesture = _DragGesture.none;
      _gestureOrigin = null;
      if (wasSeek) _scrubbing = false;
    });
    if (wasSeek && _duration.inMilliseconds > 0) {
      await _seekOnce(seekTo.round());
      unawaited(_persistProgress(_history, overrideProgress: seekTo));
    }
    _scheduleHideControls();
  }

  void _onScrubStart(double seconds) {
    _hideControlsTimer?.cancel();
    _cancelSeekRetry();
    setState(() {
      _scrubbing = true;
      _scrubSeconds = seconds;
      _controlsVisible = true;
    });
  }

  void _onScrubUpdate(double seconds) {
    setState(() => _scrubSeconds = seconds);
  }

  Future<void> _onScrubEnd(double seconds) async {
    setState(() => _scrubbing = false);
    if (_duration.inMilliseconds > 0) {
      await _seekOnce(seconds.round());
      unawaited(_persistProgress(_history, overrideProgress: seconds));
    }
    _scheduleHideControls();
  }

  double _inlinePlayerHeight(BuildContext context) {
    final metrics = AdaptiveScope.maybeOf(context);
    final formFactor = metrics?.formFactor ?? AppFormFactor.phone;
    final isLandscape = metrics?.isLandscape ?? _windowIsLandscape;
    final size = MediaQuery.sizeOf(context);
    // Phone portrait: H5-taller dock; tablet/desktop portrait: clean 16:9.
    if (!isLandscape) {
      if (formFactor == AppFormFactor.phone) {
        return size.width * 9 / 16 * 1.3;
      }
      return size.width * 9 / 16;
    }
    return size.height * (formFactor == AppFormFactor.tv ? 0.55 : 0.42);
  }

  @override
  Widget build(BuildContext context) {
    final fills = widget.fillsAvailable;

    if (_fullscreen) {
      if (fills) {
        return const ColoredBox(
          color: Colors.black,
          child: Center(
            child: Text('全屏播放中', style: TextStyle(color: Colors.white54)),
          ),
        );
      }
      return ColoredBox(
        color: Colors.black,
        child: SizedBox(
          height: _inlinePlayerHeight(context),
          width: double.infinity,
          child: const Center(
            child: Text('全屏播放中', style: TextStyle(color: Colors.white54)),
          ),
        ),
      );
    }

    final surface = _PlayerSurface(
      state: this,
      expand: false,
      richChrome: fills,
    );
    if (fills) {
      return ColoredBox(color: Colors.black, child: surface);
    }
    return ColoredBox(
      color: Colors.black,
      child: SizedBox(
        height: _inlinePlayerHeight(context),
        width: double.infinity,
        child: surface,
      ),
    );
  }
}

class _PlayerSurface extends StatelessWidget {
  const _PlayerSurface({
    required this.state,
    required this.expand,
    this.richChrome = false,
  });

  final _MeimeiPlayerState state;
  /// True only inside the real fullscreen overlay route.
  final bool expand;
  /// Tablet/desktop wide dock: show aspect / mark / episode without FS.
  final bool richChrome;

  bool get _chrome => expand || richChrome;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state._uiEpoch,
      builder: (context, _) => _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    final s = state;

    Widget body;
    if (s._loading) {
      body = const Center(child: CircularProgressIndicator(color: _biliPink));
    } else if (s._error != null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: .min,
            children: [
              const Icon(
                Icons.wifi_off_rounded,
                size: 48,
                color: Colors.white54,
              ),
              const SizedBox(height: 12),
              Text(
                s._error!,
                textAlign: .center,
                style: const TextStyle(color: Colors.white70, fontSize: 14),
              ),
              const SizedBox(height: 12),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: _biliPink),
                onPressed: () => s._retryCurrent(resetBudget: true),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    } else if (!s._mediaReady || s._videoController == null) {
      body = const Center(
        child: Text('准备播放…', style: TextStyle(color: Colors.white70)),
      );
    } else {
      body = LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, constraints.maxHeight);
          final pad = expand ? MediaQuery.paddingOf(context) : EdgeInsets.zero;
          final menuMaxH = math.max(
            120.0,
            size.height - pad.top - pad.bottom - 72,
          );
          return GestureDetector(
            behavior: .opaque,
            onTap: s._toggleControls,
            onDoubleTap: s._screenLocked ? null : s._togglePlay,
            onPanStart: s._screenLocked ? null : (d) => s._onPanStart(d, size),
            onPanUpdate:
                s._screenLocked ? null : (d) => s._onPanUpdate(d, size),
            onPanEnd: s._screenLocked ? null : s._onPanEnd,
            child: Stack(
              fit: .expand,
              children: [
                _videoLayer(s),
                if (s._isSeekOrBuffering)
                  const Center(
                    child: CircularProgressIndicator(color: _biliPink),
                  ),
                if (!s._screenLocked &&
                    (s._dragGesture == _DragGesture.volume ||
                        s._dragGesture == _DragGesture.brightness))
                  _sideHud(s),
                if (!s._screenLocked && s._chipText != null) _chip(s, pad),
                if (!s._screenLocked && s._outroCountdown > 0)
                  _outroBanner(s, pad),
                if (!s._screenLocked && s._showSkipIntroBtn)
                  Positioned(
                    right: 12 + pad.right,
                    bottom: pad.bottom +
                        (_chrome
                            ? (s._controlsVisible ? 108 : 72)
                            : (s._controlsVisible ? 78 : 56)),
                    child: _floatSkip('跳过片头', s._manualSkipIntro),
                  ),
                if (!s._screenLocked && s._controlsVisible)
                  _controls(
                    context,
                    s,
                    expand: expand,
                    chrome: _chrome,
                  ),
                if (!s._screenLocked && s._speedMenuOpen)
                  _speedMenu(s, pad, menuMaxH),
                if (!s._screenLocked && _chrome && s._aspectMenuOpen)
                  _aspectMenu(s, pad, menuMaxH),
                if (!s._screenLocked && _chrome && s._moreOpen)
                  _moreMenu(s, pad, menuMaxH),
                if (!s._screenLocked && _chrome && s._sleepMenuOpen)
                  _sleepMenu(s, pad, menuMaxH),
                if (!s._screenLocked && _chrome && s._episodeOpen)
                  _episodePanel(s),
                // Fullscreen lock / unlock affordance (B站式左侧悬浮).
                if (expand &&
                    !s._screenLocked &&
                    s._controlsVisible &&
                    !s._anyMenuOpen)
                  _lockButton(s, pad, locked: false),
                if (expand && s._screenLocked && s._lockHintVisible)
                  _lockButton(s, pad, locked: true),
              ],
            ),
          );
        },
      );
    }

    return ColoredBox(color: Colors.black, child: body);
  }

  Widget _videoLayer(_MeimeiPlayerState s) {
    // Same layout as pre-media_kit: AspectRatio + fill (like VideoPlayer).
    final native = s._videoAspect <= 0 ? 16 / 9 : s._videoAspect;
    Widget painted = Video(
      controller: s._videoController!,
      controls: NoVideoControls,
      fill: Colors.black,
      fit: .fill,
      wakelock: false,
    );
    // Device brightness uses the system backlight; overlay only as fallback.
    if (!DeviceControl.isSupported) {
      painted = ColorFiltered(
        colorFilter: ColorFilter.mode(
          Colors.black.withValues(alpha: 1 - s._brightness),
          BlendMode.darken,
        ),
        child: painted,
      );
    }

    Widget fitted(BoxFit fit) {
      return FittedBox(
        fit: fit,
        clipBehavior: .hardEdge,
        child: SizedBox(width: native * 100, height: 100, child: painted),
      );
    }

    switch (s._aspectMode) {
      case _AspectMode.contain:
        return Center(
          child: AspectRatio(aspectRatio: native, child: painted),
        );
      case _AspectMode.ratio16_9:
        return Center(
          child: AspectRatio(aspectRatio: 16 / 9, child: fitted(.cover)),
        );
      case _AspectMode.ratio4_3:
        return Center(
          child: AspectRatio(aspectRatio: 4 / 3, child: fitted(.cover)),
        );
      case _AspectMode.cover:
        return SizedBox.expand(child: fitted(.cover));
    }
  }

  Widget _lockButton(
    _MeimeiPlayerState s,
    EdgeInsets pad, {
    required bool locked,
  }) {
    return Positioned(
      left: 16 + pad.left,
      top: pad.top,
      bottom: pad.bottom,
      child: Center(
        child: Material(
          color: const Color(0x99000000),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: locked ? s._unlockScreen : s._lockScreen,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Icon(
                locked ? Icons.lock_open_rounded : Icons.lock_outline_rounded,
                color: Colors.white,
                size: 24,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _sideHud(_MeimeiPlayerState s) {
    final isVol = s._dragGesture == _DragGesture.volume;
    final icon = isVol
        ? (s._volume <= 0.01
            ? Icons.volume_off
            : s._volume < 0.5
                ? Icons.volume_down
                : Icons.volume_up)
        : Icons.brightness_6;
    final briNorm = DeviceControl.isSupported
        ? s._brightness
        : ((s._brightness - 0.2) / 0.8);
    final pct = ((isVol ? s._volume : briNorm) * 100).round().clamp(0, 100);
    final bar = (isVol ? s._volume : briNorm).clamp(0.0, 1.0);

    return Center(
      child: _HudPill(
        child: Column(
          mainAxisSize: .min,
          children: [
            Row(
              mainAxisSize: .min,
              children: [
                Icon(icon, color: Colors.white, size: 22),
                const SizedBox(width: 8),
                Text('$pct%', style: const TextStyle(color: Colors.white, fontSize: 15)),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: 120,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: bar.clamp(0.0, 1.0),
                  minHeight: 3,
                  backgroundColor: Colors.white24,
                  color: _biliPink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(_MeimeiPlayerState s, EdgeInsets pad) {
    return Positioned(
      top: (_chrome ? 56 : 40) + pad.top,
      left: 16 + pad.left,
      right: 16 + pad.right,
      child: Center(
        child: Material(
          color: const Color(0xCC000000),
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              mainAxisSize: .min,
              children: [
                Flexible(
                  child: Text(
                    s._chipText!,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ),
                if (s._chipUndo) ...[
                  const SizedBox(width: 10),
                  GestureDetector(
                    onTap: () {
                      s._chipUndoAction?.call();
                      s.setState(() {
                        s._chipText = null;
                        s._chipUndo = false;
                        s._chipUndoAction = null;
                      });
                    },
                    child: const Text(
                      '撤销',
                      style: TextStyle(color: _biliPink, fontWeight: .w600),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _outroBanner(_MeimeiPlayerState s, EdgeInsets pad) {
    return Positioned(
      left: 12 + pad.left,
      right: 12 + pad.right,
      bottom: (_chrome ? 84 : 60) + pad.bottom,
      child: Center(
        child: Material(
          color: const Color(0xCC141414),
          borderRadius: BorderRadius.circular(22),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
            child: Row(
              mainAxisSize: .min,
              children: [
                Text(
                  '${s._outroCountdown}s 后下一集',
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
                const SizedBox(width: 4),
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(40, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    visualDensity: .compact,
                  ),
                  onPressed: s._cancelOutroCountdown,
                  child: const Text(
                    '取消',
                    style: TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _floatSkip(String label, VoidCallback onTap) {
    return Material(
      color: const Color(0xE6121212),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: .w600,
            ),
          ),
        ),
      ),
    );
  }

  Widget _speedMenu(_MeimeiPlayerState s, EdgeInsets pad, double maxHeight) {
    return Positioned(
      right: 8 + pad.right,
      bottom: 56 + pad.bottom,
      child: Material(
        color: const Color(0xF2141414),
        borderRadius: BorderRadius.circular(10),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: .min,
              children: [
                for (final speed in _MeimeiPlayerState._speeds)
                  InkWell(
                    onTap: () async {
                      await s._setSpeed(speed);
                      s.setState(() => s._speedMenuOpen = false);
                      s._scheduleHideControls();
                    },
                    child: SizedBox(
                      width: 80,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Text(
                          '${speed == speed.roundToDouble() ? speed.toInt() : speed}x',
                          textAlign: .center,
                          style: TextStyle(
                            color: s._speed == speed ? _biliPink : Colors.white,
                            fontWeight: s._speed == speed ? .w700 : .w400,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _aspectMenu(_MeimeiPlayerState s, EdgeInsets pad, double maxHeight) {
    return Positioned(
      right: 8 + pad.right,
      bottom: 56 + pad.bottom,
      child: Material(
        color: const Color(0xF2141414),
        borderRadius: BorderRadius.circular(10),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: .min,
              children: [
                for (final mode in _AspectMode.values)
                  InkWell(
                    onTap: () {
                      s.setState(() {
                        s._aspectMode = mode;
                        s._aspectMenuOpen = false;
                      });
                      unawaited(s._persistAspectMode(mode));
                      s._showChip('画面：${mode.label}');
                      s._scheduleHideControls();
                    },
                    child: SizedBox(
                      width: 88,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Text(
                          mode.label,
                          textAlign: .center,
                          style: TextStyle(
                            color:
                                s._aspectMode == mode ? _biliPink : Colors.white,
                            fontWeight: s._aspectMode == mode ? .w700 : .w400,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _episodePanel(_MeimeiPlayerState s) {
    final count = s._source?.episodeCount ?? 0;
    final sources = s.widget.sources;
    final multiSource = sources.length > 1;
    if (count <= 1 && !multiSource) return const SizedBox.shrink();
    final segs = s._episodeSegments(count);
    final useGroups = segs.length > 1;
    final seg = segs.isEmpty
        ? null
        : segs[s._episodeSegmentIndex.clamp(0, segs.length - 1)];
    final eps = seg == null
        ? const <int>[]
        : [for (var i = seg.start; i <= seg.end; i++) i + 1];
    final showEpisodes = count > 1;

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Material(
        color: const Color(0xF2141414),
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: multiSource && showEpisodes
                  ? (useGroups ? 340 : 280)
                  : (useGroups ? 280 : 220),
            ),
            child: Column(
              crossAxisAlignment: .stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
                  child: Row(
                    children: [
                      Text(
                        showEpisodes ? '选集' : '线路',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: .w600,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        visualDensity: .compact,
                        onPressed: () {
                          s.setState(() => s._episodeOpen = false);
                          s._scheduleHideControls();
                        },
                        icon: const Icon(Icons.close, color: Colors.white70),
                      ),
                    ],
                  ),
                ),
                if (multiSource)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SizedBox(
                      height: 36,
                      child: ListView.separated(
                        scrollDirection: .horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        itemCount: sources.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (context, i) {
                          final selected = i == s._sourceIndex;
                          final label = sources[i].label.trim().isEmpty
                              ? '线路${i + 1}'
                              : sources[i].label;
                          return Material(
                            color: selected ? _biliPink : Colors.white12,
                            borderRadius: BorderRadius.circular(16),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () => s._switchSourceFromPanel(i),
                              child: Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  child: Text(
                                    label,
                                    style: TextStyle(
                                      color: selected
                                          ? Colors.white
                                          : Colors.white70,
                                      fontSize: 12,
                                      fontWeight: selected ? .w700 : .w500,
                                      height: 1.2,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                if (showEpisodes && useGroups)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SizedBox(
                      height: 36,
                      child: ListView.separated(
                        scrollDirection: .horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        itemCount: segs.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (context, i) {
                          final selected = i == s._episodeSegmentIndex;
                          return Material(
                            color: selected ? _biliPink : Colors.white12,
                            borderRadius: BorderRadius.circular(16),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () => s.setState(
                                () => s._episodeSegmentIndex = i,
                              ),
                              child: Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  child: Text(
                                    segs[i].label,
                                    style: TextStyle(
                                      color: selected
                                          ? Colors.white
                                          : Colors.white70,
                                      fontSize: 12,
                                      fontWeight: selected ? .w700 : .w500,
                                      height: 1.2,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                if (showEpisodes)
                  Expanded(
                    child: GridView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 64,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        childAspectRatio: 1.4,
                      ),
                      itemCount: eps.length,
                      itemBuilder: (context, i) {
                        final ep = eps[i];
                        final selected = ep == s._episode;
                        return Material(
                          color: selected ? _biliPink : Colors.white12,
                          borderRadius: BorderRadius.circular(8),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => s._jumpToEpisode(
                              ep,
                              tip: '正在播放第$ep集',
                            ),
                            child: Center(
                              child: Text(
                                '$ep',
                                style: TextStyle(
                                  color: selected
                                      ? Colors.white
                                      : Colors.white70,
                                  fontWeight: selected ? .w700 : .w500,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  )
                else
                  const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _moreMenu(_MeimeiPlayerState s, EdgeInsets pad, double maxHeight) {
    final marker = s._skipStore?.of(s.widget.movie.id);
    final introLabel = marker?.introEnd != null
        ? '片头结束 ${formatPlayerClock(marker!.introEnd!)}'
        : '片头结束';
    final outroLabel = marker?.outroStart != null
        ? '片尾开始 ${formatPlayerClock(marker!.outroStart!)}'
        : '片尾开始';
    final hasIntro = marker?.introEnd != null;
    final hasOutro = marker?.outroStart != null;
    final autoIntro = marker?.autoSkipIntro ?? true;
    final autoOutro = marker?.autoSkipOutro ?? true;

    return Positioned(
      right: 8 + pad.right,
      bottom: 56 + pad.bottom,
      child: Material(
        color: const Color(0xF2141414),
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: 180,
            maxWidth: 240,
            maxHeight: maxHeight,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: .min,
              crossAxisAlignment: .stretch,
              children: [
                _menuBtn(introLabel, s._markIntro),
                _menuBtn(outroLabel, s._markOutro),
                if (hasIntro || hasOutro) ...[
                  const Divider(height: 1, color: Colors.white12),
                  if (hasIntro)
                    SwitchListTile(
                      dense: true,
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 12),
                      title: const Text(
                        '自动跳过片头',
                        style: TextStyle(color: Colors.white, fontSize: 13),
                      ),
                      value: autoIntro,
                      activeThumbColor: _biliPink,
                      onChanged: s._toggleAutoSkipIntro,
                    ),
                  if (hasOutro)
                    SwitchListTile(
                      dense: true,
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 12),
                      title: const Text(
                        '片尾自动下一集',
                        style: TextStyle(color: Colors.white, fontSize: 13),
                      ),
                      value: autoOutro,
                      activeThumbColor: _biliPink,
                      onChanged: s._toggleAutoSkipOutro,
                    ),
                ],
                const Divider(height: 1, color: Colors.white12),
                _menuBtn(
                  s._sleepMode == _SleepMode.off
                      ? '定时关闭'
                      : '定时关闭 · ${s._sleepMode.label}',
                  s._openSleepMenu,
                  accent: s._sleepMode != _SleepMode.off,
                ),
                _menuBtn('收起', () {
                  s.setState(() => s._moreOpen = false);
                  s._scheduleHideControls();
                }),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Third-level panel: sleep timer options.
  Widget _sleepMenu(_MeimeiPlayerState s, EdgeInsets pad, double maxHeight) {
    return Positioned(
      right: 8 + pad.right,
      bottom: 56 + pad.bottom,
      child: Material(
        color: const Color(0xF2141414),
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: 180,
            maxWidth: 240,
            maxHeight: maxHeight,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: .min,
              crossAxisAlignment: .stretch,
              children: [
                InkWell(
                  onTap: () {
                    s.setState(() {
                      s._sleepMenuOpen = false;
                      s._moreOpen = true;
                    });
                  },
                  child: const Padding(
                    padding: EdgeInsets.fromLTRB(12, 12, 16, 8),
                    child: Row(
                      children: [
                        Icon(
                          Icons.arrow_back_ios_new,
                          color: Colors.white70,
                          size: 14,
                        ),
                        SizedBox(width: 6),
                        Text(
                          '定时关闭',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 1, color: Colors.white12),
                for (final mode in _SleepMode.values)
                  _sleepMenuBtn(s, mode.label, mode),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _menuBtn(
    String label,
    VoidCallback onTap, {
    bool accent = false,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Text(
          label,
          style: TextStyle(
            color: accent ? _biliPink : Colors.white,
            fontWeight: accent ? FontWeight.w700 : FontWeight.w400,
          ),
        ),
      ),
    );
  }

  Widget _sleepMenuBtn(_MeimeiPlayerState s, String label, _SleepMode mode) {
    final active = s._sleepMode == mode;
    return InkWell(
      onTap: () {
        s._setSleepMode(mode);
        s.setState(() => s._sleepMenuOpen = false);
        s._scheduleHideControls();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: active ? _biliPink : Colors.white,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ),
            if (active)
              const Icon(Icons.check_rounded, color: _biliPink, size: 18),
          ],
        ),
      ),
    );
  }

  Widget _controls(
    BuildContext context,
    _MeimeiPlayerState s, {
    required bool expand,
    required bool chrome,
  }) {
    if (!s._mediaReady || s._videoController == null) {
      return const SizedBox.shrink();
    }
    final accent = MeimeiPalette.of(context).accent;
    final pos = s._position;
    final dur = s._duration;
    final buffered = s._buffered;
    final showPlaying = s._showAsPlaying;
    final speedLabel =
        s._speed == s._speed.roundToDouble() ? '${s._speed.toInt()}x' : '${s._speed}x';
    final aspectLabel = s._aspectMode.label;
    final displayPos = s._scrubbing
        ? Duration(milliseconds: (s._scrubSeconds * 1000).round())
        : pos;
    final maxMs = math.max(1.0, dur.inMilliseconds.toDouble());
    final playMs = dur.inMilliseconds == 0
        ? 0.0
        : (s._scrubbing
                ? s._scrubSeconds * 1000
                : pos.inMilliseconds.toDouble())
            .clamp(0.0, maxMs);
    final bufferMs =
        buffered.inMilliseconds.toDouble().clamp(playMs, maxMs);

    final pad = MediaQuery.paddingOf(context);
    return Positioned.fill(
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: .topCenter,
            end: .bottomCenter,
            colors: [
              Color(0x99000000),
              Color(0x00000000),
              Color(0x00000000),
              Color(0xCC000000),
            ],
            stops: [0, 0.22, 0.55, 1],
          ),
        ),
        child: Padding(
          padding: expand
              ? EdgeInsets.fromLTRB(pad.left, pad.top, pad.right, pad.bottom)
              : EdgeInsets.zero,
          child: Column(
          children: [
            // Wide dock (chrome && !expand): detail page owns top nav — skip
            // title/episode here to avoid overlapping cast/favorite/share.
            if (expand || !chrome)
              Padding(
                padding: EdgeInsets.fromLTRB(4, 4, expand ? 8 : 108, 0),
                child: Row(
                  children: [
                    if (expand)
                      IconButton(
                        onPressed: s._exitFullscreen,
                        icon: const Icon(
                          Icons.arrow_back_ios_new,
                          color: Colors.white,
                          size: 18,
                        ),
                      ),
                    Expanded(
                      child: Text(
                        s.widget.movie.title,
                        maxLines: 1,
                        overflow: .ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    if (expand &&
                        ((s._source?.episodeCount ?? 0) > 1 ||
                            s.widget.sources.length > 1))
                      TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          visualDensity: .compact,
                          backgroundColor: s._episodeOpen
                              ? const Color(0x33FB7299)
                              : Colors.white12,
                        ),
                        onPressed: s._openEpisodePanel,
                        child: Text(
                          (s._source?.episodeCount ?? 0) > 1
                              ? '第${s._episode}集 ▾'
                              : '线路 ▾',
                          style: TextStyle(
                            color: s._episodeOpen ? _biliPink : Colors.white,
                            fontSize: 13,
                            fontWeight: .w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            const Spacer(),
            // Big play only when user paused — not while seeking/buffering.
            if (!showPlaying && !s._isSeekOrBuffering)
              IconButton(
                onPressed: s._togglePlay,
                iconSize: 80,
                icon: const Icon(Icons.play_circle_filled, color: Colors.white70),
              ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 2, 4),
              child: Row(
                children: [
                  IconButton(
                    visualDensity: .compact,
                    onPressed: s._togglePlay,
                    icon: Icon(
                      showPlaying ? Icons.pause : Icons.play_arrow,
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    formatPlayerClock(displayPos.inSeconds),
                    style: const TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                  Expanded(
                    child: SliderTheme(
                      data: SliderThemeData(
                        trackHeight: 3,
                        thumbShape: s._thumbImage != null
                            ? PlayerThumbShape(image: s._thumbImage!, size: 22)
                            : RoundSliderThumbShape(
                                enabledThumbRadius: 7,
                              ),
                        overlayShape:
                            const RoundSliderOverlayShape(overlayRadius: 14),
                        activeTrackColor: accent,
                        secondaryActiveTrackColor:
                            accent.withValues(alpha: 0.38),
                        inactiveTrackColor: Colors.white24,
                        thumbColor: accent,
                        overlayColor: accent.withValues(alpha: 0.18),
                      ),
                      child: Slider(
                        value: playMs,
                        secondaryTrackValue: bufferMs,
                        max: maxMs,
                        onChangeStart: (value) =>
                            s._onScrubStart(value / 1000.0),
                        onChanged: (value) =>
                            s._onScrubUpdate(value / 1000.0),
                        onChangeEnd: (value) =>
                            s._onScrubEnd(value / 1000.0),
                      ),
                    ),
                  ),
                  Text(
                    formatPlayerClock(dur.inSeconds),
                    style: const TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(36, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      visualDensity: .compact,
                    ),
                    onPressed: () {
                      s._hideControlsTimer?.cancel();
                      s.setState(() {
                        final open = !s._speedMenuOpen;
                        s._closeMenus();
                        s._speedMenuOpen = open;
                        if (open) s._controlsVisible = true;
                      });
                    },
                    child: Text(
                      speedLabel,
                      style: TextStyle(
                        color: s._speedMenuOpen ? _biliPink : Colors.white,
                        fontSize: 12,
                        fontWeight: .w600,
                      ),
                    ),
                  ),
                  if (chrome)
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(36, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        visualDensity: .compact,
                      ),
                      onPressed: () {
                        s._hideControlsTimer?.cancel();
                        s.setState(() {
                          final open = !s._aspectMenuOpen;
                          s._closeMenus();
                          s._aspectMenuOpen = open;
                          if (open) s._controlsVisible = true;
                        });
                      },
                      child: Text(
                        aspectLabel,
                        style: TextStyle(
                          color: s._aspectMenuOpen ||
                                  s._aspectMode != _AspectMode.contain
                              ? _biliPink
                              : Colors.white,
                          fontSize: 12,
                          fontWeight: .w600,
                        ),
                      ),
                    ),
                  if (chrome)
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(36, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        visualDensity: .compact,
                      ),
                      onPressed: () {
                        s._hideControlsTimer?.cancel();
                        s.setState(() {
                          final open = !s._moreOpen;
                          s._closeMenus();
                          s._moreOpen = open;
                          if (open) s._controlsVisible = true;
                        });
                      },
                      child: Text(
                        '标记',
                        style: TextStyle(
                          color: s._moreOpen ||
                                  s._sleepMenuOpen ||
                                  s._sleepMode != _SleepMode.off
                              ? _biliPink
                              : Colors.white,
                          fontSize: 12,
                          fontWeight: .w600,
                        ),
                      ),
                    ),
                  IconButton(
                    visualDensity: .compact,
                    onPressed:
                        expand ? s._exitFullscreen : s._enterFullscreen,
                    icon: Icon(
                      expand ? Icons.fullscreen_exit : Icons.fullscreen,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        ),
      ),
    );
  }
}

class _HudPill extends StatelessWidget {
  const _HudPill({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xCC000000),
        borderRadius: BorderRadius.circular(10),
      ),
      child: child,
    );
  }
}

class ApiPlayException implements Exception {
  ApiPlayException(this.message);
  final String message;
  @override
  String toString() => message;
}
