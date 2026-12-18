// Flutter imports:
import 'package:flutter/material.dart';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';

// Project imports:
import '../../boorus/engine/providers.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';
import '../../posts/post/types.dart';

class UnifiedItem {
  const UnifiedItem({
    required this.post,
    required this.siteName,
    required this.headers,
  });

  final Post post;
  final String siteName;
  final Map<String, String> headers;
}

class _SiteResult {
  const _SiteResult(this.siteName, this.items);

  final String siteName;
  final List<UnifiedItem>? items;
}

class UnifiedSearchState {
  const UnifiedSearchState({
    this.tags = '',
    this.items = const [],
    this.page = 0,
    this.loading = false,
    this.hasMore = true,
    this.failedSites = const [],
  });

  final String tags;
  final List<UnifiedItem> items;
  final int page;
  final bool loading;
  final bool hasMore;
  final List<String> failedSites;

  UnifiedSearchState copyWith({
    List<UnifiedItem>? items,
    int? page,
    bool? loading,
    bool? hasMore,
    List<String>? failedSites,
  }) {
    return UnifiedSearchState(
      tags: tags,
      items: items ?? this.items,
      page: page ?? this.page,
      loading: loading ?? this.loading,
      hasMore: hasMore ?? this.hasMore,
      failedSites: failedSites ?? this.failedSites,
    );
  }
}

class UnifiedSearchNotifier extends Notifier<UnifiedSearchState> {
  @override
  UnifiedSearchState build() => const UnifiedSearchState();

  Future<void> search(String tags) async {
    state = UnifiedSearchState(tags: tags.trim());
    await loadMore();
  }

  Future<void> loadMore() async {
    if (state.loading || !state.hasMore) return;

    final nextPage = state.page + 1;
    final tags = state.tags;
    state = state.copyWith(loading: true);

    final configs = ref.read(booruConfigProvider);
    final results = await Future.wait(
      configs.map((c) => _fetchSite(c, tags, nextPage)),
    );

    final okLists = [
      for (final r in results)
        if (r.items != null) r.items!,
    ];
    final failed = [
      for (final r in results)
        if (r.items == null) r.siteName,
    ];

    state = state.copyWith(
      items: [...state.items, ..._interleave(okLists)],
      page: nextPage,
      loading: false,
      hasMore: okLists.any((l) => l.isNotEmpty),
      failedSites: failed,
    );
  }

  Future<_SiteResult> _fetchSite(
    BooruConfig config,
    String tags,
    int page,
  ) async {
    try {
      final repo = ref.read(booruRepoProvider(config.auth));
      if (repo == null) return _SiteResult(config.name, null);

      final headers = repo.extraHttpHeaders(config.auth);
      final result = await repo.post(config.search).getPosts(tags, page).run();

      return result.fold(
        (_) => _SiteResult(config.name, null),
        (r) => _SiteResult(
          config.name,
          [
            for (final p in r.posts)
              UnifiedItem(post: p, siteName: config.name, headers: headers),
          ],
        ),
      );
    } catch (_) {
      return _SiteResult(config.name, null);
    }
  }

  List<UnifiedItem> _interleave(List<List<UnifiedItem>> lists) {
    final out = <UnifiedItem>[];
    final maxLen = lists.fold<int>(
      0,
      (m, l) => l.length > m ? l.length : m,
    );

    for (var i = 0; i < maxLen; i++) {
      for (final l in lists) {
        if (i < l.length) out.add(l[i]);
      }
    }

    return out;
  }
}

final unifiedSearchProvider =
    NotifierProvider<UnifiedSearchNotifier, UnifiedSearchState>(
      UnifiedSearchNotifier.new,
    );

class UnifiedSearchPage extends ConsumerStatefulWidget {
  const UnifiedSearchPage({super.key});

  @override
  ConsumerState<UnifiedSearchPage> createState() => _UnifiedSearchPageState();
}

class _UnifiedSearchPageState extends ConsumerState<UnifiedSearchPage> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(unifiedSearchProvider);
    final notifier = ref.read(unifiedSearchProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _controller,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            hintText: 'tags...',
            border: InputBorder.none,
          ),
          onSubmitted: notifier.search,
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.search),
            onPressed: () => notifier.search(_controller.text),
          ),
        ],
      ),
      body: Column(
        children: [
          if (state.failedSites.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                'Failed: ${state.failedSites.join(', ')}',
                style: const TextStyle(color: Colors.orange),
              ),
            ),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.all(4),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
              ),
              itemCount: state.items.length + 1,
              itemBuilder: (context, index) {
                if (index == state.items.length) {
                  return _FooterCell(
                    state: state,
                    onLoadMore: notifier.loadMore,
                  );
                }

                return _PostCell(item: state.items[index]);
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _FooterCell extends StatelessWidget {
  const _FooterCell({required this.state, required this.onLoadMore});

  final UnifiedSearchState state;
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    if (state.loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (state.page == 0 || !state.hasMore) return const SizedBox.shrink();

    return Center(
      child: TextButton(
        onPressed: onLoadMore,
        child: const Text('Load more'),
      ),
    );
  }
}

class _PostCell extends StatelessWidget {
  const _PostCell({required this.item});

  final UnifiedItem item;

  @override
  Widget build(BuildContext context) {
    final url = item.post.thumbnailImageUrl;

    return Stack(
      fit: StackFit.expand,
      children: [
        if (url.isEmpty)
          const Icon(Icons.image_not_supported)
        else
          Image.network(
            url,
            headers: item.headers,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => const Icon(Icons.broken_image),
          ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            color: Colors.black54,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Text(
              item.siteName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 11),
            ),
          ),
        ),
      ],
    );
  }
}
