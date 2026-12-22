import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme/meimei_colors.dart';
import '../../data/models/movie_models.dart';
import '../../data/movie_api.dart';
import '../../widgets/async_body.dart';
import '../../widgets/poster_image.dart';

class TopicListPage extends StatefulWidget {
  const TopicListPage({super.key, required this.onOpenTopic});

  final ValueChanged<String> onOpenTopic;

  @override
  State<TopicListPage> createState() => _TopicListPageState();
}

class _TopicListPageState extends State<TopicListPage> {
  bool _loading = true;
  String? _error;
  String? _kind;
  List<String> _kinds = [];
  List<ColumnCard> _list = [];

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
      final res = await context.read<MovieApi>().getColumnList(
            kind: _kind,
            page: 1,
            size: 40,
          );
      if (!mounted) return;
      setState(() {
        _list = res.list;
        _kinds = res.kinds;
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
    return Scaffold(
      appBar: AppBar(title: const Text('经典栏目')),
      body: Column(
        children: [
          if (_kinds.isNotEmpty)
            SingleChildScrollView(
              scrollDirection: .horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  ChoiceChip(
                    label: const Text('全部'),
                    selected: _kind == null,
                    onSelected: (_) {
                      setState(() => _kind = null);
                      _load();
                    },
                  ),
                  for (final k in _kinds)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: ChoiceChip(
                        label: Text(k),
                        selected: _kind == k,
                        onSelected: (_) {
                          setState(() => _kind = k);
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
              child: ListView.separated(
                padding: const EdgeInsets.all(12),
                itemCount: _list.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, i) {
                  final c = _list[i];
                  return ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: const BorderSide(color: MeimeiColors.border),
                    ),
                    tileColor: MeimeiColors.bgCard,
                    leading: SizedBox(
                      width: 56,
                      child: PosterImage(url: c.coverUrl, aspectRatio: 1),
                    ),
                    title: Text(c.name, style: const TextStyle(fontWeight: .w700)),
                    subtitle: Text(
                      c.previewTitles.take(2).join(' / ').isEmpty
                          ? (c.subtitle ?? '${c.episodeCount} 部')
                          : c.previewTitles.take(2).join(' / '),
                    ),
                    onTap: () => widget.onOpenTopic(c.id),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
