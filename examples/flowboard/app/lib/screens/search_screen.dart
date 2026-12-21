import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../data/api.dart';
import '../ui/widgets.dart';

/// Searches titles and notes on the server as you type.
class SearchScreen extends StatelessWidget {
  const SearchScreen(this.app, {super.key});

  final App app;

  @override
  Widget build(BuildContext context) {
    final search = app.search;
    return Backdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: ContentWidth(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: app.nav.back,
                        icon: const Icon(Icons.close_rounded),
                      ),
                      Expanded(
                        child: TextFormField(
                          key: const Key('search-field'),
                          initialValue: search.query.value,
                          autofocus: true,
                          onChanged: search.type,
                          decoration: const InputDecoration(
                            hintText: 'Search tasks',
                            prefixIcon: Icon(Icons.search_rounded),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Watch((_) {
                    final state = search.state;
                    final query = search.query.value.trim();
                    final Widget child;
                    if (state case AsyncError(:final error)) {
                      child = Problem(
                        describe(error),
                        key: const ValueKey('error'),
                      );
                    } else if (state.data case final results?
                        when query.isNotEmpty || results.isNotEmpty) {
                      child = results.isEmpty
                          ? Center(
                              key: const ValueKey('none'),
                              child: Text(
                                'No tasks match "$query".',
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                            )
                          : ListView(
                              key: ValueKey('results-$query'),
                              padding: const EdgeInsets.all(16),
                              children: [
                                for (final (i, task) in results.indexed)
                                  Entrance(
                                    index: i,
                                    child: Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: 10,
                                      ),
                                      child: Pressable(
                                        key: Key('result-${task.id}'),
                                        onTap: () =>
                                            app.nav.go(app.task(task.id)),
                                        child: Panel(
                                          child: Row(
                                            children: [
                                              StatusDot(task.status.index),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    _Highlighted(
                                                      task.title,
                                                      query,
                                                    ),
                                                    if (task.notes.isNotEmpty)
                                                      Text(
                                                        task.notes,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: Theme.of(
                                                          context,
                                                        ).textTheme.bodySmall,
                                                      ),
                                                  ],
                                                ),
                                              ),
                                              Text(
                                                task.status.label,
                                                style: Theme.of(
                                                  context,
                                                ).textTheme.bodySmall,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            );
                    } else if (state is AsyncLoading) {
                      child = const Center(
                        key: ValueKey('loading'),
                        child: CircularProgressIndicator(),
                      );
                    } else {
                      child = Center(
                        key: const ValueKey('idle'),
                        child: Text(
                          'Type to search titles and notes.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      );
                    }
                    return AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: child,
                    );
                  }),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// [text] with the matching part in the accent colour.
class _Highlighted extends StatelessWidget {
  const _Highlighted(this.text, this.query);

  final String text;
  final String query;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.titleMedium;
    final at = query.isEmpty
        ? -1
        : text.toLowerCase().indexOf(query.toLowerCase());
    if (at < 0) return Text(text, style: style);
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          TextSpan(text: text.substring(0, at)),
          TextSpan(
            text: text.substring(at, at + query.length),
            style: TextStyle(color: Theme.of(context).colorScheme.primary),
          ),
          TextSpan(text: text.substring(at + query.length)),
        ],
      ),
    );
  }
}
