import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:imageboard_database/imageboard_database.dart';

import '../../app/format.dart';
import '../../app/library_service.dart';
import '../../app/orbixa_icons.dart';
import '../../app/providers.dart';
import '../../app/widgets/orbixa_search_field.dart';
import '../../app/widgets/orbixa_status_view.dart';
import '../../app/widgets/orbixa_tab_strip.dart';
import '../../app/widgets/thread_tile.dart';
import '../boards/boards_pane.dart';

enum _Results { top, latest, boards }

/// Finds boards, and posts that were saved while reading.
///
/// Shows the boards of the picked site until something is typed.
class SearchPane extends ConsumerStatefulWidget {
  const SearchPane({super.key, this.onBoardSelected, this.onThreadSelected});

  /// Called after a board was opened.
  final VoidCallback? onBoardSelected;

  /// Called after the thread of a post was opened.
  final VoidCallback? onThreadSelected;

  /// How long typing has to pause before the saved posts are searched. The
  /// search runs on the thread that also draws the screen.
  static const pause = Duration(milliseconds: 250);

  @override
  ConsumerState<SearchPane> createState() => _SearchPaneState();
}

class _SearchPaneState extends ConsumerState<SearchPane> {
  final TextEditingController _field = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  Timer? _typing;
  _Results _open = _Results.top;

  /// What the results are for. Follows the field after a pause.
  String _query = '';
  List<SearchHit> _hits = const [];

  @override
  void initState() {
    super.initState();
    if (ref.read(searchFocusRequestProvider)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(searchFocusRequestProvider.notifier).state = false;
        _focusNode.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _typing?.cancel();
    _field.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onTyped(String text) {
    _typing?.cancel();
    if (text.trim().isEmpty) {
      setState(() {
        _query = '';
        _hits = const [];
      });
      return;
    }
    _typing = Timer(SearchPane.pause, () {
      if (text.trim() == _query || !mounted) return;
      setState(() {
        _query = text.trim();
        _search();
      });
    });
  }

  void _search() {
    if (_open == _Results.boards) return;
    _hits = ref
        .read(libraryServiceProvider)
        .search(
          _query,
          limit: 50,
          order: _open == _Results.latest
              ? SearchOrder.latest
              : SearchOrder.top,
        );
  }

  void _show(_Results results) => setState(() {
    _open = results;
    _search();
  });

  void _clear() {
    _field.clear();
    _onTyped('');
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(searchFocusRequestProvider, (_, next) {
      if (!next) return;
      ref.read(searchFocusRequestProvider.notifier).state = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusNode.requestFocus();
      });
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: LayoutBuilder(
            builder: (context, constraints) {
              return OrbixaSearchField(
                controller: _field,
                focusNode: _focusNode,
                hintText: constraints.maxWidth < 280
                    ? 'Search'
                    : 'Search boards and saved posts',
                onChanged: _onTyped,
                onSubmitted: (text) {
                  _typing?.cancel();
                  final trimmed = text.trim();
                  if (trimmed.isEmpty) return;
                  setState(() {
                    _query = trimmed;
                    _search();
                  });
                },
              );
            },
          ),
        ),
        if (_query.isNotEmpty) ...[
          OrbixaTabStrip(
            tabs: const {
              _Results.top: 'Top',
              _Results.latest: 'Latest',
              _Results.boards: 'Boards',
            },
            selected: _open,
            onSelected: _show,
          ),
          const Divider(height: 1, thickness: 1),
        ],
        Expanded(
          child: _query.isEmpty || _open == _Results.boards
              ? BoardsPane(
                  filter: _query,
                  onClearFilter: _clear,
                  onBoardSelected: widget.onBoardSelected,
                )
              : _buildPosts(),
        ),
      ],
    );
  }

  Widget _buildPosts() {
    // The best boards come first, so a board is found without changing tabs.
    final boards = _open == _Results.top
        ? matchingBoards(
            ref.watch(boardsProvider).value ?? const [],
            _query,
          ).take(3).toList()
        : const <Never>[];
    if (boards.isEmpty && _hits.isEmpty) {
      return OrbixaStatusView(
        icon: OrbixaIcons.searchOff,
        title: 'Nothing found for "$_query"',
        message: 'Search covers threads you have opened or archived.',
      );
    }
    final starredIds = {
      for (final f in ref.watch(starredBoardsProvider))
        '${f.sourceId}:${f.boardId}',
    };
    final library = ref.read(libraryServiceProvider);
    return ListView.separated(
      // Each query and order starts at the top.
      key: ValueKey((_query, _open)),
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
      itemCount: boards.length + _hits.length,
      separatorBuilder: (_, _) => const Divider(height: 1, thickness: 1),
      itemBuilder: (context, index) {
        if (index < boards.length) {
          final board = boards[index];
          return BoardTile(
            board: board,
            isStarred: starredIds.contains(board.scopedId),
            onToggleStar: () => library.toggleBoard(
              board,
              sourceName: ref.read(selectedSourceProvider)?.name,
            ),
            onTap: () {
              library.openBoard(board);
              widget.onBoardSelected?.call();
            },
          );
        }
        final hit = _hits[index - boards.length];
        final postedAt = hit.postedAt;
        return ThreadTile(
          sourceId: hit.sourceId,
          boardId: hit.boardId,
          title: hit.subject.isEmpty ? '#${hit.threadId}' : hit.subject,
          snippet: _emphasizeMatches(hit.snippet),
          detail: [
            '/${hit.boardId}/',
            if (postedAt != null) formatAge(postedAt),
          ].join(' · '),
          onTap: () {
            library.openThread(
              sourceId: hit.sourceId,
              boardId: hit.boardId,
              threadId: hit.threadId,
              title: hit.subject.isEmpty ? null : hit.subject,
            );
            widget.onThreadSelected?.call();
          },
        );
      },
    );
  }
}

/// Makes the words that were searched for bold, without leading `>>id` noise.
TextSpan _emphasizeMatches(String snippet) {
  final cleaned = snippet.replaceFirst(RegExp(r'^(?:>>\d+\s*)+'), '');
  final (first, rest) = switch (cleaned.split(SearchHit.matchStart)) {
    [final first, ...final rest] => (first, rest),
    _ => ('', const <String>[]),
  };
  return TextSpan(
    children: [
      TextSpan(text: first),
      for (final part in rest) ...[
        TextSpan(
          text: part.split(SearchHit.matchEnd).first,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        TextSpan(text: part.split(SearchHit.matchEnd).skip(1).join()),
      ],
    ],
  );
}
