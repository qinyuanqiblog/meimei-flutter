import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/device/device_control.dart';
import '../../data/iptv/iptv_models.dart';
import 'live_widgets.dart';

const _pink = Color(0xFFFB7299);

/// Picture fit, same four choices as the on-demand player.
enum LiveAspectMode { contain, ratio16_9, ratio4_3, cover }

extension LiveAspectModeX on LiveAspectMode {
  String get label => switch (this) {
        LiveAspectMode.contain => '默认',
        LiveAspectMode.ratio16_9 => '16:9',
        LiveAspectMode.ratio4_3 => '4:3',
        LiveAspectMode.cover => '满屏',
      };

  static LiveAspectMode? parse(String? name) {
    for (final m in LiveAspectMode.values) {
      if (m.name == name) return m;
    }
    return null;
  }
}

/// System volume / brightness shared by the inline and fullscreen view.
///
/// Mobile: native media volume + window brightness through [DeviceControl].
/// Elsewhere: player volume and a dimming overlay.
class LiveDeviceLevels extends ChangeNotifier {
  double volume = 1;
  double brightness = 1;
  bool _brightnessModified = false;
  Player? _player;

  static const _fallbackMinBrightness = 0.2;

  void attach(Player? player) {
    _player = player;
    if (player != null && !DeviceControl.isSupported) {
      unawaited(player.setVolume(volume * 100));
    }
  }

  /// Brightness in `[0, 1]` for the HUD.
  double get brightnessNorm => DeviceControl.isSupported
      ? brightness
      : ((brightness - _fallbackMinBrightness) / (1 - _fallbackMinBrightness));

  Future<void> sync() async {
    if (!DeviceControl.isSupported) return;
    final v = await DeviceControl.getVolume();
    final b = await DeviceControl.getBrightness();
    if (v != null) volume = v;
    if (b != null) brightness = b;
    notifyListeners();
  }

  void setVolume(double value) {
    volume = value.clamp(0.0, 1.0);
    if (DeviceControl.isSupported) {
      unawaited(DeviceControl.setVolume(volume));
    } else {
      unawaited(_player?.setVolume(volume * 100));
    }
    notifyListeners();
  }

  void setBrightness(double value) {
    final min = DeviceControl.isSupported ? 0.0 : _fallbackMinBrightness;
    brightness = value.clamp(min, 1.0);
    if (DeviceControl.isSupported) {
      _brightnessModified = true;
      unawaited(DeviceControl.setBrightness(brightness));
    }
    notifyListeners();
  }

  /// App going to background / page hidden: hand brightness back to the OS.
  void suspendBrightness() {
    if (_brightnessModified) unawaited(DeviceControl.resetBrightness());
  }

  void resumeBrightness() {
    if (_brightnessModified) {
      unawaited(DeviceControl.setBrightness(brightness));
    }
  }

  void release() {
    if (_brightnessModified) {
      unawaited(DeviceControl.resetBrightness());
      _brightnessModified = false;
    }
  }
}

enum _Drag { none, volume, brightness, channel }

/// The live picture plus its gestures and controls.
///
/// Gestures (same as the on-demand player): drag up/down on the left half =
/// brightness, right half = volume, double tap = pause, tap = show/hide
/// controls. Extra for live: swipe left/right = next/previous channel.
class LivePlayerView extends StatefulWidget {
  const LivePlayerView({
    super.key,
    required this.video,
    required this.channel,
    required this.playing,
    required this.buffering,
    required this.slowBuffering,
    required this.playError,
    required this.retryLabel,
    required this.favorite,
    required this.hasAltLines,
    required this.fullscreen,
    required this.fill,
    required this.aspect,
    required this.videoAspect,
    required this.levels,
    required this.toast,
    required this.banner,
    required this.onTogglePlay,
    required this.onRetry,
    required this.onPrevChannel,
    required this.onNextChannel,
    required this.onToggleFavorite,
    required this.onSwapLine,
    required this.onAspectChanged,
    required this.onEnterFullscreen,
    required this.onExitFullscreen,
    this.onOpenChannels,
    this.suspendControls = false,
  });

  final VideoController? video;
  final IptvChannel? channel;
  final bool playing;
  final bool buffering;
  final bool slowBuffering;
  final String? playError;
  final String retryLabel;
  final bool favorite;
  final bool hasAltLines;
  final bool fullscreen;
  final bool fill;
  final LiveAspectMode aspect;
  final double videoAspect;
  final LiveDeviceLevels levels;
  final ValueListenable<String?> toast;
  final ValueListenable<IptvChannel?> banner;
  final VoidCallback onTogglePlay;
  final VoidCallback onRetry;
  final VoidCallback onPrevChannel;
  final VoidCallback onNextChannel;
  final VoidCallback onToggleFavorite;
  final VoidCallback onSwapLine;
  final ValueChanged<LiveAspectMode> onAspectChanged;
  final VoidCallback onEnterFullscreen;
  final VoidCallback onExitFullscreen;
  final VoidCallback? onOpenChannels;

