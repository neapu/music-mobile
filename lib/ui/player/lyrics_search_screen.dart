import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../data/models/music_models.dart';
import '../../player/lrc_parser.dart';
import '../components/format_utils.dart';
import '../components/track_cover.dart';
import '../theme/app_theme.dart';
import '../theme/responsive_layout.dart';

typedef OnlineLyricsSearchCallback = Future<List<OnlineLyricsResult>> Function(
  String query,
);

class LyricsSearchScreen extends StatefulWidget {
  const LyricsSearchScreen({
    super.key,
    required this.track,
    required this.onSearch,
    this.coverSource,
  });

  final LocalTrack track;
  final OnlineLyricsSearchCallback onSearch;
  final CoverSource? coverSource;

  @override
  State<LyricsSearchScreen> createState() => _LyricsSearchScreenState();
}

class _QuickQueryOption {
  const _QuickQueryOption({
    required this.label,
    required this.query,
  });

  final String label;
  final String query;
}

class _LyricsSearchScreenState extends State<LyricsSearchScreen> {
  late final TextEditingController _queryController;
  final FocusNode _searchFocusNode = FocusNode();
  late final List<_QuickQueryOption> _quickQueries;

  List<OnlineLyricsResult> _results = const [];
  int? _selectedResultId;
  bool _isSearching = false;
  bool _hasSearched = false;
  bool _syncedOnly = false;
  String? _error;
  String _lastSearchedQuery = '';
  int _searchGeneration = 0;

  @override
  void initState() {
    super.initState();
    _quickQueries = _buildQuickQueries(widget.track);
    final initialQuery = _quickQueries.isNotEmpty
        ? _quickQueries.first.query
        : widget.track.title.trim();
    _queryController = TextEditingController(text: initialQuery);

    if (initialQuery.isNotEmpty) {
      unawaited(_runSearch(initialQuery));
    }
  }

