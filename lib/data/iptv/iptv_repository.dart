import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'iptv_catalog.dart';
import 'iptv_localize.dart';
import 'iptv_models.dart';
import 'iptv_sources.dart';
import 'm3u_parser.dart';

/// iptv-org channels.json (Chinese names / categories), only used by the
/// iptv-org source.
const kIptvChannelsApiUrl = 'https://iptv-org.github.io/api/channels.json';

const _lastChannelKey = 'meimei_iptv_last_channel';
const _disabledSourcesKey = 'meimei_iptv_disabled_sources_v1';
const _catalogCacheKey = 'meimei_iptv_catalog_v3'; // v3: fixed categories
const _cacheLinesPerChannel = 5;
const _metaCacheKey = 'meimei_iptv_channel_meta_v1';
const _metaCacheAtKey = 'meimei_iptv_channel_meta_at_v1';
const _metaCacheTtl = Duration(days: 7);

/// One progressive update of the merged catalog.
class IptvCatalogEvent {
  const IptvCatalogEvent({
    required this.playlist,
    required this.perSource,
    required this.failedIds,
    required this.total,
    required this.settled,
    required this.done,
    this.fromCache = false,
  });

  final IptvPlaylist playlist;

  /// Source id → channel count it contributed (loaded sources only).
  final Map<String, int> perSource;
  final Set<String> failedIds;

  /// Enabled sources / sources finished so far.
  final int total;
  final int settled;

  /// All sources settled (success or failure).
  final bool done;

  /// Came from the local cache rather than the network.
  final bool fromCache;
}

