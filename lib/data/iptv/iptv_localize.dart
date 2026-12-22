/// Strip stream quality suffix from iptv-org tvg-id (`CCTV1.cn@HD` → `CCTV1.cn`).
String normalizeIptvChannelId(String? tvgId, String fallbackName) {
  final raw = (tvgId ?? '').trim();
  if (raw.isNotEmpty) {
    final at = raw.indexOf('@');
    return at > 0 ? raw.substring(0, at) : raw;
  }
  return fallbackName.trim().toLowerCase();
}

/// Prefer a Chinese alt name from iptv-org `channels.json`.
String pickDisplayName({
  required String m3uName,
  List<String>? altNames,
  String? apiName,
}) {
  if (altNames != null) {
    for (final a in altNames) {
      final t = a.trim();
      if (t.isEmpty) continue;
      if (_hasCjk(t)) return t;
    }
    for (final a in altNames) {
      final t = a.trim();
      if (t.isNotEmpty) return t;
    }
  }
  final api = apiName?.trim();
  if (api != null && api.isNotEmpty && _hasCjk(api)) return api;
  return _cleanM3uName(m3uName);
}

bool _hasCjk(String s) => RegExp(r'[\u3400-\u9fff]').hasMatch(s);

/// Drop common iptv-org status tags; keep resolution when useful.
String _cleanM3uName(String name) {
  var n = name.trim();
  n = n.replaceAll(RegExp(r'\s*\[(?:Not 24/7|Geo-blocked)\]', caseSensitive: false), '');
  return n.trim().isEmpty ? name.trim() : n.trim();
}

const Map<String, String> kIptvGroupZh = {
  'auto': '汽车',
  'animation': '动画',
  'business': '财经',
  'classic': '经典',
  'comedy': '喜剧',
  'cooking': '美食',
  'culture': '文化',
  'documentary': '纪实',
  'education': '教育',
  'entertainment': '娱乐',
  'family': '家庭',
  'general': '综合',
  'interactive': '互动',
  'kids': '少儿',
  'legislative': '时政',
  'lifestyle': '生活',
  'movies': '电影',
  'music': '音乐',
  'news': '新闻',
  'outdoor': '户外',
  'public': '公共',
  'relax': '放松',
  'religious': '宗教',
  'series': '剧集',
  'science': '科技',
  'shop': '购物',
  'sports': '体育',
  'travel': '旅游',
  'weather': '天气',
  'woman': '女性',
  'xxx': '成人',
  'undefined': '其他',
  '其他': '其他',
  // Chinese-community playlists
  '央视': '央视',
  'cctv': '央视',
  '卫视': '卫视',
  '地方': '地方',
  '儿童': '少儿',
  '卡通': '少儿',
  '少儿': '少儿',
  '纪录': '纪实',
  '电影': '电影',
};

String localizeIptvGroup(String group) {
  // Drop leading emoji / symbols (e.g. "☘️四川频道").
  var key = group
      .trim()
      .replaceFirst(RegExp(r'^[^\u3400-\u9fffA-Za-z0-9]+'), '')
      .trim();
  if (key.isEmpty) return '其他';
  final byExact = kIptvGroupZh[key];
  if (byExact != null) return byExact;
  final byLower = kIptvGroupZh[key.toLowerCase()];
  if (byLower != null) return byLower;

  // Chinese playlists: "央视频道" / "浙江频道" / "卫视台" / "湖南台" → short form.
  if (_hasCjk(key)) {
    if (key.endsWith('频道') && key.length > 2) {
      key = key.substring(0, key.length - 2);
    } else if (key.endsWith('台') && key.length > 2 && key != '港澳台') {
      key = key.substring(0, key.length - 1);
    }
    final mapped = kIptvGroupZh[key];
    if (mapped != null) return mapped;
  }
  return key;
}

/// Channels that are notices / ads, not TV.
bool isJunkChannelName(String name) {
  final n = name.trim();
  return n == '支持作者' || n == '更新时间' || n.startsWith('更新时间');
}

