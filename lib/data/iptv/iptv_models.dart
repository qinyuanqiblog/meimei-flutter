import 'iptv_localize.dart';

/// One playable stream URL of a channel, tagged with where it came from.
class IptvLine {
  const IptvLine({
    required this.url,
    required this.sourceId,
    this.headers,
    this.responseMs,
  });

  final String url;

  /// Id of the [IptvSource] that provided it.
  final String sourceId;

  /// HTTP headers required for this stream (e.g. special User-Agent).
  final Map<String, String>? headers;

  /// Latency published by the playlist (best-fan `response-time`), if any.
  final int? responseMs;
}

class IptvChannel {
  const IptvChannel({
    required this.id,
    required this.name,
    required this.lines,
    this.logoUrl,
    this.group = '其他',
  });

  final String id;
  final String name;
  final List<IptvLine> lines;
  final String? logoUrl;
  final String group;

  List<String> get urls => lines.map((l) => l.url).toList(growable: false);

  String get primaryUrl => lines.first.url;

  IptvChannel copyWith({
    String? id,
    String? name,
    List<IptvLine>? lines,
    String? logoUrl,
    String? group,
  }) {
    return IptvChannel(
      id: id ?? this.id,
      name: name ?? this.name,
      lines: lines ?? this.lines,
      logoUrl: logoUrl ?? this.logoUrl,
      group: group ?? this.group,
    );
  }
}

class IptvPlaylist {
  const IptvPlaylist({required this.channels});

  final List<IptvChannel> channels;

  List<String> get groups {
    final seen = <String>{};
    final out = <String>[];
    for (final c in channels) {
      if (seen.add(c.group)) out.add(c.group);
    }
    out.sort(compareIptvGroups);
    return out;
  }

  /// Group → channels (groups sorted).
  Map<String, List<IptvChannel>> get channelsByGroup {
    final map = <String, List<IptvChannel>>{};
    for (final c in channels) {
      (map[c.group] ??= <IptvChannel>[]).add(c);
    }
    final keys = map.keys.toList()..sort(compareIptvGroups);
    return {for (final k in keys) k: map[k]!};
  }
}

class IptvChannelMeta {
  const IptvChannelMeta({
    required this.id,
    this.name,
    this.altNames = const [],
    this.categories = const [],
  });

  final String id;
  final String? name;
  final List<String> altNames;
  final List<String> categories;
}
