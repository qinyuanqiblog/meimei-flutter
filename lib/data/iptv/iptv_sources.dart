/// Switchable live-TV playlist sources, ordered best → worst (static prior).
///
/// Ranking basis: update frequency, built-in validation, mainland reachability,
/// channel coverage. Order in [kIptvSources] is the default priority used for
/// auto-fallback when the chosen source fails to load.
class IptvSource {
  const IptvSource({
    required this.id,
    required this.name,
    required this.description,
    required this.urls,
    this.headers,
    this.minChannels = 10,
    this.useIptvOrgMeta = false,
    this.keyByName = true,
  });

  final String id;
  final String name;
  final String description;

  /// Mirrors tried in order (main → proxy → raw).
  final List<String> urls;

  /// Sent for both playlist download and stream playback.
  final Map<String, String>? headers;

  /// Fewer parsed channels than this → treat the source as broken.
  final int minChannels;

  /// Only iptv-org: enrich with channels.json (Chinese names / categories).
  final bool useIptvOrgMeta;

  /// Merge duplicate channels by normalised name (tvg-id is unreliable for
  /// Chinese sources: numeric / missing).
  final bool keyByName;
}

const kIptvSources = <IptvSource>[
  IptvSource(
    id: 'best-fan',
    name: 'best-fan',
    description: '每日检测 · 央视/卫视每台 6~15 条线路,自动切线最稳',
    urls: [
      'https://gh-proxy.com/raw.githubusercontent.com/best-fan/iptv-sources/main/cn_all.m3u8',
      'https://raw.githubusercontent.com/best-fan/iptv-sources/main/cn_all.m3u8',
    ],
  ),
  IptvSource(
    id: 'vbskycn',
    name: 'vbskycn',
    description: '6 小时更新 · 服务器扫描 · 频道最全(地方台/电影) · 多为单线路',
    urls: [
      'https://live.zbds.top/tv/iptv4.m3u',
      'https://gh-proxy.com/raw.githubusercontent.com/vbskycn/iptv/refs/heads/master/tv/iptv4.m3u',
      'https://raw.githubusercontent.com/vbskycn/iptv/master/tv/iptv4.m3u',
    ],
  ),
  IptvSource(
    id: 'collect-iptv',
    name: 'Collect-IPTV',
    description: '4 小时更新 · 去重择优 · 频道多(检测在海外,国内可能偏慢)',
    urls: [
      'https://gh-proxy.com/raw.githubusercontent.com/zilong7728/Collect-IPTV/main/best_sorted.m3u',
      'https://raw.githubusercontent.com/zilong7728/Collect-IPTV/main/best_sorted.m3u',
    ],
  ),
  IptvSource(
    id: 'dailyiptv-a',
    name: 'DailyIPTV · A 级',
    description: '官方 CDN 来源 · 数量少但可靠,适合兜底',
    minChannels: 5,
    urls: [
      'https://gh-proxy.com/raw.githubusercontent.com/mymsnn/DailyIPTV/main/outputs/tier_a.m3u',
      'https://raw.githubusercontent.com/mymsnn/DailyIPTV/main/outputs/tier_a.m3u',
    ],
  ),
  IptvSource(
    id: 'peterhchina',
    name: 'peterHchina',
    description: '央视/卫视/地方/影视 · 需特定 UA · 更新不定',
    headers: {'User-Agent': 'okHttp/Mursor-1.4.0.0'},
    urls: [
      'https://peterhchina.github.io/iptv/CNTV-V4.m3u',
      'https://gh-proxy.com/raw.githubusercontent.com/peterHchina/iptv/main/CNTV-V4.m3u',
    ],
  ),
  IptvSource(
    id: 'iptv-org',
    name: 'iptv-org',
    description: '合法公开流 · 带中文元数据 · 国内频道少、部分地域限制',
    useIptvOrgMeta: true,
    keyByName: false,
    minChannels: 5,
    urls: [
      'https://iptv-org.github.io/iptv/countries/cn.m3u',
      'https://raw.githubusercontent.com/iptv-org/iptv/master/streams/cn.m3u',
    ],
  ),
];

IptvSource iptvSourceById(String? id) {
  for (final s in kIptvSources) {
    if (s.id == id) return s;
  }
  return kIptvSources.first;
}