// ── Channel classification ─────────────────────────────────────────────────
//
// Playlist group names are unreliable (a "湖南" group holding Hong Kong
// movies, a "纪实" group holding county stations…), so the NAME decides first;
// the playlist group is only a hint for what the name rules cannot place.

bool _any(String s, List<String> keys) {
  for (final k in keys) {
    if (s.contains(k)) return true;
  }
  return false;
}

bool _startsAny(String s, List<String> keys) {
  for (final k in keys) {
    if (s.startsWith(k)) return true;
  }
  return false;
}

const _cctvThemed = [
  '兵器科技', '风云剧场', '风云音乐', '风云足球', '女性时尚', '卫生健康',
  '世界地理', '怀旧剧场', '第一剧场', '文化精品', '电视指南', '央视台球',
];

const _hkTwMo = [
  'tvb', '翡翠', '明珠', '港台', '澳视', '澳门', '香港', '台湾',
  '东森', '三立', '八大', '纬来', '寰宇', '龙华', '大立', 'dali', 'rthk',
  'taiwan', 'viutv', 'now新闻', 'now news', 'now tv',
];
const _hkTwMoPrefix = [
  '凤凰', '民视', '台视', '华视', '中视', '年代', '无线', '有线', 'hoy', 'cti',
  'momo',
];

const _regionsCn = [
  '北京', '上海', '天津', '重庆', '河北', '山西', '辽宁', '吉林', '黑龙江',
  '江苏', '浙江', '安徽', '福建', '江西', '山东', '河南', '湖北', '湖南',
  '广东', '海南', '四川', '贵州', '云南', '陕西', '甘肃', '青海', '内蒙古',
  '广西', '西藏', '宁夏', '新疆', '兵团', '哈尔滨', '长春', '沈阳', '大连',
  '石家庄', '太原', '呼和浩特', '南京', '苏州', '无锡', '常州', '徐州',
  '南通', '扬州', '镇江', '杭州', '宁波', '温州', '绍兴', '嘉兴', '湖州',
  '金华', '台州', '丽水', '衢州', '舟山', '合肥', '福州', '厦门', '泉州',
  '南昌', '济南', '青岛', '烟台', '郑州', '洛阳', '武汉', '长沙', '广州',
  '深圳', '东莞', '佛山', '珠海', '南宁', '海口', '成都', '贵阳', '昆明',
  '西安', '兰州', '西宁', '银川', '乌鲁木齐', '拉萨', '邯郸', '邢台', '保定',
  '唐山', '秦皇岛', '承德', '张家口', '延边', '白山', '通化', '四平', '白城',
  '松原', '辽源', '七台河', '中国蓝', '长白',
];

const _regionsEn = [
  'beijing', 'shanghai', 'tianjin', 'chongqing', 'hebei', 'shanxi',
  'liaoning', 'jilin', 'heilongjiang', 'jiangsu', 'zhejiang', 'anhui',
  'fujian', 'jiangxi', 'shandong', 'henan', 'hubei', 'hunan', 'guangdong',
  'hainan', 'sichuan', 'guizhou', 'yunnan', 'shaanxi', 'gansu', 'qinghai',
  'xinjiang', 'xizang', 'ningxia', 'nei monggol', 'inner mongolia',
  'guangxi', 'guangzhou', 'shenzhen', 'xiamen', "xi'an", 'dunhuang',
  'yanbian', 'harbin', 'pingxiang', 'hebi', 'jiuquan', 'xuzhou', 'hezheng',
];

const _countries = [
  '美国', '英国', '日本', '韩国', '法国', '德国', '俄罗斯', '加拿大',
  '澳大利亚', '新加坡', '马来西亚', '泰国', '越南', '印度', '意大利',
  '西班牙', '巴西', '土耳其', '阿拉伯', 'voa', '英语', '日语', '韩语',
  '俄语', '法语', '西语', '阿语', '德语',
];