  @override
  void dispose() {
    _queryController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  static List<_QuickQueryOption> _buildQuickQueries(LocalTrack track) {
    final title = track.title.trim();
    final artist = track.artist.trim();
    final album = (track.album ?? '').trim();

    final options = <_QuickQueryOption>[];
    final seenQueries = <String>{};

    void addOption(String label, String query) {
      final normalized = query.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (normalized.isEmpty) return;
      final key = normalized.toLowerCase();
      if (seenQueries.add(key)) {
        options.add(_QuickQueryOption(label: label, query: normalized));
      }
    }

    if (title.isNotEmpty && artist.isNotEmpty) {
      addOption('歌名 + 艺术家', '$title $artist');
    }
    if (title.isNotEmpty) {
      addOption('仅歌名', title);
      final cleaned = _cleanTrackTitle(title);
      if (cleaned.isNotEmpty && cleaned.toLowerCase() != title.toLowerCase()) {
        addOption('精简歌名', cleaned);
        if (artist.isNotEmpty) {
          addOption('精简歌名 + 艺术家', '$cleaned $artist');
        }
      }
    }
    if (title.isNotEmpty && album.isNotEmpty) {
      addOption('歌名 + 专辑', '$title $album');
    }
    return options;
  }

  static String _cleanTrackTitle(String rawTitle) {
    var cleaned = rawTitle
        .replaceAll(RegExp(r'\s*[\(\（\[【].*?[\)\）\]】]'), '')
        .trim();
    final featIdx = cleaned.indexOf(RegExp(r'\s+(feat\.?|ft\.?)\s+', caseSensitive: false));
    if (featIdx > 0) {
      cleaned = cleaned.substring(0, featIdx).trim();
    }
    return cleaned;
  }

  static bool _hasSynced(OnlineLyricsResult item) =>
      item.syncedLyrics?.trim().isNotEmpty ?? false;

  static bool _hasPlain(OnlineLyricsResult item) =>
      item.plainLyrics?.trim().isNotEmpty ?? false;

  bool _isDurationClose(OnlineLyricsResult item) {
    if (widget.track.duration <= 0 || item.duration <= 0) return false;
    return (item.duration - widget.track.duration).abs() <= 3.5;
  }

  List<OnlineLyricsResult> _sortResults(List<OnlineLyricsResult> raw) {
    final sorted = List<OnlineLyricsResult>.from(raw);
    final trackDuration = widget.track.duration;
    sorted.sort((a, b) {
      final aSynced = _hasSynced(a);
      final bSynced = _hasSynced(b);
      if (aSynced != bSynced) {
        return aSynced ? -1 : 1;
      }
      if (trackDuration > 0) {
        final aDiff = a.duration > 0 ? (a.duration - trackDuration).abs() : 1e9;
        final bDiff = b.duration > 0 ? (b.duration - trackDuration).abs() : 1e9;
        final diffCompare = aDiff.compareTo(bDiff);
        if (diffCompare != 0) return diffCompare;
      }
      return 0;
    });
    return sorted;
  }

  List<OnlineLyricsResult> get _visibleResults {
    if (!_syncedOnly) return _results;
    return _results.where(_hasSynced).toList();
  }

  int get _syncedCount => _results.where(_hasSynced).length;

  Future<void> _runSearch([String? overrideQuery]) async {
    final query = (overrideQuery ?? _queryController.text).trim();
    if (query.isEmpty) return;

    if (overrideQuery != null && _queryController.text != query) {
      _queryController.value = TextEditingValue(
        text: query,
        selection: TextSelection.collapsed(offset: query.length),
      );
    }

    FocusManager.instance.primaryFocus?.unfocus();
    final gen = ++_searchGeneration;

    setState(() {
      _isSearching = true;
      _error = null;
      _lastSearchedQuery = query;
    });

    try {
      final results = await widget.onSearch(query);
      if (!mounted || gen != _searchGeneration) return;
      final sorted = _sortResults(results);
      setState(() {
        _results = sorted;
        _isSearching = false;
        _hasSearched = true;
        if (_syncedOnly && !sorted.any(_hasSynced)) {
          _syncedOnly = false;
        }
        final nextVisible =
            _syncedOnly ? sorted.where(_hasSynced).toList() : sorted;
        _selectedResultId =
            nextVisible.isNotEmpty ? nextVisible.first.id : null;
      });
    } catch (e) {
      if (!mounted || gen != _searchGeneration) return;
      setState(() {
        _error = e.toString();
        _isSearching = false;
        _hasSearched = true;
      });
    }
  }

  OnlineLyricsResult? _resolveSelectedItem(List<OnlineLyricsResult> visible) {
    if (visible.isEmpty) return null;
    if (_selectedResultId != null) {
      for (final item in visible) {
        if (item.id == _selectedResultId) return item;
      }
    }
    return visible.first;
  }

  Future<void> _openPreviewSheet(OnlineLyricsResult item) async {
    final chosen = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: ResponsiveLayout.sheetConstraintsFor(context),
      builder: (ctx) => _LyricsPreviewSheet(
        item: item,
        trackDuration: widget.track.duration,
      ),
    );
    if (chosen != null && mounted) {
      Navigator.of(context).pop(chosen);
    }
  }

