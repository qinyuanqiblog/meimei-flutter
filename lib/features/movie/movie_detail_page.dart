import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';

import '../../core/adaptive/adaptive_scope.dart';
import '../../core/theme/meimei_palette.dart';
import '../../data/models/movie_models.dart';
import '../../data/movie_api.dart';
import '../../state/favorite_seen_store.dart';
import '../../state/history_store.dart';
import '../../state/player_settings_store.dart';
import '../../widgets/async_body.dart';
import '../../widgets/movie_card.dart';
import '../../widgets/skeleton.dart';
import '../player/meimei_player.dart';

const _episodeSegmentSize = 30;

class MovieDetailPage extends StatefulWidget {
  const MovieDetailPage({
    super.key,
    required this.movieId,
    required this.onOpenMovie,
    required this.onOpenSearch,
  });

  final String movieId;
  final ValueChanged<String> onOpenMovie;
  final void Function({String? q, String? type}) onOpenSearch;

  @override
  State<MovieDetailPage> createState() => _MovieDetailPageState();
}

class _MovieDetailPageState extends State<MovieDetailPage> {
  bool _loading = true;
  String? _error;
  Movie? _movie;
  List<PlaySource> _sources = [];
  List<Movie> _related = [];
  bool _favorited = false;
  int _sourceIndex = 0;
  int _episode = 1; // 1-based
  bool _descExpanded = false;
  /// H5 默认「全部」展开；分组仅长剧备用。
  bool _episodeGroupMode = false;
  bool _episodeAsc = true;
  int _episodeSegmentIndex = 0;
  Future<void> Function()? _castAction;
  Future<void> Function()? _pauseAction;

  /// Keep player State across portrait↔landscape tree swaps.
  final GlobalKey _playerKey = GlobalKey();