class IptvRepository {
  IptvRepository({Dio? dio, SharedPreferences? prefs})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 30),
                headers: const {'Accept': '*/*'},
              ),
            ),
        _prefs = prefs;

  final Dio _dio;
  SharedPreferences? _prefs;

  Future<SharedPreferences> _ensurePrefs() async {
    return _prefs ??= await SharedPreferences.getInstance();
  }

  /// Load exactly [source] (mirrors tried in order). Throws if all fail or the
  /// list is suspiciously small.
  Future<IptvPlaylist> fetchSource(
    IptvSource source, {
    bool forceRefreshMeta = false,
  }) async {
    final playlistFuture = _fetchM3uFallbacks(source);
    // Metadata is optional: swallow its errors right here so a failure that
    // lands while the playlist is still loading is never left unhandled.
    final metaFuture = source.useIptvOrgMeta
        ? _loadChannelMeta(forceRefresh: forceRefreshMeta).then<
            Map<String, IptvChannelMeta>>(
            (m) => m,
            onError: (Object _) => <String, IptvChannelMeta>{},
          )
        : null;

    final playlist = await playlistFuture;
    if (!source.useIptvOrgMeta) return _finalizeGeneric(playlist);

    return _enrichPlaylist(playlist, await metaFuture!);
  }

  // ── Merged catalog ────────────────────────────────────────────────────────

  /// Fetch every enabled source in parallel and emit a merged catalog.
  ///
  /// * If a local cache exists it is emitted first (instant start); network
  ///   results then replace it once ALL sources have settled (so the list never
  ///   shrinks mid-load).
  /// * With no cache, a merged catalog is emitted each time a source finishes,
  ///   so the first channels appear as soon as the fastest source answers.
  /// * Individual source failures are ignored; the stream errors only when no
  ///   source succeeded and there is no cache.
  Stream<IptvCatalogEvent> watchCatalog({
    bool useCache = true,
    bool forceRefreshMeta = false,
  }) {
    final ctrl = StreamController<IptvCatalogEvent>();
    var cancelled = false;
    ctrl.onCancel = () => cancelled = true;

    () async {
      try {
        final disabled = await loadDisabledSourceIds();
        final enabled = [
          for (final s in kIptvSources)
            if (!disabled.contains(s.id)) s,
        ];
        final total = enabled.length;
        if (enabled.isEmpty) {
          ctrl.addError(StateError('所有数据来源都已关闭，请在“数据来源”里至少开启一个'));
          return;
        }

        IptvPlaylist? cached;
        if (useCache) {
          cached = await _readCatalogCache(disabled);
          if (cached != null && !cancelled) {
            ctrl.add(
              IptvCatalogEvent(
                playlist: cached,
                perSource: const {},
                failedIds: const {},
                total: total,
                settled: 0,
                done: false,
                fromCache: true,
              ),
            );
          }
        }

        final parts = <SourcePlaylist>[];
        final failed = <String>{};
        var settled = 0;

        void emit({required bool done}) {
          if (cancelled || ctrl.isClosed) return;
          if (cached != null && !done) return; // don't shrink the cached list
          if (parts.isEmpty) return;
          ctrl.add(
            IptvCatalogEvent(
              playlist: mergeSourcePlaylists(parts),
              perSource: {
                for (final p in parts) p.source.id: p.playlist.channels.length,
              },
              failedIds: {...failed},
              total: total,
              settled: settled,
              done: done,
            ),
          );
        }

        await Future.wait([
          for (final s in enabled)
            () async {
              try {
                final pl = await fetchSource(
                  s,
                  forceRefreshMeta: forceRefreshMeta,
                );
                parts.add(SourcePlaylist(s, pl));
              } catch (_) {
                failed.add(s.id);
              }
              settled++;
              emit(done: settled == total);
            }(),
        ]);

        if (cancelled || ctrl.isClosed) return;
        if (parts.isEmpty) {
          if (cached == null) {
            ctrl.addError(StateError('所有直播源都加载失败，请检查网络后重试'));
          } else {
            // Offline: keep showing the cache, but tell the UI sync is over.
            ctrl.add(
              IptvCatalogEvent(
                playlist: cached,
                perSource: const {},
                failedIds: failed,
                total: total,
                settled: settled,
                done: true,
                fromCache: true,
              ),
            );
          }
        } else {
          unawaited(_writeCatalogCache(mergeSourcePlaylists(parts)));
        }
      } catch (e, st) {
        if (!ctrl.isClosed) ctrl.addError(e, st);
      } finally {
        if (!ctrl.isClosed) await ctrl.close();
      }
    }();

    return ctrl.stream;
  }

  Future<Set<String>> loadDisabledSourceIds() async {
    final prefs = await _ensurePrefs();
    return (prefs.getStringList(_disabledSourcesKey) ?? const <String>[])
        .toSet();
  }

  Future<void> saveDisabledSourceIds(Set<String> ids) async {
    final prefs = await _ensurePrefs();
    await prefs.setStringList(_disabledSourcesKey, ids.toList());
  }

  Future<void> _writeCatalogCache(IptvPlaylist playlist) async {
    try {
      final prefs = await _ensurePrefs();
      final data = [
        for (final c in playlist.channels)
          {
            'i': c.id,
            'n': c.name,
            'g': c.group,
            if (c.logoUrl != null) 'l': c.logoUrl,
            // Keep the cache small: top lines only; health probing refills.
            'L': [
              for (final line in c.lines.take(_cacheLinesPerChannel))
                [line.url, line.sourceId, line.responseMs],
            ],
          },
      ];
      await prefs.setString(_catalogCacheKey, jsonEncode(data));
    } catch (_) {}
  }

  Future<IptvPlaylist?> _readCatalogCache(Set<String> disabled) async {
    try {
      final prefs = await _ensurePrefs();
      final raw = prefs.getString(_catalogCacheKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      final out = <IptvChannel>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        final lines = <IptvLine>[];
        final rawLines = item['L'];
        if (rawLines is! List) continue;
        for (final l in rawLines) {
          if (l is! List || l.length < 2 || l[0] is! String) continue;
          final sid = '${l[1]}';
          if (disabled.contains(sid)) continue;
          lines.add(
            IptvLine(
              url: l[0] as String,
              sourceId: sid,
              headers: _sourceHeaders(sid),
              responseMs: l.length > 2 && l[2] is int ? l[2] as int : null,
            ),
          );
        }
        if (lines.isEmpty) continue;
        out.add(
          IptvChannel(
            id: '${item['i']}',
            name: '${item['n']}',
            group: '${item['g'] ?? '其他'}',
            logoUrl: item['l'] is String ? item['l'] as String : null,
            lines: lines,
          ),
        );
      }
      return out.isEmpty ? null : IptvPlaylist(channels: out);
    } catch (_) {
      return null;
    }
  }

  Map<String, String>? _sourceHeaders(String sourceId) {
    for (final s in kIptvSources) {
      if (s.id == sourceId) return s.headers;
    }
    return null;
  }

  Future<IptvPlaylist> _fetchM3uFallbacks(IptvSource source) async {
    Object? lastError;
    // Two passes over the mirrors: flaky networks often reset the first
    // handshake when several sources load in parallel.
    for (var pass = 0; pass < 2; pass++) {
      if (pass > 0) await Future<void>.delayed(const Duration(milliseconds: 800));
      for (final url in source.urls) {
        try {
          return await _fetchM3uUrl(url, source);
        } catch (e) {
          lastError = e;
        }
      }
    }
    throw StateError('${source.name} 加载失败：$lastError');
  }

  Future<IptvPlaylist> _fetchM3uUrl(String url, IptvSource source) async {
    final res = await _dio.get<String>(
      url,
      options: Options(
        responseType: ResponseType.plain,
        headers: source.headers,
      ),
    );
    final body = res.data;
    if (body == null || body.isEmpty) {
      throw StateError('空播放列表');
    }
    final playlist = parseM3u(
      body,
      keyByName: source.keyByName,
      sourceId: source.id,
      headers: source.headers,
    );
    if (playlist.channels.length < source.minChannels) {
      throw StateError('频道过少(${playlist.channels.length})');
    }
    return playlist;
  }

  /// Chinese community lists: localise group, infer missing group, drop junk.
  IptvPlaylist _finalizeGeneric(IptvPlaylist playlist) {
    final out = <IptvChannel>[];
    for (final c in playlist.channels) {
      var group = localizeIptvGroup(c.group);
      if (group == '更新时间') continue; // vbskycn notice pseudo-channel
      group = inferGroupFromName(c.name, group);
      out.add(c.copyWith(group: group));
    }
    out.sort((a, b) {
      final g = compareIptvGroups(a.group, b.group);
      if (g != 0) return g;
      return compareChannelNames(a.name, b.name);
    });
    return IptvPlaylist(channels: out);
  }

  Future<Map<String, IptvChannelMeta>> _loadChannelMeta({
    required bool forceRefresh,
  }) async {
    final prefs = await _ensurePrefs();
    if (!forceRefresh) {
      final cached = _readMetaCache(prefs);
      if (cached != null && cached.isNotEmpty) return cached;
    }

    try {
      final fresh = await _fetchChannelsApi();
      await _writeMetaCache(prefs, fresh);
      return fresh;
    } catch (_) {
      final cached = _readMetaCache(prefs, ignoreTtl: true);
      if (cached != null && cached.isNotEmpty) return cached;
      rethrow;
    }
  }

  Map<String, IptvChannelMeta>? _readMetaCache(
    SharedPreferences prefs, {
    bool ignoreTtl = false,
  }) {
    final raw = prefs.getString(_metaCacheKey);
    if (raw == null || raw.isEmpty) return null;
    if (!ignoreTtl) {
      final at = prefs.getInt(_metaCacheAtKey) ?? 0;
      final age = DateTime.now().millisecondsSinceEpoch - at;
      if (at <= 0 || age > _metaCacheTtl.inMilliseconds) return null;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final out = <String, IptvChannelMeta>{};
      decoded.forEach((key, value) {
        if (key is! String || value is! Map) return;
        final alt = value['a'];
        final cats = value['c'];
        out[key] = IptvChannelMeta(
          id: key,
          name: value['n'] is String ? value['n'] as String : null,
          altNames: alt is List
              ? alt.whereType<String>().toList(growable: false)
              : const [],
          categories: cats is List
              ? cats.whereType<String>().toList(growable: false)
              : const [],
        );
      });
      return out;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeMetaCache(
    SharedPreferences prefs,
    Map<String, IptvChannelMeta> meta,
  ) async {
    final compact = <String, Object?>{};
    for (final e in meta.entries) {
      compact[e.key] = {
        if (e.value.name != null) 'n': e.value.name,
        if (e.value.altNames.isNotEmpty) 'a': e.value.altNames,
        if (e.value.categories.isNotEmpty) 'c': e.value.categories,
      };
    }
    await prefs.setString(_metaCacheKey, jsonEncode(compact));
    await prefs.setInt(
      _metaCacheAtKey,
      DateTime.now().millisecondsSinceEpoch,
    );
  }

  Future<Map<String, IptvChannelMeta>> _fetchChannelsApi() async {
    final res = await _dio.get<List<dynamic>>(
      kIptvChannelsApiUrl,
      options: Options(responseType: ResponseType.json),
    );
    final list = res.data;
    if (list == null) throw StateError('频道元数据为空');

    final out = <String, IptvChannelMeta>{};
    for (final item in list) {
      if (item is! Map) continue;
      final id = item['id'];
      if (id is! String || id.isEmpty) continue;
      final country = item['country'];
      final altRaw = item['alt_names'];
      final catRaw = item['categories'];
      final altNames = altRaw is List
          ? altRaw.whereType<String>().toList(growable: false)
          : const <String>[];
      final categories = catRaw is List
          ? catRaw.whereType<String>().toList(growable: false)
          : const <String>[];
      final hasZh = altNames.any((a) => RegExp(r'[\u3400-\u9fff]').hasMatch(a));
      if (country != 'CN' && !hasZh) continue;

      out[id] = IptvChannelMeta(
        id: id,
        name: item['name'] is String ? item['name'] as String : null,
        altNames: altNames,
        categories: categories,
      );
    }
    if (out.isEmpty) throw StateError('未解析到频道元数据');
    return out;
  }

  IptvPlaylist _enrichPlaylist(
    IptvPlaylist playlist,
    Map<String, IptvChannelMeta> meta,
  ) {
    final enriched = playlist.channels.map((c) {
      final m = meta[c.id];
      final name = pickDisplayName(
        m3uName: c.name,
        altNames: m?.altNames,
        apiName: m?.name,
      );
      var group = localizeIptvGroup(c.group);
      if ((group == '其他' || c.group == 'Undefined') &&
          m != null &&
          m.categories.isNotEmpty) {
        group = localizeIptvGroup(m.categories.first);
      }
      return c.copyWith(name: name, group: group);
    }).toList()
      ..sort((a, b) {
        final g = compareIptvGroups(a.group, b.group);
        if (g != 0) return g;
        return a.name.compareTo(b.name);
      });

    return IptvPlaylist(channels: enriched);
  }

  Future<String?> loadLastChannelId() async {
    final prefs = await _ensurePrefs();
    return prefs.getString(_lastChannelKey);
  }

  Future<void> saveLastChannel(String channelId) async {
    final prefs = await _ensurePrefs();
    await prefs.setString(_lastChannelKey, channelId);
  }

  static const _recentKey = 'meimei_iptv_recent_v1';
  static const _favoriteKey = 'meimei_iptv_favorite_v1';
  static const _aspectKey = 'meimei_live_aspect';

  /// Recently watched channel ids, newest first.
  Future<List<String>> loadRecentIds() async {
    final prefs = await _ensurePrefs();
    return prefs.getStringList(_recentKey) ?? const <String>[];
  }

  Future<void> saveRecentIds(List<String> ids) async {
    final prefs = await _ensurePrefs();
    await prefs.setStringList(_recentKey, ids);
  }

  /// Favourite channel ids, in the order they were added.
  Future<List<String>> loadFavoriteIds() async {
    final prefs = await _ensurePrefs();
    return prefs.getStringList(_favoriteKey) ?? const <String>[];
  }

  Future<void> saveFavoriteIds(List<String> ids) async {
    final prefs = await _ensurePrefs();
    await prefs.setStringList(_favoriteKey, ids);
  }

  Future<String?> loadAspectMode() async {
    final prefs = await _ensurePrefs();
    return prefs.getString(_aspectKey);
  }

  Future<void> saveAspectMode(String name) async {
    final prefs = await _ensurePrefs();
    await prefs.setString(_aspectKey, name);
  }
}