  void _applyBestLyrics(OnlineLyricsResult item) {
    final chosen = _hasSynced(item)
        ? item.syncedLyrics!.trim()
        : (item.plainLyrics ?? '').trim();
    if (chosen.isEmpty) return;
    Navigator.of(context).pop(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final visible = _visibleResults;
    final isSplitLayout = MediaQuery.sizeOf(context).width >=
        ResponsiveLayout.lyricsSearchSplitBreakpoint;
    final selectedItem = _resolveSelectedItem(visible);

    return Scaffold(
      backgroundColor: palette.scaffoldBackground,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildTopHeader(palette, isSplitLayout: isSplitLayout),
            if (isSplitLayout)
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      flex: 10,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildTrackReferenceCard(palette),
                          _buildSearchBar(palette),
                          if (_quickQueries.isNotEmpty)
                            _buildQuickQueryChips(palette),
                          if (_hasSearched &&
                              !_isSearching &&
                              _error == null &&
                              _results.isNotEmpty)
                            _buildFilterBar(palette),
                          const SizedBox(height: 6),
                          Expanded(
                            child: _buildResultsBody(
                              palette,
                              visible,
                              isSplitLayout: true,
                              selectedItemId: selectedItem?.id,
                            ),
                          ),
                        ],
                      ),
                    ),
                    VerticalDivider(
                      width: 1,
                      thickness: 0.7,
                      color: palette.border,
                    ),
                    Expanded(
                      flex: 11,
                      child: selectedItem == null
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  _isSearching
                                      ? '正在搜索候选歌词...'
                                      : '选择左侧搜索结果以预览完整歌词',
                                  style: TextStyle(
                                    color: palette.inkSecondary,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                            )
                          : ColoredBox(
                              color: palette.card,
                              child: _LyricsPreviewContent(
                                key: ValueKey(
                                  'inline-preview-${selectedItem.id}-${selectedItem.trackName}',
                                ),
                                item: selectedItem,
                                trackDuration: widget.track.duration,
                                showBackButton: false,
                                onApply: (chosen) =>
                                    Navigator.of(context).pop(chosen),
                              ),
                            ),
                    ),
                  ],
                ),
              )
            else ...[
              _buildTrackReferenceCard(palette),
              _buildSearchBar(palette),
              if (_quickQueries.isNotEmpty) _buildQuickQueryChips(palette),
              if (_hasSearched &&
                  !_isSearching &&
                  _error == null &&
                  _results.isNotEmpty)
                _buildFilterBar(palette),
              const SizedBox(height: 6),
              Expanded(
                child: _buildResultsBody(
                  palette,
                  visible,
                  isSplitLayout: false,
                  selectedItemId: null,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTopHeader(
    EditorialPalette palette, {
    required bool isSplitLayout,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
      child: Row(
        children: [
          _HeaderCircleButton(
            onTap: () => Navigator.of(context).pop(),
            tooltip: '返回',
            icon: Icons.arrow_back_rounded,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '在线搜索歌词',
                  style: TextStyle(
                    color: palette.inkPrimary,
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  isSplitLayout
                      ? '数据来源 lrclib.net · 左侧选择条目，右侧实时预览完整歌词'
                      : '数据来源 lrclib.net · 点击条目可预览完整歌词',
                  style: TextStyle(
                    color: palette.inkSecondary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTrackReferenceCard(EditorialPalette palette) {
    final artist = widget.track.artist.trim().isEmpty
        ? '未知艺术家'
        : widget.track.artist.trim();
    final album = (widget.track.album ?? '').trim();
    final subtitle = album.isNotEmpty ? '$artist · $album' : artist;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
      child: Container(
        decoration: BoxDecoration(
          color: palette.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: palette.border),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            TrackCover(
              source: widget.coverSource,
              size: 42,
              cornerRadius: 10,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.inkPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.inkSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            if (widget.track.duration > 0) ...[
              const SizedBox(width: 8),
              Container(
                decoration: BoxDecoration(
                  color: palette.segmentTrack,
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Text(
                  formatDurationSeconds(widget.track.duration),
                  style: TextStyle(
                    color: palette.inkSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSearchBar(EditorialPalette palette) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          Expanded(
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _queryController,
              builder: (context, value, _) {
                return Container(
                  height: 46,
                  decoration: BoxDecoration(
                    color: palette.card,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: palette.border),
                  ),
                  padding: const EdgeInsets.only(left: 12, right: 4),
                  child: Row(
                    children: [
                      Icon(
                        Icons.search_rounded,
                        size: 19,
                        color: palette.inkSecondary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _queryController,
                          focusNode: _searchFocusNode,
                          textInputAction: TextInputAction.search,
                          style: TextStyle(
                            color: palette.inkPrimary,
                            fontSize: 14,
                          ),
                          cursorColor: palette.accent,
                          decoration: InputDecoration(
                            hintText: '输入歌曲名、艺术家或专辑关键词',
                            hintStyle: TextStyle(
                              color: palette.inkSecondary,
                              fontSize: 14,
                            ),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            isCollapsed: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                          onSubmitted: (_) => _runSearch(),
                        ),
                      ),
                      if (value.text.isNotEmpty)
                        IconButton(
                          tooltip: '清空',
                          onPressed: () {
                            _queryController.clear();
                            _searchFocusNode.requestFocus();
                          },
                          icon: Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: palette.inkSecondary,
                          ),
                          constraints: const BoxConstraints.tightFor(
                            width: 34,
                            height: 34,
                          ),
                          padding: EdgeInsets.zero,
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            height: 46,
            child: FilledButton(
              onPressed: _isSearching ? null : () => _runSearch(),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 18),
              ),
              child: _isSearching
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text(
                      '搜索',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickQueryChips(EditorialPalette palette) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: SizedBox(
        height: 32,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          itemCount: _quickQueries.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (context, index) {
            final option = _quickQueries[index];
            final selected = _lastSearchedQuery.toLowerCase() ==
                option.query.toLowerCase();
            return InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: _isSearching ? null : () => _runSearch(option.query),
              child: Container(
                decoration: BoxDecoration(
                  color: selected ? palette.accentSoft : palette.card,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: selected
                        ? palette.accent.withValues(alpha: 0.45)
                        : palette.border,
                  ),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.center,
                child: Text(
                  option.label,
                  style: TextStyle(
                    color: selected ? palette.accent : palette.inkSecondary,
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildFilterBar(EditorialPalette palette) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
      child: Row(
        children: [
          Text(
            '找到 ${_results.length} 条结果',
            style: TextStyle(
              color: palette.inkSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          const Spacer(),
          Container(
            decoration: BoxDecoration(
              color: palette.segmentTrack,
              borderRadius: BorderRadius.circular(10),
            ),
            padding: const EdgeInsets.all(2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _FilterPill(
                  label: '全部 (${_results.length})',
                  selected: !_syncedOnly,
                  onTap: () => setState(() => _syncedOnly = false),
                ),
                const SizedBox(width: 2),
                _FilterPill(
                  label: '仅同步 ($_syncedCount)',
                  selected: _syncedOnly,
                  onTap: () => setState(() => _syncedOnly = true),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResultsBody(
    EditorialPalette palette,
    List<OnlineLyricsResult> visible, {
    required bool isSplitLayout,
    required int? selectedItemId,
  }) {
    final cs = Theme.of(context).colorScheme;

    if (_isSearching) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: palette.accent),
            const SizedBox(height: 14),
            Text(
              '正在搜索「$_lastSearchedQuery」...',
              style: TextStyle(color: palette.inkSecondary, fontSize: 13),
            ),
          ],
        ),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_rounded, size: 38, color: cs.error),
              const SizedBox(height: 10),
              Text(
                '歌词搜索失败',
                style: TextStyle(
                  color: palette.inkPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.inkSecondary, fontSize: 12),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => _runSearch(),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('重试搜索'),
              ),
            ],
          ),
        ),
      );
    }

    if (!_hasSearched) {
      return Center(
        child: Text(
          '输入歌曲名或艺术家开始搜索',
          style: TextStyle(color: palette.inkSecondary, fontSize: 14),
        ),
      );
    }

    if (_results.isEmpty) {
      final fallbackTitleOnly = _quickQueries
          .where((q) => q.query.toLowerCase() != _lastSearchedQuery.toLowerCase())
          .firstOrNull;
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.lyrics_outlined,
                size: 42,
                color: palette.inkSecondary.withValues(alpha: 0.65),
              ),
              const SizedBox(height: 12),
              Text(
                '未找到匹配的歌词',
                style: TextStyle(
                  color: palette.inkPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '可尝试精简关键词（例如只搜歌名、去掉括弧后缀或切换英文/原名）。',
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.inkSecondary, fontSize: 13),
              ),
              if (fallbackTitleOnly != null) ...[
                const SizedBox(height: 14),
                OutlinedButton(
                  onPressed: () => _runSearch(fallbackTitleOnly.query),
                  child: Text('尝试「${fallbackTitleOnly.label}」'),
                ),
              ],
            ],
          ),
        ),
      );
    }

    if (visible.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '当前结果中没有带时间戳的同步 LRC 歌词',
              style: TextStyle(color: palette.inkSecondary, fontSize: 13),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: () => setState(() => _syncedOnly = false),
              child: const Text('查看全部纯文本结果'),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(
        20,
        4,
        20,
        MediaQuery.paddingOf(context).bottom + 20,
      ),
      itemCount: visible.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final item = visible[index];
        final isSelected = isSplitLayout && item.id == selectedItemId;
        return _LyricsResultCard(
          item: item,
          hasSynced: _hasSynced(item),
          hasPlain: _hasPlain(item),
          isDurationClose: _isDurationClose(item),
          isSelected: isSelected,
          isSplitLayout: isSplitLayout,
          onPreview: isSplitLayout
              ? () => setState(() => _selectedResultId = item.id)
              : () => _openPreviewSheet(item),
          onApply: () => _applyBestLyrics(item),
        );
      },
    );
  }
}

class _LyricsResultCard extends StatelessWidget {
  const _LyricsResultCard({
    required this.item,
    required this.hasSynced,
    required this.hasPlain,
    required this.isDurationClose,
    required this.isSelected,
    required this.isSplitLayout,
    required this.onPreview,
    required this.onApply,
  });

  final OnlineLyricsResult item;
  final bool hasSynced;
  final bool hasPlain;
  final bool isDurationClose;
  final bool isSelected;
  final bool isSplitLayout;
  final VoidCallback onPreview;
  final VoidCallback onApply;

  String _extractSnippet() {
    final raw = hasSynced ? (item.syncedLyrics ?? '') : (item.plainLyrics ?? '');
    final parsed = LrcParser.parse(raw);
    if (parsed.lines.isEmpty) return '';
    final previewLines = <String>[];
    for (final line in parsed.lines) {
      final joined = line.texts.join(' / ').trim();
      if (joined.isEmpty) continue;
      previewLines.add(joined);
      if (previewLines.length >= 2) break;
    }
    return previewLines.join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final snippet = _extractSnippet();
    final artist =
        item.artistName.trim().isEmpty ? '未知艺术家' : item.artistName.trim();
    final album = item.albumName.trim();
    final metaLine = album.isNotEmpty ? '$artist · $album' : artist;

    return Material(
      color: isSelected ? palette.accentSoft : palette.card,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onPreview,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected
                  ? palette.accent.withValues(alpha: 0.55)
                  : palette.border,
            ),
          ),
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.trackName.trim().isEmpty
                              ? '未命名曲目'
                              : item.trackName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.inkPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          metaLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.inkSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: onApply,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      textStyle: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: const Text('使用'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  _MetaTag(
                    label: hasSynced ? '同步 LRC' : '纯文本',
                    backgroundColor:
                        hasSynced ? palette.accentSoft : palette.segmentTrack,
                    textColor:
                        hasSynced ? palette.accent : palette.inkSecondary,
                  ),
                  if (hasSynced && hasPlain)
                    _MetaTag(
                      label: '含纯文本',
                      backgroundColor: palette.segmentTrack,
                      textColor: palette.inkSecondary,
                    ),
                  if (item.duration > 0)
                    _MetaTag(
                      label: formatDurationSeconds(item.duration),
                      backgroundColor: palette.segmentTrack,
                      textColor: palette.inkSecondary,
                    ),
                  if (isDurationClose)
                    _MetaTag(
                      label: '时长匹配',
                      backgroundColor:
                          palette.onlineGreen.withValues(alpha: 0.14),
                      textColor: palette.onlineGreen,
                    ),
                ],
              ),
              if (snippet.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: palette.background,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  child: Text(
                    snippet,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.inkSecondary,
                      fontSize: 12,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
              if (!isSplitLayout) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(
                      Icons.visibility_outlined,
                      size: 13,
                      color: palette.inkSecondary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '点击预览完整歌词',
                      style: TextStyle(
                        color: palette.inkSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _LyricsPreviewSheet extends StatelessWidget {
  const _LyricsPreviewSheet({
    required this.item,
    required this.trackDuration,
  });

  final OnlineLyricsResult item;
  final double trackDuration;

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      heightFactor: 0.84,
      child: _LyricsPreviewContent(
        item: item,
        trackDuration: trackDuration,
        showBackButton: true,
        onBack: () => Navigator.of(context).pop(),
        onApply: (chosen) => Navigator.of(context).pop(chosen),
      ),
    );
  }
}

class _LyricsPreviewContent extends StatefulWidget {
  const _LyricsPreviewContent({
    super.key,
    required this.item,
    required this.trackDuration,
    required this.showBackButton,
    required this.onApply,
    this.onBack,
  });

  final OnlineLyricsResult item;
  final double trackDuration;
  final bool showBackButton;
  final ValueChanged<String> onApply;
  final VoidCallback? onBack;

  @override
  State<_LyricsPreviewContent> createState() => _LyricsPreviewContentState();
}

class _LyricsPreviewContentState extends State<_LyricsPreviewContent> {
  late bool _useSynced;

  bool get _hasSynced => widget.item.syncedLyrics?.trim().isNotEmpty ?? false;
  bool get _hasPlain => widget.item.plainLyrics?.trim().isNotEmpty ?? false;

  @override
  void initState() {
    super.initState();
    _useSynced = _hasSynced;
  }

  String get _selectedRawLyrics => _useSynced
      ? (widget.item.syncedLyrics ?? '').trim()
      : (widget.item.plainLyrics ?? '').trim();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final parsed = LrcParser.parse(_selectedRawLyrics);
    final artist = widget.item.artistName.trim().isEmpty
        ? '未知艺术家'
        : widget.item.artistName.trim();
    final album = widget.item.albumName.trim();
    final subtitleParts = <String>[
      artist,
      if (album.isNotEmpty) album,
      if (widget.item.duration > 0) formatDurationSeconds(widget.item.duration),
    ];

    return SafeArea(
      top: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              widget.showBackButton ? 0 : 14,
              20,
              12,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.item.trackName.trim().isEmpty
                      ? '歌词预览'
                      : widget.item.trackName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.inkPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitleParts.join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.inkSecondary,
                    fontSize: 13,
                  ),
                ),
                if (_hasSynced && _hasPlain) ...[
                  const SizedBox(height: 12),
                  Container(
                    decoration: BoxDecoration(
                      color: palette.segmentTrack,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.all(3),
                    child: Row(
                      children: [
                        Expanded(
                          child: _PreviewModeTab(
                            label: '同步 LRC',
                            selected: _useSynced,
                            onTap: () => setState(() => _useSynced = true),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: _PreviewModeTab(
                            label: '纯文本',
                            selected: !_useSynced,
                            onTap: () => setState(() => _useSynced = false),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Divider(),
          Expanded(
            child: parsed.lines.isEmpty
                ? Center(
                    child: Text(
                      '无可预览的歌词内容',
                      style: TextStyle(
                        color: palette.inkSecondary,
                        fontSize: 13,
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                    itemCount: parsed.lines.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final line = parsed.lines[index];
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (parsed.hasTimestamps) ...[
                            SizedBox(
                              width: 48,
                              child: Text(
                                line.timeMs != null
                                    ? formatDurationMs(line.timeMs!)
                                    : '',
                                style: TextStyle(
                                  color: palette.inkSecondary
                                      .withValues(alpha: 0.75),
                                  fontSize: 12,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                for (var i = 0; i < line.texts.length; i++)
                                  Text(
                                    line.texts[i],
                                    style: TextStyle(
                                      color: i == 0
                                          ? palette.inkPrimary
                                          : palette.inkSecondary,
                                      fontSize: i == 0 ? 14 : 12,
                                      height: 1.4,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            child: Row(
              children: [
                if (widget.showBackButton) ...[
                  Expanded(
                    child: OutlinedButton(
                      onPressed: widget.onBack,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: const Text('返回列表'),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: _selectedRawLyrics.isNotEmpty
                        ? () => widget.onApply(_selectedRawLyrics)
                        : null,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    child: Text(
                      _useSynced ? '应用同步歌词' : '应用纯文本歌词',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderCircleButton extends StatelessWidget {
  const _HeaderCircleButton({
    required this.onTap,
    required this.tooltip,
    required this.icon,
  });

  final VoidCallback onTap;
  final String tooltip;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: palette.card,
            shape: BoxShape.circle,
            border: Border.all(color: palette.border),
          ),
          alignment: Alignment.center,
          child: Icon(icon, color: palette.inkPrimary, size: 19),
        ),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        decoration: BoxDecoration(
          color: selected ? palette.card : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? palette.inkPrimary : palette.inkSecondary,
            fontSize: 11,
            fontWeight: selected ? FontWeight.bold : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _PreviewModeTab extends StatelessWidget {
  const _PreviewModeTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        decoration: BoxDecoration(
          color: selected ? palette.card : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        padding: const EdgeInsets.symmetric(vertical: 7),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            color: selected ? palette.inkPrimary : palette.inkSecondary,
            fontSize: 12,
            fontWeight: selected ? FontWeight.bold : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _MetaTag extends StatelessWidget {
  const _MetaTag({
    required this.label,
    required this.backgroundColor,
    required this.textColor,
  });

  final String label;
  final Color backgroundColor;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(7),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Text(
        label,
        style: TextStyle(
          color: textColor,
          fontSize: 11,
          fontWeight: FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