  static const _dockStatusStyle = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemStatusBarContrastEnforced: false,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Xiaomi / some OEMs ignore AnnotatedRegion until explicitly set.
      SystemChrome.setSystemUIOverlayStyle(_dockStatusStyle);
      _load();
    });
  }

  PlaySource? get _source =>
      _sources.isEmpty
          ? null
          : _sources[_sourceIndex.clamp(0, _sources.length - 1)];

  int get _episodeCount => _source?.episodeCount ?? 0;
  bool get _isMulti => _episodeCount > 1;
  bool get _canGroup => _episodeCount > 40;
  bool get _useSegments => _episodeGroupMode && _canGroup;

  List<({int start, int end, String label})> get _segments {
    final total = _episodeCount;
    if (total <= 0) return const [];
    if (!_useSegments) {
      return [(start: 0, end: total - 1, label: '1-$total')];
    }
    final segs = <({int start, int end, String label})>[];
    for (var i = 0; i < total; i += _episodeSegmentSize) {
      final end = (i + _episodeSegmentSize - 1).clamp(0, total - 1);
      segs.add((start: i, end: end, label: '${i + 1}-${end + 1}'));
    }
    return segs;
  }

  List<({int realIndex, String shortName})> get _displayEpisodes {
    final total = _episodeCount;
    if (total <= 0) return const [];
    late List<({int realIndex, String shortName})> list;
    if (_useSegments) {
      final segs = _segments;
      final seg = segs[_episodeSegmentIndex.clamp(0, segs.length - 1)];
      list = [
        for (var i = seg.start; i <= seg.end; i++)
          (realIndex: i, shortName: '${i + 1}'),
      ];
    } else {
      list = [
        for (var i = 0; i < total; i++) (realIndex: i, shortName: '${i + 1}'),
      ];
    }
    return _episodeAsc ? list : list.reversed.toList();
  }

  /// 0-based max episode marked "watched" (gray). Only completed history
  /// counts — mid-watch on ep N must not gray 1…N-1 (jump-select friendly).
  int get _watchedMax {
    final movie = _movie;
    if (movie == null) return -1;
    final hist = context.read<HistoryStore>().find(movie.id);
    if (hist == null || _episodeCount <= 0 || !hist.completed) return -1;
    return hist.episodeIndex.clamp(1, _episodeCount) - 1;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final api = context.read<MovieApi>();
    final historyStore = context.read<HistoryStore>();
    final seenStore = context.read<FavoriteSeenStore>();
    try {
      final movie = await api.getMovieDetail(widget.movieId);
      final sources = await api.getMovieSources(widget.movieId);
      final related = await api.getRelatedMovies(widget.movieId, size: 12);
      final fav = await api.getFavoriteStatus(widget.movieId);
      final history = historyStore.find(widget.movieId);

      // Prefer last watched source so resume keeps the same line.
      var sourceIndex = 0;
      if (history?.sourceId != null) {
        final i = sources.indexWhere((s) => s.id == history!.sourceId);
        if (i >= 0) sourceIndex = i;
      } else if (movie.bestSourceId != null) {
        final i = sources.indexWhere((s) => s.id == movie.bestSourceId);
        if (i >= 0) sourceIndex = i;
      }

      final epCount = sources.isEmpty
          ? 0
          : sources[sourceIndex.clamp(0, sources.length - 1)].episodeCount;
      final episode = history != null &&
              history.episodeIndex > 0 &&
              (epCount <= 0 || history.episodeIndex <= epCount)
          ? history.episodeIndex
          : 1;

      var asc = true;
      if (epCount > 10) {
        asc = episode < epCount / 2;
      }

      if (!mounted) return;
      setState(() {
        _movie = movie;
        _sources = sources;
        _related = related;
        _favorited = fav;
        _sourceIndex = sourceIndex;
        _episode = episode;
        _episodeAsc = asc;
        _episodeGroupMode = false;
        _loading = false;
      });
      _syncSegment(episode - 1);
      seenStore.markSeen(movie.id, movie.latestEpisode);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  void _syncSegment(int zeroBased) {
    final segs = _segments;
    if (segs.length <= 1) {
      _episodeSegmentIndex = 0;
      return;
    }
    final found = segs.indexWhere((s) => zeroBased >= s.start && zeroBased <= s.end);
    if (found >= 0) _episodeSegmentIndex = found;
  }

  Future<void> _toggleFavorite() async {
    final movie = _movie;
    if (movie == null) return;
    final api = context.read<MovieApi>();
    try {
      if (_favorited) {
        await api.removeFavorite(movie.id);
      } else {
        await api.addFavorite(movie.id);
      }
      if (mounted) setState(() => _favorited = !_favorited);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('操作失败，请稍后重试')),
      );
    }
  }

  Future<void> _share() async {
    final movie = _movie;
    if (movie == null) return;
    final text = '${movie.title}${movie.year.isNotEmpty ? ' (${movie.year})' : ''} · 梅梅影院';
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('片名已复制，可以分享给朋友')),
    );
  }

  Future<void> _playTrailer() async {
    final url = _movie?.trailerUrl;
    if (url == null || url.isEmpty) return;
    final settings = context.read<PlayerSettingsStore>();
    Player? player;
    try {
      await _pauseAction?.call();
      if (!mounted) return;
      final hw = settings.hardwareAcceleration;
      var hwdec = settings.effectiveHwdec;
      String? vo;
      if (!kIsWeb && Platform.isAndroid) {
        vo = settings.effectiveAndroidVo;
        if (vo == 'mediacodec_embed') {
          if (!hw || hwdec == 'no') {
            vo = null;
          } else {
            hwdec = 'mediacodec';
          }
        }
      }
      player = Player(
        configuration: PlayerConfiguration(
          bufferSize: settings.bufferSize,
          osc: false,
          adBlocker: true,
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
      await player.open(Media(url));
      if (!mounted) {
        await player.dispose();
        return;
      }
      await showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          backgroundColor: Colors.black,
          insetPadding: const EdgeInsets.all(16),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(
              children: [
                Video(
                  controller: controller,
                  controls: AdaptiveVideoControls,
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close, color: Colors.white),
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black54,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('预告片播放失败')),
      );
    } finally {
      await player?.dispose();
    }
  }

  void _openSourceSheet() {
    if (_sources.length <= 1) return;
    final colors = MeimeiPalette.of(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.bgCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: .min,
            children: [
              const SizedBox(height: 8),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '选择播放线路',
                        style: TextStyle(
                          fontWeight: .w700,
                          fontSize: 16,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('关闭'),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  itemCount: _sources.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, i) {
                    final s = _sources[i];
                    final selected = i == _sourceIndex;
                    return Material(
                      color: selected
                          ? colors.accent.withValues(alpha: 0.1)
                          : colors.bgPrimary.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          Navigator.pop(ctx);
                          if (i == _sourceIndex) return;
                          final keep = _episode;
                          final nextCount = _sources[i].episodeCount;
                          setState(() {
                            _sourceIndex = i;
                            if (nextCount > 0 && keep > nextCount) {
                              _episode = nextCount;
                            }
                            _syncSegment(_episode - 1);
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: selected
                                  ? colors.accent.withValues(alpha: 0.45)
                                  : colors.border,
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: .start,
                                  children: [
                                    Text(
                                      s.label,
                                      maxLines: 1,
                                      overflow: .ellipsis,
                                      style: TextStyle(
                                        fontWeight: .w600,
                                        fontSize: 15,
                                        color: colors.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      crossAxisAlignment: .center,
                                      children: [
                                        if ((s.quality ?? '').isNotEmpty)
                                          _sourceTag(s.quality!, colors),
                                        if ((s.subtitle ?? '').isNotEmpty)
                                          _sourceTag(s.subtitle!, colors),
                                        Text(
                                          s.episodeCount > 0
                                              ? '${s.episodeCount}集'
                                              : '正片',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: colors.textTertiary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              if (selected)
                                Icon(
                                  Icons.check,
                                  color: colors.accent,
                                  size: 20,
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final movie = _movie;
    final colors = MeimeiPalette.of(context);
    final metrics = AdaptiveScope.of(context);
    final split = metrics.useWidePlaybackLayout;
    final pad = metrics.pagePadding;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: _dockStatusStyle,
      child: Scaffold(
        backgroundColor: colors.bgPrimary,
        body: AsyncBody(
          loading: _loading,
          error: _error,
          isEmpty: movie == null,
          onRetry: _load,
          skeleton: const MovieDetailSkeleton(),
          child: movie == null
              ? const SizedBox.shrink()
              : split
                  ? _buildSplitBody(movie, colors, pad)
                  : _buildPhoneBody(movie, colors, pad),
        ),
      ),
    );
  }

  /// Same [MeimeiPlayer] instance identity via [_playerKey] for both layouts.
  Widget _buildPlayer(Movie movie, {required bool fillsAvailable}) {
    return MeimeiPlayer(
      key: _playerKey,
      movie: movie,
      sources: _sources,
      sourceIndex: _sourceIndex,
      episode: _episode,
      fillsAvailable: fillsAvailable,
      onSourceChanged: (i) => setState(() {
        _sourceIndex = i;
        _syncSegment(_episode - 1);
      }),
      onEpisodeChanged: (e) => setState(() {
        _episode = e;
        _syncSegment(e - 1);
      }),
      onOpenSourceSheet: _openSourceSheet,
      onRegisterCast: (cast) {
        _castAction = cast;
      },
      onRegisterPause: (pause) {
        _pauseAction = pause;
      },
    );
  }

  /// Phone / tablet portrait: player on top, scrollable info below.
  Widget _buildPhoneBody(Movie movie, MeimeiPalette colors, double pad) {
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        _buildPlayerDock(
          fillsAvailable: false,
          player: _buildPlayer(movie, fillsAvailable: false),
        ),
        _buildFraudTip(),
        Expanded(child: _buildDetailScroll(movie, colors, pad)),
      ],
    );
  }

  /// Tablet / desktop / TV landscape: player left, info right (Kazumi-like).
  Widget _buildSplitBody(Movie movie, MeimeiPalette colors, double pad) {
    return Row(
      crossAxisAlignment: .stretch,
      children: [
        Expanded(
          flex: 7,
          child: ColoredBox(
            color: Colors.black,
            child: SafeArea(
              right: false,
              child: Column(
                children: [
                  Expanded(
                    child: _buildPlayerDock(
                      fillsAvailable: true,
                      player: _buildPlayer(movie, fillsAvailable: true),
                    ),
                  ),
                  _buildFraudTip(),
                ],
              ),
            ),
          ),
        ),
        VerticalDivider(width: 1, color: colors.border),
        Expanded(
          flex: 5,
          child: SafeArea(
            left: false,
            child: _buildDetailScroll(movie, colors, pad),
          ),
        ),
      ],
    );
  }

  Widget _buildPlayerDock({
    required bool fillsAvailable,
    required Widget player,
  }) {
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: fillsAvailable ? StackFit.expand : StackFit.loose,
        children: [
          if (fillsAvailable)
            player
          else
            Column(
              mainAxisSize: .min,
              children: [
                SizedBox(height: MediaQuery.paddingOf(context).top),
                player,
              ],
            ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                child: Row(
                  children: [
                    _dockNavButton(
                      icon: Icons.arrow_back_ios_new_rounded,
                      iconSize: 16,
                      onTap: () => Navigator.of(context).maybePop(),
                    ),
                    const Spacer(),
                    _dockNavButton(
                      icon: Icons.cast_rounded,
                      onTap: () {
                        final cast = _castAction;
                        if (cast == null) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('请等待视频就绪后再投屏'),
                            ),
                          );
                          return;
                        }
                        unawaited(cast());
                      },
                    ),
                    const SizedBox(width: 6),
                    _dockNavButton(
                      icon: _favorited
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      onTap: _toggleFavorite,
                    ),
                    const SizedBox(width: 6),
                    _dockNavButton(
                      icon: Icons.share_rounded,
                      onTap: _share,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailScroll(Movie movie, MeimeiPalette colors, double pad) {
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _buildVideoInfo(movie, colors),
        Padding(
          padding: EdgeInsets.fromLTRB(pad, 8, pad, 0),
          child: Column(
            crossAxisAlignment: .stretch,
            children: [
              _buildMetaChips(movie, colors),
              if (_showPlayModule) _buildPlayModule(colors),
              if ((movie.blurb ?? movie.description ?? '').trim().isNotEmpty)
                _buildDesc(movie, colors),
              if (movie.director.isNotEmpty || movie.actors.isNotEmpty)
                _buildCast(movie, colors),
              if (_related.isNotEmpty) _buildRelated(colors),
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  /// H5 `.nav-back` / `.nav-share` — 56rpx glass circle on player.
  Widget _dockNavButton({
    required IconData icon,
    required VoidCallback onTap,
    double iconSize = 18,
  }) {
    return Material(
      color: const Color(0x59000000),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 28, // 56rpx
          height: 28,
          child: Icon(icon, size: iconSize, color: Colors.white),
        ),
      ),
    );
  }

  /// 满宽矮条（横向撑满好看）；高度跟文字走，绝不参与纵向撑满屏。
  Widget _buildFraudTip() {
    return const ColoredBox(
      color: Color(0xFF1A1412),
      child: SizedBox(
        width: double.infinity,
        child: Padding(
          padding: EdgeInsets.fromLTRB(12, 5, 12, 6),
          child: Text(
            '本站免费观影，切勿轻信视频内广告、加群或转账信息',
            textAlign: .center,
            style: TextStyle(
              color: Color(0xB8FFE8D6),
              fontSize: 10,
              height: 1.45,
              fontWeight: .w500,
            ),
          ),
        ),
      ),
    );
  }

  bool get _canSwitchSource => _sources.length > 1;

  bool get _showPlayModule {
    if (_sources.isEmpty || _episodeCount <= 0) return false;
    return _isMulti || _canSwitchSource;
  }

  String get _scoreText {
    final score = _movie?.displayScore;
    if (score == null) return '';
    return score.toStringAsFixed(1);
  }

  String get _ratingCountText {
    final count = _movie?.ratingCount;
    if (count == null || count <= 0) return '';
    if (count >= 10000) {
      final wan = count / 10000;
      final text = wan.toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '');
      return '$text万人评';
    }
    return '$count人评';
  }

  String get _statusText {
    final movie = _movie;
    if (movie == null) return '';
    final latest = movie.latestEpisode ?? movie.totalEpisodes ?? 0;
    final current = _episodeCount;
    final multi = latest > 1 || current > 1;
    if (!multi) return '';
    if (movie.isEnd) {
      if (latest > 1) return '全$latest集';
      if (current > 1) return '全$current集';
      return '';
    }
    if (latest > 1) return '更新至$latest集';
    if (current > 1) return '更新至$current集';
    return '连载中';
  }

  /// H5: film / tv / anime / variety from category names.
  String _resolveContentType(Movie movie) {
    final names = movie.categories
        .map((c) => c.name.trim())
        .where((n) => n.isNotEmpty)
        .toList();
    if (names.isEmpty) return '';
    final text = names.join('|');
    if (RegExp(r'动漫|动画').hasMatch(text)) return 'anime';
    if (text.contains('综艺')) return 'variety';
    if (names.any((n) =>
        RegExp(r'连续剧|电视剧').hasMatch(n) ||
        (RegExp(r'剧$').hasMatch(n) &&
            !RegExp(r'剧情|短剧|漫剧').hasMatch(n)))) {
      return 'tv';
    }
    const filmTags = {
      '电影片',
      '电影',
      '动作片',
      '喜剧片',
      '爱情片',
      '科幻片',
      '恐怖片',
      '剧情片',
      '战争片',
      '记录片',
      '纪录片',
      '伦理片',
      '理论片',
      '4K电影',
    };
    if (text.contains('电影') ||
        names.any((n) =>
            filmTags.contains(n) ||
            (RegExp(r'片$').hasMatch(n) &&
                !RegExp(r'动漫|动画').hasMatch(n)))) {
      return 'film';
    }
    return '';
  }

  String _contentTypeLabel(String type) => switch (type) {
        'film' => '电影',
        'tv' => '剧集',
        'anime' => '动漫',
        'variety' => '综艺',
        _ => '',
      };

  List<({String key, String label, String kind, String? type})> _metaChips(
    Movie movie,
  ) {
    final chips = <({String key, String label, String kind, String? type})>[];
    final area = (movie.area ?? '').trim();
    if (area.isNotEmpty) {
      chips.add((key: 'area', label: area, kind: 'area', type: null));
    }
    final type = _resolveContentType(movie);
    final typeLabel = _contentTypeLabel(type);
    if (type.isNotEmpty && typeLabel.isNotEmpty) {
      chips.add((
        key: 'type-$type',
        label: typeLabel,
        kind: 'type',
        type: type,
      ));
    }
    var catCount = 0;
    for (final cat in movie.categories) {
      final name = cat.name.trim();
      if (name.isEmpty) continue;
      if (typeLabel.isNotEmpty &&
          (name == typeLabel || name == '电影' || name == '电影片')) {
        continue;
      }
      if (type == 'anime' && RegExp(r'^(国产)?(动漫|动画)$').hasMatch(name)) {
        continue;
      }
      if (type == 'tv' && RegExp(r'^(连续剧|电视剧)$').hasMatch(name)) continue;
      if (type == 'variety' && name == '综艺') continue;
      chips.add((
        key: 'cat-${cat.id.isEmpty ? name : cat.id}',
        label: name,
        kind: 'category',
        type: type.isEmpty ? null : type,
      ));
      catCount++;
      if (catCount >= 2) break;
    }
    if (movie.year.isNotEmpty) {
      chips.add((key: 'year', label: movie.year, kind: 'year', type: null));
    }
    final status = _statusText;
    if (status.isNotEmpty) {
      chips.add((key: 'status', label: status, kind: 'status', type: null));
    }
    return chips;
  }

  void _onMetaChipTap(
    ({String key, String label, String kind, String? type}) chip,
  ) {
    switch (chip.kind) {
      case 'type':
        widget.onOpenSearch(type: chip.type);
      case 'category':
        widget.onOpenSearch(q: chip.label, type: chip.type);
      case 'area':
        final type = _movie == null ? null : _resolveContentType(_movie!);
        widget.onOpenSearch(
          q: chip.label,
          type: (type ?? '').isEmpty ? null : type,
        );
      default:
        break;
    }
  }

  Widget _sourceTag(String text, MeimeiPalette colors) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: colors.accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, color: colors.accent),
      ),
    );
  }

  // H5 warm-light detail surface tokens (rpx ÷ 2).
  static const _accentOrange = Color(0xFFF5C896);
  static const _playModuleBg = Color(0xFFF7F0E6);
  static const _softCream = Color(0xF2FFF9F3); // rgba(255,249,243,0.95)
  static const _borderWarm = Color(0xD9E8DCD0); // rgba(232,220,208,0.85)
  static const _borderWarmSoft = Color(0xE6E8DCD0);
  static const _watchedBg = Color(0x8CE8DCD0);
  Widget _titleBar(MeimeiPalette colors) {
    return Container(
      width: 4,
      height: 14,
      margin: const EdgeInsets.only(right: 8),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: .topCenter,
          end: .bottomCenter,
          colors: [colors.accent, colors.accentSoft],
        ),
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }

  Widget _buildVideoInfo(Movie movie, MeimeiPalette colors) {
    final subtitle = (movie.subTitle ?? movie.originalTitle ?? '').trim();
    final score = _scoreText;
    final ratingCount = _ratingCountText;
    final hasTrailer = (movie.trailerUrl ?? '').isNotEmpty;

    // H5 .video-info: plain bg + spacing-md padding.
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Text(
            movie.title,
            style: TextStyle(
              fontSize: 18,
              fontWeight: .w700,
              color: colors.textPrimary,
              height: 1.25,
            ),
          ),
          if (subtitle.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 11,
              ),
            ),
          ],
          if (score.isNotEmpty || hasTrailer) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                if (score.isNotEmpty)
                  Expanded(
                    child: Row(
                      children: [
                        const Icon(
                          Icons.star_rounded,
                          size: 12,
                          color: _accentOrange,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          score,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: .w700,
                            color: colors.accent,
                          ),
                        ),
                        if (ratingCount.isNotEmpty) ...[
                          const SizedBox(width: 2),
                          Text(
                            ratingCount,
                            style: TextStyle(
                              fontSize: 11,
                              color: colors.textTertiary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  )
                else
                  const Spacer(),
                if (hasTrailer)
                  GestureDetector(
                    onTap: _playTrailer,
                    behavior: .opaque,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: 3,
                      ),
                      child: Text(
                        '预告',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: .w600,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMetaChips(Movie movie, MeimeiPalette colors) {
    final chips = _metaChips(movie);
    if (chips.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Wrap(
        spacing: 10,
        runSpacing: 4,
        children: [
          for (final chip in chips)
            GestureDetector(
              onTap: chip.kind == 'year' || chip.kind == 'status'
                  ? null
                  : () => _onMetaChipTap(chip),
              behavior: .opaque,
              child: Row(
                mainAxisSize: .min,
                children: [
                  Text(
                    chip.label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: .w400,
                      color: chip.kind == 'year' || chip.kind == 'status'
                          ? colors.textTertiary
                          : colors.textSecondary,
                    ),
                  ),
                  if (chip.kind != 'year' && chip.kind != 'status')
                    Text(
                      '›',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1,
                        color: colors.textTertiary,
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String title, MeimeiPalette colors) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          _titleBar(colors),
          Text(
            title,
            style: TextStyle(
              fontWeight: .w700,
              fontSize: 14,
              color: colors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _playOrderBtn({
    required String label,
    required VoidCallback onTap,
    required MeimeiPalette colors,
    bool active = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: colors.accent.withValues(alpha: active ? 0.28 : 0.12),
          borderRadius: BorderRadius.circular(7),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: .w600,
            color: colors.accent,
          ),
        ),
      ),
    );
  }

  static const _episodeCols = 5;
  static const _episodeGap = 6.0; // H5 `.episode-grid { gap: 12rpx }`
  static const _episodeAspect = 1.85;
  static const _episodeMaxVisibleRows = 6;

  /// 集数网格。内部滚动区高度 = 整行数 × 行高（由实际宽度算出），
  /// 不用 shrinkWrap + maxHeight，避免滚到底时最后一排被切半行。
  Widget _buildEpisodeGrid(MeimeiPalette colors) {
    final eps = _displayEpisodes; // 只生成一次，避免 itemBuilder 里 O(n²)
    final watchedMax = _watchedMax;
    final rows = (eps.length / _episodeCols).ceil();
    final visibleRows = math.min(rows, _episodeMaxVisibleRows);

    return LayoutBuilder(
      builder: (context, c) {
        final itemW =
            (c.maxWidth - _episodeGap * (_episodeCols - 1)) / _episodeCols;
        final itemH = itemW / _episodeAspect;
        final height = visibleRows <= 0
            ? 0.0
            : visibleRows * itemH + (visibleRows - 1) * _episodeGap;

        return SizedBox(
          width: double.infinity,
          height: height,
          child: GridView.builder(
            // 线路 / 排序 / 分组变化时回到顶部，避免沿用旧的滚动偏移。
            key: ValueKey(
              '$_sourceIndex-$_episodeAsc-$_episodeGroupMode-$_episodeSegmentIndex',
            ),
            // Nested scrollable must not inherit MediaQuery top inset,
            // or it leaves a large blank under「播放线路」(unlike H5).
            padding: EdgeInsets.zero,
            physics: const ClampingScrollPhysics(),
            itemCount: eps.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: _episodeCols,
              mainAxisSpacing: _episodeGap,
              crossAxisSpacing: _episodeGap,
              childAspectRatio: _episodeAspect,
            ),
            itemBuilder: (_, i) {
              final ep = eps[i];
              final real = ep.realIndex;
              final selected = real + 1 == _episode;
              final watched = real <= watchedMax && !selected;
              return GestureDetector(
                onTap: () => setState(() => _episode = real + 1),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: selected
                        ? colors.accent
                        : watched
                            ? _watchedBg
                            : _softCream,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Center(
                    child: Text(
                      ep.shortName,
                      style: TextStyle(
                        fontWeight: selected ? .w600 : .w500,
                        fontSize: 13,
                        color: selected
                            ? Colors.white
                            : watched
                                ? colors.textTertiary
                                : colors.textSecondary,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildPlayModule(MeimeiPalette colors) {
    final source = _source;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _playModuleBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _borderWarm),
      ),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      _titleBar(colors),
                      Text(
                        _isMulti ? '选集' : '播放',
                        style: TextStyle(
                          fontWeight: .w700,
                          fontSize: 14,
                          color: colors.textPrimary,
                        ),
                      ),
                      if (_isMulti) ...[
                        const SizedBox(width: 6),
                        Text(
                          '$_episodeCount集',
                          style: TextStyle(
                            color: colors.textTertiary,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (_isMulti)
                  Row(
                    mainAxisSize: .min,
                    children: [
                      if (_canGroup) ...[
                        _playOrderBtn(
                          label: _episodeGroupMode ? '全部' : '分组',
                          active: _episodeGroupMode,
                          colors: colors,
                          onTap: () => setState(() {
                            _episodeGroupMode = !_episodeGroupMode;
                            if (_episodeGroupMode) {
                              _syncSegment(_episode - 1);
                            } else {
                              _episodeSegmentIndex = 0;
                            }
                          }),
                        ),
                        const SizedBox(width: 5),
                      ],
                      _playOrderBtn(
                        label: _episodeAsc ? '正序' : '倒序',
                        colors: colors,
                        onTap: () =>
                            setState(() => _episodeAsc = !_episodeAsc),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          if (_canSwitchSource)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: GestureDetector(
                onTap: _openSourceSheet,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: _softCream,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: _borderWarmSoft),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: .start,
                          children: [
                            Text(
                              '播放线路',
                              style: TextStyle(
                                fontSize: 10,
                                color: colors.textTertiary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              source?.label ?? '线路',
                              maxLines: 1,
                              overflow: .ellipsis,
                              style: TextStyle(
                                fontWeight: .w600,
                                fontSize: 14,
                                color: colors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        '换 ›',
                        style: TextStyle(
                          color: colors.accent,
                          fontWeight: .w600,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_useSegments && _segments.length > 1)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SizedBox(
                height: 32,
                child: ListView.separated(
                  scrollDirection: .horizontal,
                  itemCount: _segments.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (_, i) {
                    final selected = i == _episodeSegmentIndex;
                    return GestureDetector(
                      onTap: () => setState(() => _episodeSegmentIndex = i),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: selected ? colors.accent : _softCream,
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(
                            color: selected ? colors.accent : _borderWarmSoft,
                          ),
                        ),
                        child: Text(
                          _segments[i].label,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: selected ? .w600 : .w400,
                            color: selected
                                ? Colors.white
                                : colors.textSecondary,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          if (_isMulti)
            _buildEpisodeGrid(colors)
          else if (source != null)
            GestureDetector(
              onTap: () => setState(() => _episode = 1),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 12),
                decoration: BoxDecoration(
                  color: colors.accent,
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: .center,
                child: const Text(
                  '正片',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: .w600,
                    fontSize: 14,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDesc(Movie movie, MeimeiPalette colors) {
    final text = (movie.description ?? movie.blurb ?? '').trim();
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          _sectionTitle('影片简介', colors),
          Text(
            text,
            maxLines: _descExpanded ? null : 3,
            overflow: _descExpanded ? null : .ellipsis,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 13,
              height: 1.65,
            ),
          ),
          const SizedBox(height: 6),
          GestureDetector(
            onTap: () => setState(() => _descExpanded = !_descExpanded),
            child: Text(
              _descExpanded ? '收起' : '展开',
              style: TextStyle(
                fontSize: 11,
                color: colors.accent,
                fontWeight: .w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCast(Movie movie, MeimeiPalette colors) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          _sectionTitle('演职员表', colors),
          if (movie.director.isNotEmpty) ...[
            Text(
              '导演',
              style: TextStyle(color: colors.textTertiary, fontSize: 11),
            ),
            const SizedBox(height: 8),
            _castRow(movie.director, colors),
          ],
          if (movie.actors.isNotEmpty) ...[
            SizedBox(height: movie.director.isNotEmpty ? 12 : 0),
            Text(
              '主演',
              style: TextStyle(color: colors.textTertiary, fontSize: 11),
            ),
            const SizedBox(height: 8),
            _castRow(movie.actors.take(16).toList(), colors),
          ],
        ],
      ),
    );
  }

  Widget _castAvatar(Person p, List<Color> gradient) {
    final initial = Text(
      p.name.isNotEmpty ? p.name[0] : '?',
      style: const TextStyle(
        color: Colors.white,
        fontWeight: .w600,
        fontSize: 13,
      ),
    );
    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: .topLeft,
          end: .bottomRight,
          colors: gradient,
        ),
      ),
      child: Center(child: initial),
    );
    final url = p.avatarUrl ?? '';
    return ClipOval(
      child: SizedBox(
        width: 40,
        height: 40,
        child: url.isEmpty
            ? fallback
            : Image.network(
                url,
                fit: .cover,
                errorBuilder: (_, _, _) => fallback,
              ),
      ),
    );
  }

  Widget _castRow(List<Person> people, MeimeiPalette colors) {
    // H5 .cast-list: flex-wrap + gap spacing-md.
    final avatarColors = [
      [colors.accentSoft, colors.accent],
      [const Color(0xFF8BC4A0), const Color(0xFFA8C5B5)],
      [_accentOrange, colors.accentSoft],
      [const Color(0xFFA8C5B5), const Color(0xFF8BC4A0)],
    ];
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (var i = 0; i < people.length; i++)
          GestureDetector(
            onTap: () => widget.onOpenSearch(q: people[i].name),
            child: SizedBox(
              width: 48,
              child: Column(
                mainAxisSize: .min,
                children: [
                  _castAvatar(people[i], avatarColors[i % avatarColors.length]),
                  const SizedBox(height: 4),
                  Text(
                    people[i].name,
                    maxLines: 1,
                    overflow: .ellipsis,
                    textAlign: .center,
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.2,
                      color: colors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildRelated(MeimeiPalette colors) {
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          _sectionTitle('相关推荐', colors),
          GridView.builder(
            shrinkWrap: true,
            // 嵌套滚动不要继承 MediaQuery 顶部 inset，否则标题和内容之间会空一大截。
            padding: EdgeInsets.zero,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _related.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 0.58,
            ),
            itemBuilder: (context, i) {
              final m = _related[i];
              return MovieCard(
                movie: m,
                onTap: () => widget.onOpenMovie(m.id),
              );
            },
          ),
        ],
      ),
    );
  }
}
