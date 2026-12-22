import 'iptv_localize.dart';
import 'iptv_models.dart';
import 'iptv_sources.dart';

/// A parsed playlist together with the source it came from.
class SourcePlaylist {
  const SourcePlaylist(this.source, this.playlist);

  final IptvSource source;
  final IptvPlaylist playlist;
}

const kMaxLinesPerChannel = 15;

/// Merge every source's playlist into ONE catalog.
///
/// Channels are joined by normalised name; each channel's line pool is the
/// union of that channel's lines across all sources (deduped by URL, earlier =
/// higher-priority source first). The user sees the union of channels; which
/// source a line came from is an implementation detail.
IptvPlaylist mergeSourcePlaylists(List<SourcePlaylist> parts) {
  // Highest-priority source first (order in kIptvSources).
  final ordered = [...parts]
    ..sort((a, b) => _priority(a.source).compareTo(_priority(b.source)));

  final entries = <String, _Entry>{};
  for (final part in ordered) {
    for (final c in part.playlist.channels) {
      if (isJunkChannelName(c.name)) continue;
      final key = normalizeChannelNameKey(c.name);
      final e = entries.putIfAbsent(key, () => _Entry(key, c.name));
      if (e.group == '其他' && c.group != '其他') e.group = c.group;
      e.logo ??= (c.logoUrl == null || c.logoUrl!.isEmpty) ? null : c.logoUrl;
      for (final line in c.lines) {
        if (e.lines.length >= kMaxLinesPerChannel) break;
        if (e.seen.add(line.url)) e.lines.add(line);
      }
    }
  }

  final channels =
      <IptvChannel>[
        for (final e in entries.values)
          if (e.lines.isNotEmpty)
            IptvChannel(
              id: e.key,
              name: prettyChannelName(e.key, e.name),
              lines: e.lines,
              logoUrl: e.logo,
              group: inferGroupFromName(e.name, e.group),
            ),
      ]..sort((a, b) {
        final g = compareIptvGroups(a.group, b.group);
        if (g != 0) return g;
        return compareChannelNames(a.name, b.name);
      });
  return IptvPlaylist(channels: channels);
}

int _priority(IptvSource s) {
  final i = kIptvSources.indexWhere((x) => x.id == s.id);
  return i < 0 ? 999 : i;
}

class _Entry {
  _Entry(this.key, this.name);

  final String key;
  final String name;
  String group = '其他';
  String? logo;
  final List<IptvLine> lines = [];
  final Set<String> seen = {};
}

const _cctvLabels = <String, String>{
  '1': '综合',
  '2': '财经',
  '3': '综艺',
  '4': '中文国际',
  '5': '体育',
  '5+': '体育赛事',
  '6': '电影',
  '7': '国防军事',
  '8': '电视剧',
  '9': '纪录',
  '10': '科教',
  '11': '戏曲',
  '12': '社会与法',
  '13': '新闻',
  '14': '少儿',
  '15': '音乐',
  '16': '奥林匹克',
  '17': '农业农村',
};

/// `cctv1` → `CCTV-1 综合`; other channels keep their source name.
String prettyChannelName(String key, String rawName) {
  final m = RegExp(r'^cctv(\d{1,2}\+?)$').firstMatch(key);
  if (m != null) {
    final n = m.group(1)!;
    final label = _cctvLabels[n];
    return label == null ? 'CCTV-$n' : 'CCTV-$n $label';
  }
  return rawName;
}

/// CCTV-1 < CCTV-2 < … < CCTV-10 (numeric), then everything else by name.
int compareChannelNames(String a, String b) {
  final ma = RegExp(r'^cctv-?(\d+)', caseSensitive: false).firstMatch(a);
  final mb = RegExp(r'^cctv-?(\d+)', caseSensitive: false).firstMatch(b);
  if (ma != null && mb != null) {
    final na = int.parse(ma.group(1)!);
    final nb = int.parse(mb.group(1)!);
    if (na != nb) return na.compareTo(nb);
  } else if (ma != null) {
    return -1;
  } else if (mb != null) {
    return 1;
  }
  return a.compareTo(b);
}