const _provincesEn = {
  'beijing', 'shanghai', 'tianjin', 'chongqing', 'hebei', 'shanxi',
  'liaoning', 'jilin', 'heilongjiang', 'jiangsu', 'zhejiang', 'anhui',
  'fujian', 'jiangxi', 'shandong', 'henan', 'hubei', 'hunan', 'guangdong',
  'hainan', 'sichuan', 'guizhou', 'yunnan', 'shaanxi', 'gansu', 'qinghai',
  'xinjiang', 'xizang', 'ningxia', 'guangxi',
};

final _englishProvinceTv = RegExp(r'^([a-z]+) tv(?: \d+)?$');
final _qualityTail = RegExp(r'(4k|8k|hd|超高清|高清)$', caseSensitive: false);

final _localSuffix = RegExp(
  r'^(.*?)(新闻综合|综合|公共|都市|生活娱乐|生活|民生|文旅|经济|农村|乡村|农业|资讯|新闻|政法|社会|科教|教科|休闲|法制|党建|三峡|娱乐)(频道|台)?$',
);
const _localSuffixWithoutPrefix = {
  '综合', '公共', '都市', '生活', '民生', '经济', '农村', '资讯',
};

/// Classify a channel into one of [kIptvGroupOrder] (never returns an
/// unknown group). [group] is the playlist's own (localized) group name.
String classifyChannel(String name, String group) {
  final raw = name.trim();
  final n = raw.toLowerCase();
  final cjk = _hasCjk(raw);

  // CCTV & its themed channels.
  if (n.startsWith('cctv') ||
      n.startsWith('cgtn') ||
      n.contains('央视') ||
      n.contains('中央新影') ||
      _any(raw, _cctvThemed)) {
    return '央视';
  }
  if (_any(raw, ['春晚', '晚会', '联欢', '跨年'])) return '春晚';
  if (_any(n, _hkTwMo) || _startsAny(n, _hkTwMoPrefix)) return '港澳台';
  if (raw.contains('卫视') || (!cjk && n.contains('satellite'))) return '卫视';

  // Provincial / city channels.
  if (cjk && _startsAny(raw, _regionsCn)) return '地方';
  if (!cjk) {
    // “Hunan TV (2160p)” is the provincial satellite channel.
    final plain = n.replaceAll(RegExp(r'\s*\(.*?\)'), '').trim();
    final tv = _englishProvinceTv.firstMatch(plain);
    if (tv != null && _provincesEn.contains(tv.group(1))) return '卫视';
    if (_startsAny(n, _regionsEn)) return '地方';
  }

  // Foreign.
  if (n.startsWith('rt ') || _any(n, _countries)) return '国际';

  if (!cjk) {
    if (_any(n, ['cartoon', 'kids', 'children', 'animation'])) return '少儿';
    return '国际';
  }

  // Themes by name.
  if (_any(raw, ['电影', '影院', '影厅', '院线', '影视', '美亚', '长影']) ||
      n.contains('chc')) {
    return '电影';
  }
  if (_any(raw, ['轮播', '剧场', '剧集', '港剧', '影剧', '电视剧', '连续剧', '合集', '武侠', '重温经典']) ||
      RegExp(r'第[一二三四五六七八九十]+部').hasMatch(raw)) {
    return '轮播';
  }
  if (_any(raw, ['体育', '足球', '篮球', '高尔夫', '网球', '赛事', '竞赛', '台球'])) {
    return '体育';
  }
  if (_any(raw, [
    '少儿', '卡通', '动漫', '动画', '儿童', '宝贝', '卡酷', '哆啦', '喜羊羊',
    '猫和老鼠', '灌篮高手', '海绵宝宝', '柯南', '七龙珠', '宝可梦', '小当家',
  ])) {
    return '少儿';
  }
  if (_any(raw, ['纪实', '纪录', '记录', '探索', '发现之旅', '地理'])) return '纪实';
  if (_any(raw, ['财经', '股票', '证券', '金融', '理财'])) return '财经';
  if (_any(n, ['音乐', 'mtv', '演唱会'])) return '音乐';
  if (_any(raw, ['教育', '教学', '课堂'])) return '教育';
  if (_any(raw, ['综艺', '戏曲', '梨园', '曲艺'])) return '综艺';
  if (_any(raw, ['购物', '气象', '天气', '旅游', '美食', '钓鱼', '车迷', '汽车', '时尚', '健康', '养生', '宠物', '家居', '特产', '生态', '环球', '熊猫'])) {
    return '生活';
  }

  // Local stations without a region name (“万荣综合”, “四平广播电视台”…).
  final m = _localSuffix.firstMatch(raw.replaceFirst(_qualityTail, ''));
  if (m != null) {
    final prefix = m.group(1) ?? '';
    final suffix = m.group(2) ?? '';
    if (prefix.isNotEmpty || _localSuffixWithoutPrefix.contains(suffix)) {
      return '地方';
    }
  }
  if (raw.endsWith('电视台') || RegExp(r'^.{1,6}(一套|二套|三套)$').hasMatch(raw)) {
    return '地方';
  }
  if (_any(raw, ['新闻', '资讯', '时政'])) return '新闻';

  // Trust the playlist's group only where it is reliable. A group that is
  // already one of our categories (classified by an earlier stage, or a
  // playlist that uses the same names) is kept, except “电影”, which
  // playlists use for any drama.
  if (group != '电影' && group != '轮播' && kIptvGroupOrder.contains(group)) {
    return group;
  }
  final g = group.toLowerCase();
  if (g.contains('体育') || g.contains('sport')) return '体育';
  if (g.contains('少儿') || g.contains('kids') || g.contains('animation')) return '少儿';
  if (g.contains('新闻') || g.contains('news')) return '新闻';
  if (g.contains('音乐') || g.contains('music')) return '音乐';
  if (g.contains('财经') || g.contains('business')) return '财经';
  if (g.contains('教育') || g.contains('education')) return '教育';
  if (g.contains('纪实') || g.contains('纪录')) return '地方'; // county stations
  if (g.contains('documentary')) return '纪实';
  if (raw.endsWith('频道')) return '地方';

  // Whatever is left are almost always TV-drama / series loop channels.
  return '轮播';
}