  /// Hide the control bar (a panel is open on top of the picture).
  final bool suspendControls;

  @override
  State<LivePlayerView> createState() => _LivePlayerViewState();
}

class _LivePlayerViewState extends State<LivePlayerView> {
  static const _hideAfter = Duration(seconds: 4);
  static const _swipeThreshold = 80.0;

  bool _controlsVisible = true;
  bool _aspectMenuOpen = false;
  Timer? _hideTimer;

  _Drag _drag = _Drag.none;
  Offset? _origin;
  double _startVolume = 1;
  double _startBrightness = 1;
  double _dragDx = 0;
  bool _synced = true;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _scheduleHide();
  }

  @override
  void didUpdateWidget(LivePlayerView old) {
    super.didUpdateWidget(old);
    if (old.channel?.id != widget.channel?.id ||
        (widget.playError != null && old.playError == null)) {
      _controlsVisible = true;
      _scheduleHide();
    } else if (old.playing != widget.playing && widget.playing) {
      _scheduleHide();
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  void _showControls() {
    if (!_controlsVisible) setState(() => _controlsVisible = true);
    _scheduleHide();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(_hideAfter, () {
      if (!mounted) return;
      if (!widget.playing || widget.playError != null || _aspectMenuOpen) return;
      setState(() => _controlsVisible = false);
    });
  }

  void _onTap() {
    if (_aspectMenuOpen) {
      setState(() => _aspectMenuOpen = false);
      return;
    }
    if (_controlsVisible) {
      _hideTimer?.cancel();
      setState(() => _controlsVisible = false);
    } else {
      _showControls();
    }
  }

  // ── gestures ─────────────────────────────────────────────────────────────

  void _onPanStart(DragStartDetails d) {
    _origin = d.localPosition;
    _drag = _Drag.none;
    _dragDx = 0;
    _startVolume = widget.levels.volume;
    _startBrightness = widget.levels.brightness;
    _synced = !DeviceControl.isSupported;
    if (DeviceControl.isSupported) {
      final gen = ++_gen;
      unawaited(() async {
        await widget.levels.sync();
        if (!mounted || gen != _gen) return;
        _startVolume = widget.levels.volume;
        _startBrightness = widget.levels.brightness;
        _synced = true;
      }());
    }
  }

  void _onPanUpdate(DragUpdateDetails d, Size size) {
    final origin = _origin;
    if (origin == null || size.width <= 0 || size.height <= 0) return;
    final dx = d.localPosition.dx - origin.dx;
    final dy = d.localPosition.dy - origin.dy;

    if (_drag == _Drag.none) {
      if (dx.abs() < 12 && dy.abs() < 12) return;
      if (dx.abs() >= dy.abs()) {
        setState(() => _drag = _Drag.channel);
      } else {
        setState(() {
          _drag = origin.dx < size.width / 2
              ? _Drag.brightness
              : _Drag.volume;
          if (_aspectMenuOpen) _aspectMenuOpen = false;
        });
      }
    }

    switch (_drag) {
      case _Drag.channel:
        setState(() => _dragDx = dx);
      case _Drag.volume:
        if (!_synced) return;
        widget.levels.setVolume(_startVolume - dy / size.height);
      case _Drag.brightness:
        if (!_synced) return;
        widget.levels.setBrightness(_startBrightness - dy / size.height);
      case _Drag.none:
        break;
    }
  }

  void _onPanEnd(DragEndDetails _) {
    final wasChannel = _drag == _Drag.channel;
    final dx = _dragDx;
    setState(() {
      _drag = _Drag.none;
      _origin = null;
      _dragDx = 0;
    });
    if (wasChannel) {
      if (dx <= -_swipeThreshold) {
        widget.onNextChannel();
      } else if (dx >= _swipeThreshold) {
        widget.onPrevChannel();
      }
    }
    _scheduleHide();
  }

  // ── build ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final pad = widget.fullscreen ? MediaQuery.paddingOf(context) : EdgeInsets.zero;
    return ColoredBox(
      color: Colors.black,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _onTap,
            onDoubleTap: widget.video == null ? null : widget.onTogglePlay,
            onPanStart: _onPanStart,
            onPanUpdate: (d) => _onPanUpdate(d, size),
            onPanEnd: _onPanEnd,
            child: Stack(
              fit: StackFit.expand,
              children: [
                _videoLayer(),
                if (widget.video == null &&
                    !widget.buffering &&
                    widget.playError == null)
                  const Center(
                    child: Text(
                      '选择频道开始播放',
                      style: TextStyle(color: Colors.white54),
                    ),
                  ),
                if (widget.buffering && widget.playError == null)
                  _bufferingIndicator(),
                if (_drag == _Drag.volume || _drag == _Drag.brightness)
                  _sideHud(),
                if (_drag == _Drag.channel && _dragDx.abs() > 24)
                  _swipeHint(),
                _bannerLayer(pad),
                _toastLayer(pad),
                if (widget.playError != null) _errorLayer(),
                if (_controlsVisible &&
                    !widget.suspendControls &&
                    _drag == _Drag.none)
                  _controls(context, pad, size),
                if (_aspectMenuOpen && !widget.suspendControls)
                  _aspectMenu(pad),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _videoLayer() {
    final video = widget.video;
    if (video == null) return const SizedBox.expand();
    final native = widget.videoAspect <= 0 ? 16 / 9 : widget.videoAspect;
    Widget painted = Video(
      controller: video,
      controls: NoVideoControls,
      fill: Colors.black,
      fit: BoxFit.fill,
    );
    if (!DeviceControl.isSupported) {
      painted = ListenableBuilder(
        listenable: widget.levels,
        builder: (context, child) => ColorFiltered(
          colorFilter: ColorFilter.mode(
            Colors.black.withValues(alpha: 1 - widget.levels.brightness),
            BlendMode.darken,
          ),
          child: child,
        ),
        child: painted,
      );
    }

    Widget fitted(BoxFit fit) => FittedBox(
          fit: fit,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(width: native * 100, height: 100, child: painted),
        );

    switch (widget.aspect) {
      case LiveAspectMode.contain:
        return Center(child: AspectRatio(aspectRatio: native, child: painted));
      case LiveAspectMode.ratio16_9:
        return Center(
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: fitted(BoxFit.cover),
          ),
        );
      case LiveAspectMode.ratio4_3:
        return Center(
          child: AspectRatio(
            aspectRatio: 4 / 3,
            child: fitted(BoxFit.cover),
          ),
        );
      case LiveAspectMode.cover:
        return SizedBox.expand(child: fitted(BoxFit.cover));
    }
  }

  Widget _bufferingIndicator() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(color: Colors.white70),
          if (widget.slowBuffering) ...[
            const SizedBox(height: 12),
            const Text(
              '加载较慢，正在努力…',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ],
        ],
      ),
    );
  }

  Widget _sideHud() {
    final isVol = _drag == _Drag.volume;
    return ListenableBuilder(
      listenable: widget.levels,
      builder: (context, _) {
        final l = widget.levels;
        final value = (isVol ? l.volume : l.brightnessNorm).clamp(0.0, 1.0);
        final icon = isVol
            ? (l.volume <= 0.01
                ? Icons.volume_off
                : l.volume < 0.5
                    ? Icons.volume_down
                    : Icons.volume_up)
            : Icons.brightness_6;
        return Center(
          child: _Pill(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, color: Colors.white, size: 22),
                    const SizedBox(width: 8),
                    Text(
                      '${(value * 100).round()}%',
                      style: const TextStyle(color: Colors.white, fontSize: 15),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: 120,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: value,
                      minHeight: 3,
                      backgroundColor: Colors.white24,
                      color: _pink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _swipeHint() {
    final next = _dragDx < 0;
    final armed = _dragDx.abs() >= _swipeThreshold;
    return Center(
      child: _Pill(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              next ? Icons.skip_next : Icons.skip_previous,
              color: armed ? _pink : Colors.white70,
              size: 22,
            ),
            const SizedBox(width: 8),
            Text(
              armed
                  ? (next ? '松开切到下一台' : '松开切到上一台')
                  : (next ? '继续滑动换下一台' : '继续滑动换上一台'),
              style: TextStyle(
                color: armed ? Colors.white : Colors.white70,
                fontSize: 14,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Channel name card shown for a moment after switching.
  Widget _bannerLayer(EdgeInsets pad) {
    return ValueListenableBuilder<IptvChannel?>(
      valueListenable: widget.banner,
      builder: (context, ch, _) {
        if (ch == null) return const SizedBox.shrink();
        return Positioned(
          top: 12 + pad.top,
          left: 12 + pad.left,
          right: 12 + pad.right,
          child: Align(
            alignment: Alignment.topLeft,
            child: Container(
              padding: const EdgeInsets.fromLTRB(8, 8, 14, 8),
              decoration: BoxDecoration(
                color: const Color(0xCC000000),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LiveLogo(url: ch.logoUrl, dark: true, size: 32),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      ch.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _toastLayer(EdgeInsets pad) {
    return ValueListenableBuilder<String?>(
      valueListenable: widget.toast,
      builder: (context, text, _) {
        if (text == null) return const SizedBox.shrink();
        return Positioned(
          left: 16 + pad.left,
          right: 16 + pad.right,
          bottom: 64 + pad.bottom,
          child: Center(
            child: Material(
              color: const Color(0xCC000000),
              borderRadius: BorderRadius.circular(20),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Text(
                  text,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _errorLayer() {
    return Positioned.fill(
      child: ColoredBox(
        color: const Color(0xB3000000),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.tv_off, color: Colors.white54, size: 36),
                const SizedBox(height: 10),
                const Text(
                  '这个频道暂时看不了',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  '可能是对方信号临时中断',
                  style: TextStyle(color: Colors.white54, fontSize: 12),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: _pink),
                      onPressed: widget.onRetry,
                      child: Text(widget.retryLabel),
                    ),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white54),
                      ),
                      onPressed: widget.onNextChannel,
                      child: const Text('看看别的频道'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _controls(BuildContext context, EdgeInsets pad, Size size) {
    final showPrevNext = widget.fullscreen || size.width >= 480;
    Widget icon(
      IconData data,
      VoidCallback? onTap, {
      String? tooltip,
      Color color = Colors.white,
    }) {
      return IconButton(
        tooltip: tooltip,
        visualDensity: VisualDensity.compact,
        onPressed: onTap == null
            ? null
            : () {
                onTap();
                _scheduleHide();
              },
        icon: Icon(data, color: color),
      );
    }

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x00000000), Color(0xCC000000)],
          ),
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            4 + pad.left,
            20,
            4 + pad.right,
            6 + pad.bottom,
          ),
          child: Row(
            children: [
              if (showPrevNext)
                icon(Icons.skip_previous, widget.onPrevChannel, tooltip: '上一台'),
              icon(
                widget.playing ? Icons.pause : Icons.play_arrow,
                widget.video == null ? null : widget.onTogglePlay,
              ),
              if (showPrevNext)
                icon(Icons.skip_next, widget.onNextChannel, tooltip: '下一台'),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    widget.channel?.name ?? '未选择频道',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              if (widget.channel != null)
                icon(
                  widget.favorite ? Icons.star_rounded : Icons.star_border_rounded,
                  widget.onToggleFavorite,
                  tooltip: widget.favorite ? '取消收藏' : '收藏',
                  color: widget.favorite ? const Color(0xFFFFB300) : Colors.white,
                ),
              if (widget.hasAltLines)
                icon(
                  Icons.swap_horiz_rounded,
                  widget.onSwapLine,
                  tooltip: '换一路画面',
                ),
              IconButton(
                tooltip: '画面比例',
                visualDensity: VisualDensity.compact,
                onPressed: () {
                  setState(() => _aspectMenuOpen = !_aspectMenuOpen);
                  _scheduleHide();
                },
                icon: Icon(
                  Icons.aspect_ratio_rounded,
                  color: _aspectMenuOpen || widget.aspect != LiveAspectMode.contain
                      ? _pink
                      : Colors.white,
                ),
              ),
              if (widget.fullscreen && widget.onOpenChannels != null)
                TextButton(
                  onPressed: widget.onOpenChannels,
                  child: const Text('频道', style: TextStyle(color: _pink)),
                ),
              icon(
                widget.fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
                widget.video == null && !widget.fullscreen
                    ? null
                    : (widget.fullscreen
                        ? widget.onExitFullscreen
                        : widget.onEnterFullscreen),
                tooltip: widget.fullscreen ? '退出全屏' : '全屏',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _aspectMenu(EdgeInsets pad) {
    return Positioned(
      right: 8 + pad.right,
      bottom: 56 + pad.bottom,
      child: Material(
        color: const Color(0xF2141414),
        borderRadius: BorderRadius.circular(10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final mode in LiveAspectMode.values)
              InkWell(
                onTap: () {
                  setState(() => _aspectMenuOpen = false);
                  widget.onAspectChanged(mode);
                  _scheduleHide();
                },
                child: SizedBox(
                  width: 88,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      mode.label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: widget.aspect == mode ? _pink : Colors.white,
                        fontWeight: widget.aspect == mode
                            ? FontWeight.w700
                            : FontWeight.w400,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.child});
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
