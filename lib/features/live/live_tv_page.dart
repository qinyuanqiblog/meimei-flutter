import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:lpinyin/lpinyin.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';

import '../../core/theme/meimei_palette.dart';
import '../../data/iptv/iptv_health.dart';
import '../../data/iptv/iptv_localize.dart';
import '../../data/iptv/iptv_models.dart';
import '../../data/iptv/iptv_repository.dart';
import '../../data/iptv/iptv_sources.dart';
import '../../state/player_settings_store.dart';
import 'live_player_view.dart';
import 'live_widgets.dart';

/// Live TV: one merged catalog built from every enabled source, with a
/// background health probe so playable lines are tried first.
///
/// The user never has to think about “sources” or “lines”: channels that
/// cannot be played are hidden, and a failing line is swapped automatically.
class LiveTvPage extends StatefulWidget {
  const LiveTvPage({super.key});

  @override
  State<LiveTvPage> createState() => _LiveTvPageState();
}

class _SearchKey {
  const _SearchKey(this.name, this.pinyin, this.initials);
  final String name;
  final String pinyin;
  final String initials;
}

class _LiveTvPageState extends State<LiveTvPage> with WidgetsBindingObserver {
  static const _bufferFailTimeout = Duration(seconds: 12);
  static const _slowBufferAfter = 3; // seconds
  static const _maxRecents = 20;

  final _repo = IptvRepository();
  final _health = IptvHealth();
  final _levels = LiveDeviceLevels();

  StreamSubscription<IptvCatalogEvent>? _catalogSub;
  Timer? _healthThrottle;

  /// How many channels outside the category being browsed may still be probed
  /// in the background during this visit (cold-start trickle, not a full scan).
  int _bgProbeBudget = 150;

  /// First catalog snapshot shown / initial channel started.
  bool _started = false;
  bool _prefsLoaded = false;

  /// Network sync of the catalog still running.
  bool _syncing = false;

  /// Per-source status for the “数据来源” sheet.
  Map<String, int> _sourceCounts = {};
  Set<String> _sourceFailed = {};
  Set<String> _disabledSources = {};

  bool _loading = true;
  String? _error;
  List<IptvChannel> _channels = [];

  /// Display map: 最近看过 / 我的收藏 on top, then real categories (channels
  /// without signal are hidden).
  Map<String, List<IptvChannel>> _byGroup = {};

  /// Selected category in the browser (page + fullscreen share).
  String? _cascadeGroup;

  // Personal lists.
  List<String> _favoriteIds = [];
  List<String> _recentIds = [];

  /// Recents as displayed; frozen while the user is looking at the list so
  /// the row they just tapped does not jump to the top.
  List<String> _recentShown = [];

  // Search.
  bool _searching = false;
  String _query = '';
  final _searchCtl = TextEditingController();
  final _searchCache = <String, _SearchKey>{};

  IptvChannel? _current;
  int _sourceIndex = 0;

  Player? _player;
  VideoController? _video;
  bool _playing = false;
  bool _buffering = false;
  bool _slowBuffer = false;
  int _bufferSecs = 0;
  String? _playError;
  int _attachGen = 0;
  double _videoAspect = 16 / 9;
  final List<StreamSubscription<dynamic>> _subs = [];

  LiveAspectMode _aspect = LiveAspectMode.contain;

  final _toast = ValueNotifier<String?>(null);
  final _banner = ValueNotifier<IptvChannel?>(null);
  Timer? _toastTimer;
  Timer? _bannerTimer;
  Timer? _bufferTicker;

  bool _fullscreen = false;
  bool _fsCascadeOpen = false;
  Timer? _failoverTimer;
  Timer? _bufferWatch;