/// Final group for a channel (see [classifyChannel]).
String inferGroupFromName(String name, String group) =>
    classifyChannel(name, group);

/// Preferred order of the (fixed) categories.
const List<String> kIptvGroupOrder = [
  '央视',
  '卫视',
  '地方',
  '电影',
  '轮播',
  '春晚',
  '体育',
  '新闻',
  '少儿',
  '纪实',
  '综艺',
  '音乐',
  '财经',
  '教育',
  '生活',
  '港澳台',
  '国际',
];

int _groupRank(String g) {
  if (g == '其他') return 9999; // always last
  final i = kIptvGroupOrder.indexOf(g);
  return i < 0 ? 500 : i; // unknown (e.g. provinces) after known, before 其他
}

int compareIptvGroups(String a, String b) {
  final sa = _groupRank(a);
  final sb = _groupRank(b);
  if (sa != sb) return sa.compareTo(sb);
  return a.compareTo(b);
}

/// Stable merge key from a channel display name (for sources without tvg-id).
///
/// `CCTV-1 综合` / `CCTV1高清` / `cctv_1` → `cctv1`; `CCTV-5+` → `cctv5+`;
/// `CCTV-4K` stays distinct from `CCTV-4`.
String normalizeChannelNameKey(String name) {
  var n = name.toLowerCase().replaceAll(RegExp(r'[\s\-_·•]+'), '');
  final cctv = RegExp(r'^cctv(\d{1,2}\+?)(?![\dk])').firstMatch(n);
  if (cctv != null) return 'cctv${cctv.group(1)}';
  n = n.replaceAll(RegExp(r'(超高清|高清|标清|超清|hd|sd|fhd|uhd)$'), '');
  return n.isEmpty ? name.trim().toLowerCase() : n;
}
