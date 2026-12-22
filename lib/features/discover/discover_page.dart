import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/adaptive/adaptive_page.dart';
import '../../core/adaptive/adaptive_scope.dart';
import '../../data/models/movie_models.dart';
import '../../data/movie_api.dart';
import '../../widgets/async_body.dart';
import '../../widgets/movie_card.dart';

class DiscoverPage extends StatefulWidget {
  const DiscoverPage({super.key, required this.onOpenMovie});

  final ValueChanged<String> onOpenMovie;

  @override
  State<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends State<DiscoverPage> {
  String _type = 'film';
  String _sortBy = 'hot';
  String _area = '';
  bool _loading = true;
  String? _error;
  List<Movie> _list = [];

  static const _types = [
    ('film', '电影'),
    ('tv', '剧集'),
    ('anime', '动漫'),
    ('variety', '综艺'),
  ];
  static const _sorts = [
    ('hot', '热度'),
    ('rating', '评分'),
    ('update', '更新'),
    ('year', '年份'),
  ];
  static const _areas = ['', '大陆', '香港', '台湾', '美国', '韩国', '日本'];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await context.read<MovieApi>().getMovieList(
            page: 1,
            size: 36,
            type: _type,
            sortBy: _sortBy,
            area: _area.isEmpty ? null : _area,
          );
      if (!mounted) return;
      setState(() {
        _list = res.list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final metrics = AdaptiveScope.of(context);
    final cols = metrics.movieGridColumns;
    final pad = metrics.pagePadding;
    return Scaffold(
      appBar: AppBar(title: const Text('发现')),
      body: AdaptivePageFrame(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            SingleChildScrollView(
              scrollDirection: .horizontal,
              padding: EdgeInsets.symmetric(horizontal: pad, vertical: 8),
              child: Row(
                children: [
                  for (final t in _types)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(t.$2),
                        selected: _type == t.$1,
                        onSelected: (_) {
                          setState(() => _type = t.$1);
                          _load();
                        },
                      ),
                    ),
                ],
              ),
            ),
            SingleChildScrollView(
              scrollDirection: .horizontal,
              padding: EdgeInsets.fromLTRB(pad, 0, pad, 8),
              child: Row(
                children: [
                  for (final s in _sorts)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        label: Text(s.$2),
                        selected: _sortBy == s.$1,
                        onSelected: (_) {
                          setState(() => _sortBy = s.$1);
                          _load();
                        },
                      ),
                    ),
                  for (final a in _areas)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        label: Text(a.isEmpty ? '地区' : a),
                        selected: _area == a,
                        onSelected: (_) {
                          setState(() => _area = a);
                          _load();
                        },
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: AsyncBody(
                loading: _loading,
                error: _error,
                isEmpty: _list.isEmpty,
                onRetry: _load,
                child: GridView.builder(
                  padding: EdgeInsets.all(pad),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 10,
                    childAspectRatio: 0.55,
                  ),
                  itemCount: _list.length,
                  itemBuilder: (context, i) {
                    final m = _list[i];
                    return MovieCard(
                      movie: m,
                      onTap: () => widget.onOpenMovie(m.id),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
