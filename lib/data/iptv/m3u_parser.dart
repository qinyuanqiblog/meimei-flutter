import 'iptv_localize.dart';
import 'iptv_models.dart';

/// Minimal M3U / M3U8 playlist parser.
///
/// [keyByName]: merge duplicates by normalised channel name instead of
/// `tvg-id` (needed for Chinese community lists where tvg-id is numeric or
/// missing and the same channel appears many times with different lines).
///
/// [sourceId] / [headers] are stamped on every parsed [IptvLine].
IptvPlaylist parseM3u(
  String raw, {
  bool keyByName = false,
  String sourceId = '',
  Map<String, String>? headers,
}) {
  final lines = raw.split(RegExp(r'\r?\n'));
  final pending = <_Pending>[];
  _Pending? current;

  for (final rawLine in lines) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;

    if (line.startsWith('#EXTINF:')) {
      current = _parseExtInf(line);
      continue;
    }
    if (line.startsWith('#')) continue;
    if (current == null) continue;

    final url = line;
    if (!(url.startsWith('http://') || url.startsWith('https://'))) {
      current = null;
      continue;
    }
    pending.add(
      _Pending(
        name: current.name,
        logoUrl: current.logoUrl,
        group: current.group,
        url: url,
        tvgId: current.tvgId,
        responseMs: current.responseMs,
      ),
    );
    current = null;
  }

  // Merge same base channel id (strip @SD/@HD) into multi-line entries.
  final map = <String, IptvChannel>{};
  for (final item in pending) {
    final key = keyByName
        ? normalizeChannelNameKey(item.name)
        : normalizeIptvChannelId(item.tvgId, item.name);
    final line = IptvLine(
      url: item.url,
      sourceId: sourceId,
      headers: headers,
      responseMs: item.responseMs,
    );
    final existing = map[key];
    if (existing == null) {
      map[key] = IptvChannel(
        id: key,
        name: item.name,
        lines: [line],
        logoUrl: item.logoUrl,
        group: item.group,
      );
    } else if (!existing.lines.any((l) => l.url == item.url)) {
      map[key] = IptvChannel(
        id: existing.id,
        name: existing.name,
        lines: [...existing.lines, line],
        logoUrl: existing.logoUrl ?? item.logoUrl,
        group: existing.group.isEmpty || existing.group == 'Undefined'
            ? item.group
            : existing.group,
      );
    }
  }

  // Playlist-published latency (best-fan): fastest line first.
  final channels = map.values.map((c) {
    if (!c.lines.any((l) => l.responseMs != null)) return c;
    final sorted = [...c.lines]..sort(
        (a, b) => (a.responseMs ?? 1 << 30).compareTo(b.responseMs ?? 1 << 30),
      );
    return c.copyWith(lines: sorted);
  }).toList()
    ..sort((a, b) {
      final g = compareIptvGroups(
        localizeIptvGroup(a.group),
        localizeIptvGroup(b.group),
      );
      if (g != 0) return g;
      return a.name.compareTo(b.name);
    });
  return IptvPlaylist(channels: channels);
}

class _Pending {
  _Pending({
    required this.name,
    required this.url,
    required this.group,
    this.logoUrl,
    this.tvgId,
    this.responseMs,
  });

  final String name;
  final String url;
  final String group;
  final String? logoUrl;
  final String? tvgId;
  final int? responseMs;
}

_Pending _parseExtInf(String line) {
  // #EXTINF:-1 tvg-id="x" tvg-logo="y" group-title="z",Display Name
  String name = '未命名频道';
  final comma = line.lastIndexOf(',');
  if (comma >= 0 && comma < line.length - 1) {
    name = line.substring(comma + 1).trim();
    // Some lists append metadata: "浙江经济 # Tier:A Score:10".
    name = name.replaceFirst(RegExp(r'\s+#.*$'), '').trim();
  }
  final attrs = line.substring(0, comma >= 0 ? comma : line.length);
  final rt = _attr(attrs, 'response-time');
  return _Pending(
    name: name.isEmpty ? '未命名频道' : name,
    url: '',
    group: _attr(attrs, 'group-title') ?? 'Undefined',
    logoUrl: _attr(attrs, 'tvg-logo'),
    tvgId: _attr(attrs, 'tvg-id'),
    responseMs: rt == null
        ? null
        : int.tryParse(RegExp(r'\d+').firstMatch(rt)?.group(0) ?? ''),
  );
}

String? _attr(String source, String key) {
  final re = RegExp('$key="([^"]*)"', caseSensitive: false);
  final m = re.firstMatch(source);
  final v = m?.group(1)?.trim();
  if (v == null || v.isEmpty) return null;
  return v;
}
