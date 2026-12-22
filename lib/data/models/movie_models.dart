class Category {
  const Category({required this.id, required this.name, this.children});

  final String id;
  final String name;
  final List<Category>? children;

  factory Category.fromJson(Map<String, dynamic> json) => Category(
        id: '${json['id']}',
        name: '${json['name'] ?? ''}',
        children: (json['children'] as List?)
            ?.whereType<Map>()
            .map((e) => Category.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

class Person {
  const Person({required this.id, required this.name, this.avatarUrl});

  final String id;
  final String name;
  final String? avatarUrl;

  factory Person.fromJson(Map<String, dynamic> json) => Person(
        id: '${json['id']}',
        name: '${json['name'] ?? ''}',
        avatarUrl: json['avatarUrl'] as String?,
      );
}

class Movie {
  const Movie({
    required this.id,
    required this.title,
    this.subTitle,
    this.originalTitle,
    this.description,
    this.blurb,
    this.posterUrl,
    this.backdropUrl,
    this.trailerUrl,
    this.area,
    this.language,
    this.releaseDate,
    this.isEnd = false,
    this.totalEpisodes,
    this.latestEpisode,
    this.bestSourceId,
    this.durationMinutes,
    this.rating,
    this.ratingCount,
    this.doubanScore,
    this.doubanId,
    this.remarks,
    this.categories = const [],
    this.director = const [],
    this.actors = const [],
    this.rank,
  });

  final String id;
  final String title;
  final String? subTitle;
  final String? originalTitle;
  final String? description;
  final String? blurb;
  final String? posterUrl;
  final String? backdropUrl;
  final String? trailerUrl;
  final String? area;
  final String? language;
  final String? releaseDate;
  final bool isEnd;
  final int? totalEpisodes;
  final int? latestEpisode;
  final String? bestSourceId;
  final int? durationMinutes;
  final double? rating;
  final int? ratingCount;
  final double? doubanScore;
  final String? doubanId;
  final String? remarks;
  final List<Category> categories;
  final List<Person> director;
  final List<Person> actors;
  final int? rank;

  String? get coverUrl => posterUrl ?? backdropUrl;

  String get year => releaseDate?.length != null && releaseDate!.length >= 4
      ? releaseDate!.substring(0, 4)
      : '';

  double? get displayScore => rating ?? doubanScore;

  factory Movie.fromJson(Map<String, dynamic> json) {
    double? asDouble(dynamic v) {
      if (v == null) return null;
      if (v is num) return v.toDouble();
      return double.tryParse('$v');
    }

    int? asInt(dynamic v) {
      if (v == null) return null;
      if (v is num) return v.toInt();
      return int.tryParse('$v');
    }

    List<T> listOf<T>(
      dynamic raw,
      T Function(Map<String, dynamic>) map,
    ) {
      if (raw is! List) return const [];
      return raw
          .whereType<Map>()
          .map((e) => map(Map<String, dynamic>.from(e)))
          .toList();
    }

    return Movie(
      id: '${json['id']}',
      title: '${json['title'] ?? ''}',
      subTitle: json['subTitle'] as String?,
      originalTitle: json['originalTitle'] as String?,
      description: json['description'] as String?,
      blurb: json['blurb'] as String?,
      posterUrl: json['posterUrl'] as String?,
      backdropUrl: json['backdropUrl'] as String?,
      trailerUrl: json['trailerUrl'] as String?,
      area: json['area'] as String?,
      language: json['language'] as String?,
      releaseDate: json['releaseDate'] as String?,
      isEnd: json['isEnd'] == true,
      totalEpisodes: asInt(json['totalEpisodes']),
      latestEpisode: asInt(json['latestEpisode']),
      bestSourceId: json['bestSourceId']?.toString(),
      durationMinutes: asInt(json['durationMinutes']),
      rating: asDouble(json['rating']),
      ratingCount: asInt(json['ratingCount']),
      doubanScore: asDouble(json['doubanScore']),
      doubanId: json['doubanId']?.toString(),
      remarks: json['remarks'] as String?,
      categories: listOf(json['categories'], Category.fromJson),
      director: listOf(json['director'], Person.fromJson),
      actors: listOf(json['actors'], Person.fromJson),
      rank: asInt(json['rank']),
    );
  }
}

class PlaySource {
  const PlaySource({
    required this.id,
    required this.name,
    required this.episodeCount,
    this.siteName,
    this.siteId,
    this.siteKey,
    this.displayName,
    this.quality,
    this.subtitle,
  });

  final String id;
  final String name;
  final int episodeCount;
  final String? siteName;
  final int? siteId;
  final String? siteKey;
  final String? displayName;
  final String? quality;
  final String? subtitle;

  String get label => displayName ?? siteName ?? name;

  factory PlaySource.fromJson(Map<String, dynamic> json) => PlaySource(
        id: '${json['id']}',
        name: '${json['name'] ?? ''}',
        episodeCount: (json['episodeCount'] as num?)?.toInt() ?? 0,
        siteName: json['siteName'] as String?,
        siteId: (json['siteId'] as num?)?.toInt(),
        siteKey: json['siteKey'] as String?,
        displayName: json['displayName'] as String?,
        quality: json['quality'] as String?,
        subtitle: json['subtitle'] as String?,
      );
}

class ColumnCard {
  const ColumnCard({
    required this.id,
    required this.name,
    required this.source,
    required this.episodeCount,
    this.subtitle,
    this.coverUrl,
    this.kind,
    this.kindLabel,
    this.previewTitles = const [],
  });

  final String id;
  final String name;
  final String source;
  final int episodeCount;
  final String? subtitle;
  final String? coverUrl;
  final String? kind;
  final String? kindLabel;
  final List<String> previewTitles;

  factory ColumnCard.fromJson(Map<String, dynamic> json) => ColumnCard(
        id: '${json['id']}',
        name: '${json['name'] ?? ''}',
        source: '${json['source'] ?? ''}',
        episodeCount: (json['episodeCount'] as num?)?.toInt() ?? 0,
        subtitle: json['subtitle'] as String?,
        coverUrl: json['coverUrl'] as String?,
        kind: json['kind'] as String?,
        kindLabel: json['kindLabel'] as String?,
        previewTitles: (json['previewTitles'] as List?)
                ?.map((e) => '$e')
                .toList() ??
            const [],
      );
}

class ColumnDetail {
  const ColumnDetail({
    required this.id,
    required this.name,
    required this.source,
    required this.episodeCount,
    required this.total,
    required this.list,
    this.subtitle,
    this.coverUrl,
    this.kind,
    this.kindLabel,
  });

  final String id;
  final String name;
  final String source;
  final int episodeCount;
  final int total;
  final List<Movie> list;
  final String? subtitle;
  final String? coverUrl;
  final String? kind;
  final String? kindLabel;

  factory ColumnDetail.fromJson(Map<String, dynamic> json) => ColumnDetail(
        id: '${json['id']}',
        name: '${json['name'] ?? ''}',
        source: '${json['source'] ?? ''}',
        episodeCount: (json['episodeCount'] as num?)?.toInt() ?? 0,
        total: (json['total'] as num?)?.toInt() ?? 0,
        list: (json['list'] as List?)
                ?.whereType<Map>()
                .map((e) => Movie.fromJson(Map<String, dynamic>.from(e)))
                .toList() ??
            const [],
        subtitle: json['subtitle'] as String?,
        coverUrl: json['coverUrl'] as String?,
        kind: json['kind'] as String?,
        kindLabel: json['kindLabel'] as String?,
      );
}

class ColumnListResponse {
  const ColumnListResponse({
    required this.total,
    required this.list,
    this.kinds = const [],
  });

  final int total;
  final List<ColumnCard> list;
  final List<String> kinds;

  factory ColumnListResponse.fromJson(Map<String, dynamic> json) =>
      ColumnListResponse(
        total: (json['total'] as num?)?.toInt() ?? 0,
        list: (json['list'] as List?)
                ?.whereType<Map>()
                .map((e) => ColumnCard.fromJson(Map<String, dynamic>.from(e)))
                .toList() ??
            const [],
        kinds: (json['kinds'] as List?)?.map((e) => '$e').toList() ?? const [],
      );
}

class PlayResult {
  const PlayResult({
    required this.success,
    this.playUrl,
    this.episodeName,
    this.episodeNumber,
    this.nextEpisode,
    this.prevEpisode,
  });

  final bool success;
  final String? playUrl;
  final String? episodeName;
  final int? episodeNumber;
  final int? nextEpisode;
  final int? prevEpisode;

  factory PlayResult.fromJson(Map<String, dynamic> json) => PlayResult(
        success: json['success'] == true,
        playUrl: json['playUrl'] as String?,
        episodeName: json['episodeName'] as String?,
        episodeNumber: (json['episodeNumber'] as num?)?.toInt(),
        nextEpisode: (json['nextEpisode'] as num?)?.toInt(),
        prevEpisode: (json['prevEpisode'] as num?)?.toInt(),
      );
}

class MovieListResponse {
  const MovieListResponse({required this.total, required this.list});

  final int total;
  final List<Movie> list;

  factory MovieListResponse.fromJson(Map<String, dynamic> json) =>
      MovieListResponse(
        total: (json['total'] as num?)?.toInt() ?? 0,
        list: (json['list'] as List?)
                ?.whereType<Map>()
                .map((e) => Movie.fromJson(Map<String, dynamic>.from(e)))
                .toList() ??
            const [],
      );
}

class HomeRecommendResponse {
  const HomeRecommendResponse({
    this.banners = const [],
    this.hot = const [],
    this.recommend = const [],
    this.anime = const [],
  });

  final List<Movie> banners;
  final List<Movie> hot;
  final List<Movie> recommend;
  final List<Movie> anime;

  factory HomeRecommendResponse.fromJson(Map<String, dynamic> json) {
    List<Movie> movies(dynamic raw) =>
        (raw as List?)
            ?.whereType<Map>()
            .map((e) => Movie.fromJson(Map<String, dynamic>.from(e)))
            .toList() ??
        const [];
    return HomeRecommendResponse(
      banners: movies(json['banners']),
      hot: movies(json['hot']),
      recommend: movies(json['recommend']),
      anime: movies(json['anime']),
    );
  }
}

class WatchListItem extends Movie {
  WatchListItem({
    required super.id,
    required super.title,
    required this.progressSeconds,
    required this.updatedAt,
    this.episodeName,
    super.subTitle,
    super.posterUrl,
    super.backdropUrl,
    super.durationMinutes,
    super.categories,
    super.rating,
    super.doubanScore,
    super.latestEpisode,
    super.remarks,
  });

  final int progressSeconds;
  final int updatedAt;
  final String? episodeName;

  factory WatchListItem.fromJson(Map<String, dynamic> json) {
    final base = Movie.fromJson(json);
    return WatchListItem(
      id: base.id,
      title: base.title,
      progressSeconds: (json['progressSeconds'] as num?)?.toInt() ?? 0,
      updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
      episodeName: json['episodeName'] as String?,
      subTitle: base.subTitle,
      posterUrl: base.posterUrl,
      backdropUrl: base.backdropUrl,
      durationMinutes: base.durationMinutes,
      categories: base.categories,
      rating: base.rating,
      doubanScore: base.doubanScore,
      latestEpisode: base.latestEpisode,
      remarks: base.remarks,
    );
  }
}

typedef RankingType = String; // film | tv | anime | variety
typedef RankingKind = String; // hot | rating | new | update
