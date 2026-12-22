import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/adaptive/adaptive_scope.dart';
import '../../data/models/movie_models.dart';
import '../../data/movie_api.dart';
import '../../widgets/async_body.dart';
import '../../widgets/movie_card.dart';

class TopicDetailPage extends StatefulWidget {
  const TopicDetailPage({
    super.key,
    required this.columnId,
    required this.onOpenMovie,
  });

  final String columnId;
  final ValueChanged<String> onOpenMovie;

  @override
  State<TopicDetailPage> createState() => _TopicDetailPageState();
}

class _TopicDetailPageState extends State<TopicDetailPage> {
  bool _loading = true;
  String? _error;
  ColumnDetail? _detail;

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
      final detail = await context.read<MovieApi>().getColumnDetail(widget.columnId);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
        if (detail == null) _error = '栏目不存在';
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
    final cols = AdaptiveScope.of(context).movieGridColumns;
    final detail = _detail;
    return Scaffold(
      appBar: AppBar(title: Text(detail?.name ?? '专栏')),
      body: AsyncBody(
        loading: _loading,
        error: _error,
        isEmpty: detail == null || detail.list.isEmpty,
        onRetry: _load,
        child: detail == null
            ? const SizedBox.shrink()
            : GridView.builder(
                padding: const EdgeInsets.all(12),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 10,
                  childAspectRatio: 0.55,
                ),
                itemCount: detail.list.length,
                itemBuilder: (context, i) {
                  final m = detail.list[i];
                  return MovieCard(
                    movie: m,
                    onTap: () => widget.onOpenMovie(m.id),
                  );
                },
              ),
      ),
    );
  }
}