  /// When true, playback errors / buffer timeout auto-advance to the next line.
  bool _autoFailover = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _health.revision.addListener(_onHealthChanged);
    _health.busy.addListener(_onProbeBusyChanged);
    _bufferTicker = Timer.periodic(const Duration(seconds: 1), (_) => _tickBuffer());
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _health.revision.removeListener(_onHealthChanged);
    _health.busy.removeListener(_onProbeBusyChanged);
    _healthThrottle?.cancel();
    _health.stop();
    unawaited(_health.save());
    unawaited(_catalogSub?.cancel());
    _failoverTimer?.cancel();
    _bufferWatch?.cancel();
    _toastTimer?.cancel();
    _bannerTimer?.cancel();
    _bufferTicker?.cancel();
    _toast.dispose();
    _banner.dispose();
    _searchCtl.dispose();
    _levels.release();
    _levels.dispose();
    if (_fullscreen) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
      unawaited(SystemChrome.setPreferredOrientations(DeviceOrientation.values));
    }
    unawaited(_tearDownPlayer());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _levels.suspendBrightness();
      case AppLifecycleState.resumed:
        _levels.resumeBrightness();
        unawaited(_levels.sync());
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  // ── Small helpers ────────────────────────────────────────────────────────

  void _showToast(String text, {int ms = 2200}) {
    _toast.value = text;
    _toastTimer?.cancel();
    _toastTimer = Timer(Duration(milliseconds: ms), () => _toast.value = null);
  }

  void _showBanner(IptvChannel c) {
    _banner.value = c;
    _bannerTimer?.cancel();
    _bannerTimer = Timer(const Duration(milliseconds: 3000), () {
      _banner.value = null;
    });
  }

  /// Counts how long we have been buffering to show “加载较慢…”.
  void _tickBuffer() {
    if (!mounted) return;
    if (_buffering && _playError == null) {
      _bufferSecs++;
    } else {
      _bufferSecs = 0;
    }
    final slow = _bufferSecs >= _slowBufferAfter;
    if (slow != _slowBuffer) setState(() => _slowBuffer = slow);
  }

  bool _isDead(IptvChannel c) => _health.statusOf(c) == IptvChannelStatus.dead;

  /// The real (non-virtual) category [c] is listed under. Small categories
  /// are folded into “其他”, so this may differ from `c.group`.
  String? _realGroupOf(IptvChannel c) {
    for (final e in _byGroup.entries) {
      if (isVirtualLiveGroup(e.key)) continue;
      if (e.value.any((x) => x.id == c.id)) return e.key;
    }
    return null;
  }

  // ── Catalog ──────────────────────────────────────────────────────────────

  Future<void> _loadPrefs() async {
    if (_prefsLoaded) return;
    _prefsLoaded = true;
    _favoriteIds = [...await _repo.loadFavoriteIds()];
    _recentIds = [...await _repo.loadRecentIds()];
    _recentShown = [..._recentIds];
    final a = LiveAspectModeX.parse(await _repo.loadAspectMode());
    if (a != null) _aspect = a;
    unawaited(_levels.sync());
  }

  /// Start (or restart) the merged-catalog load from every enabled source.
  ///
  /// Channels show up as soon as the first source (or the local cache)
  /// answers; later sources merge more channels / lines in without
  /// interrupting playback.
  Future<void> _bootstrap({bool refresh = false, bool useCache = true}) async {
    await _health.load();
    await _loadPrefs();
    _disabledSources = await _repo.loadDisabledSourceIds();
    if (!mounted) return;
    setState(() {
      if (_channels.isEmpty) {
        _loading = true;
        _error = null;
      }
      _syncing = true;
    });
    await _catalogSub?.cancel();
    _catalogSub = _repo
        .watchCatalog(useCache: useCache, forceRefreshMeta: refresh)
        .listen(
      _onCatalog,
      onError: (Object e) {
        if (!mounted) return;
        setState(() {
          _syncing = false;
          _loading = false;
          if (_channels.isEmpty) _error = '$e';
        });
        if (_channels.isNotEmpty) _showToast('刷新失败，已保留现有频道');
      },
      onDone: () {
        if (mounted) setState(() => _syncing = false);
      },
    );
  }

  void _onCatalog(IptvCatalogEvent e) {
    if (!mounted) return;
    setState(() {
      _channels = e.playlist.channels;
      if (!(e.fromCache && e.perSource.isEmpty)) {
        _sourceCounts = e.perSource;
      }
      _sourceFailed = e.failedIds;
      _syncing = !e.done;
      _loading = false;
      _error = null;
      _rebuildGroups();
    });
    if (!_started && _channels.isNotEmpty) {
      _started = true;
      unawaited(_startInitialChannel());
    }
    _scheduleProbe();
  }

  Future<void> _startInitialChannel() async {
    final lastId = await _repo.loadLastChannelId();
    if (!mounted) return;
    final initial = _resolveInitial(_channels, lastId);
    if (initial == null) return;
    await _playChannel(initial, record: false, announce: false);
  }

  /// Health-aware display grouping. Never changes [_channels].
  void _rebuildGroups() {
    // Keep the recents order stable while the user is looking at it: newly
    // watched channels are added in front, everything else stays in place.
    if (_cascadeGroup != kLiveRecentGroup) {
      _recentShown = [..._recentIds];
    } else {
      final fresh = _recentIds.where((id) => !_recentShown.contains(id));
      _recentShown = [
        ...fresh,
        ..._recentShown.where(_recentIds.contains),
      ];
    }

    final base = IptvPlaylist(channels: _channels).channelsByGroup;
    final currentId = _current?.id;
    Map<String, List<IptvChannel>> build({required bool hideDead}) {
      final out = <String, List<IptvChannel>>{};
      for (final entry in base.entries) {
        // The channel being watched stays listed even if it just failed, so
        // it does not vanish under the user's finger.
        final list = hideDead
            ? entry.value
                .where((c) => !_isDead(c) || c.id == currentId)
                .toList()
            : entry.value;
        if (list.isNotEmpty) out[entry.key] = list;
      }
      return out;
    }

    var real = build(hideDead: true);
    // Offline / everything failed: better to show something than nothing.
    if (real.isEmpty) real = build(hideDead: false);


    final byId = {for (final c in _channels) c.id: c};
    final recents = <IptvChannel>[];
    for (final id in _recentShown) {
      final c = byId[id];
      if (c != null && !_isDead(c)) recents.add(c);
      if (recents.length >= _maxRecents) break;
    }
    final favorites = [
      for (final id in _favoriteIds)
        if (byId[id] != null) byId[id]!,
    ];

    final out = <String, List<IptvChannel>>{};
    if (recents.isNotEmpty) out[kLiveRecentGroup] = recents;
    if (favorites.isNotEmpty) out[kLiveFavoriteGroup] = favorites;
    out.addAll(real);

    _byGroup = out;
    if (_cascadeGroup == null || !out.containsKey(_cascadeGroup)) {
      _cascadeGroup = out.isEmpty ? null : out.keys.first;
    }
  }

  /// Probe results arrive in bursts; repaint at most every 1.5 s.
  void _onHealthChanged() {
    if (_healthThrottle?.isActive ?? false) return;
    _healthThrottle = Timer(const Duration(milliseconds: 1500), () {
      if (!mounted) return;
      setState(_rebuildGroups);
    });
  }

  /// Ask the shared probe queue to verify what the user is looking at.
  ///
  /// Cheap to call any time (catalog update, category switch): nothing is
  /// cancelled or restarted; known / queued channels are skipped.
  /// * The category being browsed is queued in full, at the front.
  /// * Other categories only get a small background trickle per visit, so
  ///   opening the page no longer probes thousands of channels.
  void _scheduleProbe() {
    if (_channels.isEmpty) return;
    final current = _cascadeGroup;
    if (current != null) {
      _health.enqueue(_byGroup[current] ?? const <IptvChannel>[], front: true);
    }
    if (_bgProbeBudget <= 0) return;
    for (final e in _byGroup.entries) {
      if (e.key == current || isVirtualLiveGroup(e.key)) continue;
      _bgProbeBudget -= _health.enqueue(e.value, limit: _bgProbeBudget);
      if (_bgProbeBudget <= 0) break;
    }
  }

  /// Queue drained: refresh once so “检测中” settles into real states.
  void _onProbeBusyChanged() {
    if (!mounted || _health.busy.value) return;
    setState(_rebuildGroups);
  }

  IptvChannel? _resolveInitial(List<IptvChannel> channels, String? lastId) {
    if (channels.isEmpty) return null;
    if (lastId != null && lastId.isNotEmpty) {
      for (final c in channels) {
        if (c.id == lastId) return c;
      }
      final byName = normalizeChannelNameKey(lastId);
      for (final c in channels) {
        if (c.id == byName) return c;
      }
    }
    // Prefer a channel already verified playable; else the first one.
    for (final c in channels) {
      if (_health.statusOf(c) == IptvChannelStatus.ok) return c;
    }
    return channels.first;
  }

  // ── Favourites / recents ─────────────────────────────────────────────────

  void _touchRecent(IptvChannel c) {
    _recentIds
      ..remove(c.id)
      ..insert(0, c.id);
    if (_recentIds.length > _maxRecents) {
      _recentIds = _recentIds.sublist(0, _maxRecents);
    }
    unawaited(_repo.saveRecentIds(_recentIds));
  }

  void _toggleFavorite(IptvChannel c) {
    final add = !_favoriteIds.contains(c.id);
    setState(() {
      if (add) {
        _favoriteIds.add(c.id);
      } else {
        _favoriteIds.remove(c.id);
      }
      _rebuildGroups();
    });
    unawaited(_repo.saveFavoriteIds(_favoriteIds));
    _showToast(add ? '已收藏「${c.name}」' : '已取消收藏');
  }

  // ── Search ───────────────────────────────────────────────────────────────

  String _norm(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[\s\-_·.()（）\[\]【】]'), '');

  _SearchKey _keyOf(IptvChannel c) => _searchCache.putIfAbsent(c.id, () {
        return _SearchKey(
          _norm(c.name),
          _norm(PinyinHelper.getPinyinE(c.name, separator: '', defPinyin: '')),
          _norm(PinyinHelper.getShortPinyin(c.name)),
        );
      });

  List<IptvChannel> _searchResults(String raw) {
    final q = _norm(raw);
    if (q.isEmpty) return const [];
    final scored = <(int, IptvChannel)>[];
    for (final c in _channels) {
      if (_isDead(c)) continue;
      final k = _keyOf(c);
      int? score;
      if (k.name.startsWith(q)) {
        score = 0;
      } else if (k.name.contains(q)) {
        score = 1;
      } else if (k.initials.startsWith(q)) {
        score = 2;
      } else if (k.initials.contains(q)) {
        score = 3;
      } else if (k.pinyin.contains(q)) {
        score = 4;
      }
      if (score != null) scored.add((score, c));
    }
    scored.sort((a, b) {
      final s = a.$1.compareTo(b.$1);
      return s != 0 ? s : a.$2.name.compareTo(b.$2.name);
    });
    return [for (final e in scored.take(100)) e.$2];
  }

  void _toggleSearch() {
    if (_searching) {
      _closeSearch();
    } else {
      setState(() => _searching = true);
    }
  }

  void _closeSearch() {
    _searchCtl.clear();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _searching = false;
      _query = '';
    });
  }

  // ── Playback ─────────────────────────────────────────────────────────────

  Future<void> _tearDownPlayer() async {
    _failoverTimer?.cancel();
    _bufferWatch?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    final p = _player;
    _player = null;
    _video = null;
    _levels.attach(null);
    await p?.dispose();
  }

  void _armBufferWatch({required int gen, required int failedIndex}) {
    _bufferWatch?.cancel();
    if (!_autoFailover) return;
    _bufferWatch = Timer(_bufferFailTimeout, () {
      if (!mounted || gen != _attachGen) return;
      if (_playing && !_buffering && _playError == null) return;
      _onPlayFailed(
        '缓冲超时，尝试下一条线路',
        gen: gen,
        failedIndex: failedIndex,
      );
    });
  }

  void _clearBufferWatchIfHealthy() {
    if (_playing && !_buffering && _playError == null) {
      _bufferWatch?.cancel();
      // Real playback is the best health signal: remember it.
      final c = _current;
      if (c != null && _sourceIndex < c.lines.length) {
        final url = c.lines[_sourceIndex].url;
        if (_health.lineOk(url) != true) _health.markOk(url);
      }
    }
  }

  void _onPlayFailed(String reason, {required int gen, required int failedIndex}) {
    if (!mounted || gen != _attachGen) return;
    final c = _current;
    if (c != null && failedIndex < c.lines.length) {
      _health.markDead(c.lines[failedIndex].url);
    }
    if (_autoFailover && c != null && failedIndex + 1 < c.urls.length) {
      _failoverTimer?.cancel();
      _bufferWatch?.cancel();
      setState(() {
        _playError = null;
        _buffering = true;
      });
      _showToast('正在为你找更流畅的画面…', ms: 3000);
      _failoverTimer = Timer(const Duration(milliseconds: 400), () {
        if (!mounted) return;
        final ch = _current;
        if (ch == null) return;
        if (_sourceIndex != failedIndex) return;
        final next = failedIndex + 1;
        if (next >= ch.urls.length) {
          setState(() {
            _playError = reason;
            _buffering = false;
          });
          return;
        }
        unawaited(
          _playChannel(
            ch,
            sourceIndex: next,
            autoFailover: true,
            reorder: false,
          ),
        );
      });
      return;
    }
    _bufferWatch?.cancel();
    setState(() {
      _playError = reason;
      _buffering = false;
      _rebuildGroups(); // all lines failed: drop it from the lists
    });
  }

  /// Keep the browser on the channel's category unless the channel is already
  /// visible in the selected one (e.g. while browsing “最近看过”).
  void _syncCascade(IptvChannel c) {
    final list = _cascadeGroup == null ? null : _byGroup[_cascadeGroup];
    if (list != null && list.any((x) => x.id == c.id)) return;
    final g = _realGroupOf(c);
    if (g != null) {
      _cascadeGroup = g;
      _scheduleProbe(); // the list now shows this category
    }
  }

  /// Play [channel].
  ///
  /// [reorder] true (user picked the channel): verify its lines first (short
  /// probe if nothing is known yet) and start from the best one. false
  /// (failover / manual line switch): [channel] already carries the ordered
  /// lines and [sourceIndex] indexes into them.
  Future<void> _playChannel(
    IptvChannel channel, {
    int sourceIndex = 0,
    bool autoFailover = true,
    bool reorder = true,
    bool record = true,
    bool announce = true,
  }) async {
    final gen = ++_attachGen;
    _failoverTimer?.cancel();
    _bufferWatch?.cancel();

    var ch = channel;
    var idx = sourceIndex;
    var failover = autoFailover;
    if (reorder) {
      if (record) _touchRecent(channel);
      if (announce) _showBanner(channel);
      // Stop the old stream right away, then find a working line.
      setState(() {
        _current = channel;
        _playError = null;
        _buffering = true;
        _playing = false;
        _rebuildGroups(); // “最近看过” count / list updates immediately
        _syncCascade(channel);
      });
      await _tearDownPlayer();
      if (!mounted || gen != _attachGen) return;
      setState(() {
        _video = null;
        _player = null;
      });
      if (_health.statusOf(channel) != IptvChannelStatus.ok) {
        await _health.probeChannel(
          channel,
          parallel: 4,
          budget: const Duration(seconds: 8),
        );
        if (!mounted || gen != _attachGen) return;
      }
      ch = channel.copyWith(lines: _health.orderLines(channel));
      idx = 0;
      // Every line already failed a probe: try once, don't spin for minutes.
      if (_health.statusOf(channel) == IptvChannelStatus.dead) {
        failover = false;
      }
    }
    _autoFailover = failover;
    idx = idx.clamp(0, ch.lines.length - 1);
    final line = ch.lines[idx];

    setState(() {
      _current = ch;
      _sourceIndex = idx;
      _playError = null;
      _buffering = true;
      _playing = false;
      _syncCascade(ch);
    });
    unawaited(_repo.saveLastChannel(ch.id));

    await _tearDownPlayer();
    if (!mounted || gen != _attachGen) return;
    setState(() {
      _video = null;
      _player = null;
      _buffering = true;
      _playing = false;
    });

    final settings = context.read<PlayerSettingsStore>();
    var hwdec = settings.effectiveHwdec;
    var vo = defaultTargetPlatform == TargetPlatform.android
        ? settings.effectiveAndroidVo
        : null;
    final hw = settings.hardwareAcceleration;
    if (defaultTargetPlatform == TargetPlatform.android &&
        vo == 'mediacodec_embed') {
      if (!hw || hwdec == 'no') {
        vo = null;
      } else {
        hwdec = 'mediacodec';
      }
    }

    final player = Player(
      configuration: PlayerConfiguration(
        bufferSize: settings.bufferSize,
        osc: false,
      ),
    );
    final controller = VideoController(
      player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: hw && hwdec != 'no',
        hwdec: hwdec,
        vo: vo,
      ),
    );

    void updateAspect() {
      if (!mounted || gen != _attachGen) return;
      final w = player.state.width;
      final h = player.state.height;
      if (w == null || h == null || w <= 0 || h <= 0) return;
      final a = w / h;
      if ((a - _videoAspect).abs() > 0.01) setState(() => _videoAspect = a);
    }

    _subs.add(player.stream.playing.listen((v) {
      if (!mounted || gen != _attachGen) return;
      setState(() => _playing = v);
      _clearBufferWatchIfHealthy();
    }));
    _subs.add(player.stream.buffering.listen((v) {
      if (!mounted || gen != _attachGen) return;
      setState(() => _buffering = v);
      _clearBufferWatchIfHealthy();
    }));
    _subs.add(player.stream.width.listen((_) => updateAspect()));
    _subs.add(player.stream.height.listen((_) => updateAspect()));
    _subs.add(player.stream.error.listen((e) {
      if (!mounted || gen != _attachGen) return;
      if (e.trim().isEmpty) return;
      _onPlayFailed(e, gen: gen, failedIndex: idx);
    }));

    if (!mounted || gen != _attachGen) {
      await player.dispose();
      return;
    }
    _levels.attach(player);
    setState(() {
      _player = player;
      _video = controller;
      _playError = null;
      _buffering = true;
    });
    _armBufferWatch(gen: gen, failedIndex: idx);

    try {
      await player.open(
        Media(line.url, httpHeaders: line.headers),
        play: true,
      );
    } catch (e) {
      if (!mounted || gen != _attachGen) return;
      _onPlayFailed('$e', gen: gen, failedIndex: idx);
    }
  }

  /// Quietly try the next line of the current channel.
  Future<void> _swapLine() async {
    final c = _current;
    if (c == null || c.urls.length <= 1) return;
    final next = (_sourceIndex + 1) % c.urls.length;
    _showToast('已换一路画面');
    await _playChannel(c, sourceIndex: next, reorder: false);
  }

  Future<void> _retry() async {
    final c = _current;
    if (c == null) return;
    if (_sourceIndex + 1 < c.urls.length) {
      await _playChannel(
        c,
        sourceIndex: _sourceIndex + 1,
        autoFailover: true,
        reorder: false,
      );
      return;
    }
    await _playChannel(
      c,
      sourceIndex: _sourceIndex,
      autoFailover: false,
      reorder: false,
    );
  }

  /// Channel flip. Inside “最近看过” / “我的收藏” it stays in that list;
  /// otherwise it wraps within the category and then crosses categories.
  Future<void> _moveChannel(int delta) async {
    final current = _current;

    final cg = _cascadeGroup;
    if (cg != null && isVirtualLiveGroup(cg) && current != null) {
      final list = _byGroup[cg] ?? const <IptvChannel>[];
      final idx = list.indexWhere((c) => c.id == current.id);
      if (idx >= 0 && list.length > 1) {
        for (var step = 1; step < list.length; step++) {
          final c = list[((idx + delta * step) % list.length + list.length) % list.length];
          if (!_isDead(c)) {
            await _playChannel(c);
            return;
          }
        }
        return;
      }
    }

    final groups = [
      for (final k in _byGroup.keys)
        if (!isVirtualLiveGroup(k)) k,
    ];
    if (groups.isEmpty) return;
    var groupName =
        (current == null ? null : _realGroupOf(current)) ?? groups.first;
    if (!groups.contains(groupName)) groupName = groups.first;
    final list = _byGroup[groupName] ?? const <IptvChannel>[];
    if (list.isEmpty) return;

    var idx = current == null ? -1 : list.indexWhere((c) => c.id == current.id);
    if (idx < 0) idx = 0;

    // Flip past channels already known to have no signal.
    var nextIdx = idx + delta;
    while (nextIdx >= 0 && nextIdx < list.length && _isDead(list[nextIdx])) {
      nextIdx += delta;
    }
    if (nextIdx >= 0 && nextIdx < list.length) {
      await _playChannel(list[nextIdx]);
      return;
    }

    final gIdx = groups.indexOf(groupName);
    if (gIdx < 0 || groups.length <= 1) {
      final wrap = ((idx + delta) % list.length + list.length) % list.length;
      await _playChannel(list[wrap]);
      return;
    }

    var gi = gIdx;
    for (var hop = 0; hop < groups.length; hop++) {
      gi = (gi + delta + groups.length) % groups.length;
      final nextList = _byGroup[groups[gi]] ?? const <IptvChannel>[];
      if (nextList.isEmpty) continue;
      final alive = nextList.where((c) => !_isDead(c)).toList();
      if (alive.isEmpty) continue;
      final pick = delta > 0 ? alive.first : alive.last;
      await _playChannel(pick);
      return;
    }
  }

  Future<void> _prevChannel() => _moveChannel(-1);
  Future<void> _nextChannel() => _moveChannel(1);

  Future<void> _togglePlay() async {
    final p = _player;
    if (p == null) return;
    if (_playing) {
      await p.pause();
    } else {
      await p.play();
    }
  }

  void _onAspectChanged(LiveAspectMode m) {
    setState(() => _aspect = m);
    unawaited(_repo.saveAspectMode(m.name));
    _showToast('画面：${m.label}');
  }

  // ── Fullscreen ───────────────────────────────────────────────────────────

  Future<void> _enterFullscreen() async {
    if (_fullscreen) return;
    setState(() {
      _fullscreen = true;
      _fsCascadeOpen = false;
    });
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    await SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }

  Future<void> _exitFullscreen() async {
    if (!_fullscreen) return;
    setState(() {
      _fullscreen = false;
      _fsCascadeOpen = false;
    });
    await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  void _openFsCascade() {
    setState(() {
      _fsCascadeOpen = true;
      final c = _current;
      if (c != null) _syncCascade(c);
    });
  }

  void _closeFsCascade() {
    if (_searching) _closeSearch();
    setState(() => _fsCascadeOpen = false);
  }

  void _handleFsPop() {
    if (_fsCascadeOpen) {
      _closeFsCascade();
      return;
    }
    unawaited(_exitFullscreen());
  }

  // ── Browser ──────────────────────────────────────────────────────────────

  void _onPick(IptvChannel c) {
    if (_searching) {
      final fromSearch = _query.trim().isNotEmpty;
      _closeSearch();
      final g = fromSearch ? _realGroupOf(c) : null;
      if (g != null) setState(() => _cascadeGroup = g);
    }
    unawaited(_playChannel(c));
    if (_fullscreen && _fsCascadeOpen) {
      setState(() => _fsCascadeOpen = false);
    }
  }

  Widget _buildBrowser({
    required bool dark,
    required bool compact,
    bool topTabs = false,
  }) {
    final favSet = _favoriteIds.toSet();
    final Widget content;
    if (_searching && _query.trim().isNotEmpty) {
      content = LiveSearchResults(
        query: _query.trim(),
        results: _searchResults(_query),
        currentId: _current?.id,
        favoriteIds: favSet,
        statusOf: _health.statusOf,
        dark: dark,
        compact: compact,
        onSelect: _onPick,
        onToggleFavorite: _toggleFavorite,
      );
    } else {
      content = LiveChannelBrowser(
        byGroup: _byGroup,
        selectedGroup: _cascadeGroup,
        currentId: _current?.id,
        favoriteIds: favSet,
        statusOf: _health.statusOf,
        dark: dark,
        compact: compact,
        topTabs: topTabs,
        onGroupChanged: (g) {
          setState(() {
            _cascadeGroup = g;
            _rebuildGroups();
          });
          // Verify the category the user is looking at first (no restart).
          _scheduleProbe();
        },
        onSelect: _onPick,
        onToggleFavorite: _toggleFavorite,
      );
    }
    if (!_searching) return content;
    final bar = LiveSearchBar(
      controller: _searchCtl,
      dark: dark,
      onChanged: (v) => setState(() => _query = v),
      onClose: _closeSearch,
    );
    // Landscape + keyboard can leave less height than the bar needs; fall
    // back to a clipped bar instead of an overflow error.
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxHeight < LiveSearchBar.height + 40) {
          return SingleChildScrollView(
            physics: const NeverScrollableScrollPhysics(),
            child: bar,
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [bar, Expanded(child: content)],
        );
      },
    );
  }

  /// “128 个可看 · 45 个检测中”: only verified channels count as playable.
  Widget _statusText() {
    var ok = 0;
    var unknown = 0;
    for (final c in _channels) {
      switch (_health.statusOf(c)) {
        case IptvChannelStatus.ok:
          ok++;
        case IptvChannelStatus.unknown:
          unknown++;
        case IptvChannelStatus.dead:
          break;
      }
    }
    final colors = LiveColors.of(context, dark: false);
    final tail = StringBuffer();
    if (unknown > 0) tail.write(' · $unknown 个检测中');
    if (_syncing) tail.write(' · 正在更新…');
    return Text.rich(
      TextSpan(
        style: TextStyle(color: colors.sub, fontSize: 12),
        children: [
          TextSpan(text: '$ok 个可看'),
          if (tail.isNotEmpty)
            TextSpan(
              text: tail.toString(),
              style: TextStyle(color: colors.markerText),
            ),
        ],
      ),
    );
  }

  bool _useWideLayout(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return size.width >= 720 || size.width > size.height;
  }

  Widget _playerView({
    required bool fullscreen,
    required bool fill,
    bool suspendControls = false,
  }) {
    final c = _current;
    return LivePlayerView(
      video: _video,
      channel: c,
      playing: _playing,
      buffering: _buffering,
      slowBuffering: _slowBuffer,
      playError: _playError,
      retryLabel:
          c != null && _sourceIndex + 1 < c.urls.length ? '换一路试试' : '重试',
      favorite: c != null && _favoriteIds.contains(c.id),
      hasAltLines: c != null && c.urls.length > 1,
      fullscreen: fullscreen,
      fill: fill,
      aspect: _aspect,
      videoAspect: _videoAspect,
      levels: _levels,
      toast: _toast,
      banner: _banner,
      suspendControls: suspendControls,
      onTogglePlay: () => unawaited(_togglePlay()),
      onRetry: () => unawaited(_retry()),
      onPrevChannel: () => unawaited(_prevChannel()),
      onNextChannel: () => unawaited(_nextChannel()),
      onToggleFavorite: () {
        if (c != null) _toggleFavorite(c);
      },
      onSwapLine: () => unawaited(_swapLine()),
      onAspectChanged: _onAspectChanged,
      onEnterFullscreen: () => unawaited(_enterFullscreen()),
      onExitFullscreen: () => unawaited(_exitFullscreen()),
      onOpenChannels: fullscreen ? _openFsCascade : null,
    );
  }

  // ── Build ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final colors = MeimeiPalette.of(context);

    if (_fullscreen && !_loading && _error == null) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          _handleFsPop();
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          body: _buildFullscreenBody(),
        ),
      );
    }

    return PopScope(
      canPop: !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _searching) _closeSearch();
      },
      child: Scaffold(
        backgroundColor: colors.bgPrimary,
        appBar: AppBar(
          // Landscape phones are short: give the lists the height back.
          toolbarHeight: MediaQuery.sizeOf(context).height < 500 ? 44 : null,
          title: const Text('看电视'),
          actions: [
            IconButton(
              tooltip: _searching ? '关闭搜索' : '搜索频道',
              onPressed: _channels.isEmpty ? null : _toggleSearch,
              icon: Icon(_searching ? Icons.search_off : Icons.search),
            ),
            IconButton(
              tooltip: '刷新列表',
              onPressed: _loading || _syncing
                  ? null
                  : () => _bootstrap(refresh: true, useCache: false),
              icon: const Icon(Icons.refresh),
            ),
            PopupMenuButton<String>(
              tooltip: '更多',
              onSelected: (v) {
                if (v == 'sources') _showDataSources();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'sources', child: Text('数据来源')),
              ],
            ),
          ],
          bottom: _syncing && !_loading
              ? const PreferredSize(
                  preferredSize: Size.fromHeight(2),
                  child: LinearProgressIndicator(minHeight: 2),
                )
              : null,
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? LiveErrorPane(
                    message: _error!,
                    onRetry: () => _bootstrap(refresh: true, useCache: false),
                    onPickSource: _showDataSources,
                  )
                : _useWideLayout(context)
                    ? _buildWideBody(colors)
                    : _buildPortraitBody(colors),
      ),
    );
  }

  Widget _buildPortraitBody(MeimeiPalette colors) {
    final width = MediaQuery.sizeOf(context).width;
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          height: width * 9 / 16,
          child: _playerView(fullscreen: false, fill: false),
        ),
        if (!_searching)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: _statusText(),
            ),
          ),
        // Portrait: categories become a strip of chips on top, so the channel
        // list gets the full width (no side column / scrollbar to collide).
        Expanded(
          child: _buildBrowser(dark: false, compact: false, topTabs: true),
        ),
      ],
    );
  }

  Widget _buildWideBody(MeimeiPalette colors) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 300,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!_searching)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                  child: _statusText(),
                ),
              Expanded(child: _buildBrowser(dark: false, compact: true)),
            ],
          ),
        ),
        VerticalDivider(
          width: 1,
          thickness: 1,
          color: colors.border.withValues(alpha: 0.5),
        ),
        Expanded(child: _playerView(fullscreen: false, fill: true)),
      ],
    );
  }

  Widget _buildFullscreenBody() {
    final size = MediaQuery.sizeOf(context);
    final panelW = (size.width * 0.55).clamp(300.0, 460.0);

    return Stack(
      fit: StackFit.expand,
      children: [
        _playerView(
          fullscreen: true,
          fill: true,
          suspendControls: _fsCascadeOpen,
        ),
        if (_fsCascadeOpen) ...[
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _closeFsCascade,
              child: const ColoredBox(color: Color(0x66000000)),
            ),
          ),
          Positioned(
            top: 0,
            right: 0,
            bottom: 0,
            width: panelW,
            child: Material(
              color: const Color(0xF2141414),
              elevation: 8,
              child: SafeArea(
                left: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // While searching, the search bar replaces the header
                    // (landscape + keyboard leaves very little height).
                    if (!_searching)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 4, 4, 0),
                        child: Row(
                          children: [
                            const Expanded(
                              child: Text(
                                '选择频道',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: '搜索',
                              visualDensity: VisualDensity.compact,
                              onPressed: _toggleSearch,
                              icon: const Icon(
                                Icons.search,
                                color: Colors.white70,
                              ),
                            ),
                            IconButton(
                              tooltip: '关闭',
                              visualDensity: VisualDensity.compact,
                              onPressed: _closeFsCascade,
                              icon: const Icon(
                                Icons.close,
                                color: Colors.white70,
                              ),
                            ),
                          ],
                        ),
                      ),
                    Expanded(child: _buildBrowser(dark: true, compact: true)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  // ── Data sources (advanced) ──────────────────────────────────────────────

  /// “数据来源”: every enabled source is merged into the catalog; this panel
  /// only shows their status and lets advanced users switch some off.
  void _showDataSources() {
    var changed = false;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheet) {
            final enabledCount =
                kIptvSources.where((s) => !_disabledSources.contains(s.id)).length;
            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(ctx).height * 0.8,
                ),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    const ListTile(
                      title: Text('数据来源'),
                      subtitle: Text('所有开启的来源会自动合并，频道线路更多、更稳。一般无需改动。'),
                    ),
                    for (final s in kIptvSources)
                      SwitchListTile(
                        value: !_disabledSources.contains(s.id),
                        title: Text(s.name),
                        subtitle: Text('${s.description}\n${_sourceStatus(s)}'),
                        isThreeLine: true,
                        onChanged: (on) {
                          if (!on && enabledCount <= 1) return; // keep one
                          setSheet(() {
                            if (on) {
                              _disabledSources.remove(s.id);
                            } else {
                              _disabledSources.add(s.id);
                            }
                          });
                          changed = true;
                          unawaited(_repo.saveDisabledSourceIds(_disabledSources));
                        },
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ).whenComplete(() {
      if (changed && mounted) _bootstrap(useCache: false);
    });
  }

  String _sourceStatus(IptvSource s) {
    if (_disabledSources.contains(s.id)) return '已关闭';
    if (_sourceFailed.contains(s.id)) return '本次加载失败';
    final n = _sourceCounts[s.id];
    if (n != null) return '已加载 $n 个频道';
    return _syncing ? '加载中…' : '—';
  }
}