import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/cache/track_file_store.dart';
import '../../data/models/music_models.dart';
import '../theme/app_theme.dart';
import 'format_utils.dart';
import 'track_cover.dart';

sealed class CoverEditAction {
  const CoverEditAction();
}

class CoverKeep extends CoverEditAction {
  const CoverKeep();
}

class CoverClear extends CoverEditAction {
  const CoverClear();
}

class CoverReplace extends CoverEditAction {
  const CoverReplace({required this.bytes, required this.mimeType});
  final Uint8List bytes;
  final String mimeType;
}

Future<bool> showConfirmActionDialog({
  required BuildContext context,
  required String title,
  required String message,
  required String confirmLabel,
  bool isDestructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      return AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: isDestructive
                ? FilledButton.styleFrom(
                    backgroundColor: cs.error,
                    foregroundColor: cs.onError,
                  )
                : null,
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  return result ?? false;
}

Future<String?> showCreateOrRenamePlaylistDialog({
  required BuildContext context,
  required String title,
  String initialName = '',
  String confirmLabel = '确定',
}) async {
  return showDialog<String>(
    context: context,
    builder: (ctx) => _CreateOrRenamePlaylistDialog(
      title: title,
      initialName: initialName,
      confirmLabel: confirmLabel,
    ),
  );
}

class _CreateOrRenamePlaylistDialog extends StatefulWidget {
  const _CreateOrRenamePlaylistDialog({
    required this.title,
    required this.initialName,
    required this.confirmLabel,
  });

  final String title;
  final String initialName;
  final String confirmLabel;

  @override
  State<_CreateOrRenamePlaylistDialog> createState() =>
      _CreateOrRenamePlaylistDialogState();
}

class _CreateOrRenamePlaylistDialogState
    extends State<_CreateOrRenamePlaylistDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _controller,
      builder: (context, value, _) {
        final canSubmit = value.text.trim().isNotEmpty;
        return AlertDialog(
          title: Text(widget.title),
          content: TextField(
            controller: _controller,
            autofocus: true,
            decoration: const InputDecoration(labelText: '歌单名称'),
            onSubmitted: (_) {
              if (canSubmit) {
                Navigator.of(context).pop(_controller.text.trim());
              }
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: canSubmit
                  ? () => Navigator.of(context).pop(_controller.text.trim())
                  : null,
              child: Text(widget.confirmLabel),
            ),
          ],
        );
      },
    );
  }
}

Future<LocalPlaylist?> showAddToPlaylistSheet({
  required BuildContext context,
  required List<LocalPlaylist> playlists,
  required CoverSource? Function(String? coverHash) resolveCover,
}) {
  return showModalBottomSheet<LocalPlaylist>(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      final palette = ctx.palette;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Text(
                  '添加到歌单',
                  style: Theme.of(ctx)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              const Divider(),
              if (playlists.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    '暂无歌单，请先在「歌单」页创建一个歌单。',
                    style: TextStyle(color: palette.inkSecondary, fontSize: 14),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 360),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: playlists.length,
                    itemBuilder: (context, index) {
                      final playlist = playlists[index];
                      return ListTile(
                        leading: TrackCover(
                          source: resolveCover(playlist.coverHash),
                          size: 44,
                          placeholderIcon: Icons.queue_music_rounded,
                        ),
                        title: Text(
                          playlist.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text('${playlist.trackCount} 首曲目'),
                        onTap: () => Navigator.of(ctx).pop(playlist),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

class EditTrackResult {
  const EditTrackResult({
    required this.title,
    required this.artist,
    required this.album,
    required this.coverAction,
  });

  final String title;
  final String artist;
  final String? album;
  final CoverEditAction coverAction;
}

Future<EditTrackResult?> showEditTrackDialog({
  required BuildContext context,
  required LocalTrack track,
  required CoverSource? initialCover,
}) {
  return showDialog<EditTrackResult>(
    context: context,
    builder: (ctx) => _EditTrackDialog(
      track: track,
      initialCover: initialCover,
    ),
  );
}

class _EditTrackDialog extends StatefulWidget {
  const _EditTrackDialog({
    required this.track,
    required this.initialCover,
  });

  final LocalTrack track;
  final CoverSource? initialCover;

  @override
  State<_EditTrackDialog> createState() => _EditTrackDialogState();
}

class _EditTrackDialogState extends State<_EditTrackDialog> {
  late final TextEditingController _titleController;
  late final TextEditingController _artistController;
  late final TextEditingController _albumController;
  final ImagePicker _picker = ImagePicker();

  CoverEditAction _coverAction = const CoverKeep();
  CoverSource? _previewSource;
  String? _coverError;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.track.title);
    _artistController = TextEditingController(text: widget.track.artist);
    _albumController = TextEditingController(text: widget.track.album ?? '');
    _previewSource = widget.initialCover;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _artistController.dispose();
    _albumController.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    try {
      final picked = await _picker.pickImage(source: ImageSource.gallery);
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (bytes.length > 10 * 1024 * 1024) {
        setState(() => _coverError = '封面图片不能超过 10 MB');
        return;
      }
      final mime = TrackFileStore.detectImageMimeTypeFromBytes(bytes);
      setState(() {
        _coverAction = CoverReplace(bytes: bytes, mimeType: mime);
        _previewSource = MemoryCoverBytes(bytes);
        _coverError = null;
      });
    } catch (e) {
      setState(() => _coverError = '读取封面失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _titleController,
      builder: (context, titleVal, _) {
        final canSave = titleVal.text.trim().isNotEmpty;
        return AlertDialog(
          title: const Text('编辑曲目信息'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    TrackCover(
                      source: _previewSource,
                      size: 64,
                      cornerRadius: 10,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              OutlinedButton(
                                onPressed: _pickImage,
                                child: const Text('更换封面'),
                              ),
                              if (_previewSource != null)
                                TextButton(
                                  onPressed: () {
                                    setState(() {
                                      _coverAction = const CoverClear();
                                      _previewSource = null;
                                      _coverError = null;
                                    });
                                  },
                                  child: const Text('清除'),
                                ),
                            ],
                          ),
                          if (_coverError != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                _coverError!,
                                style: TextStyle(color: cs.error, fontSize: 12),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _titleController,
                  decoration: const InputDecoration(labelText: '标题 *'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _artistController,
                  decoration: const InputDecoration(labelText: '艺术家'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _albumController,
                  decoration: const InputDecoration(labelText: '专辑（可选）'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: canSave
                  ? () {
                      final trimmedAlbum = _albumController.text.trim();
                      Navigator.of(context).pop(
                        EditTrackResult(
                          title: _titleController.text.trim(),
                          artist: _artistController.text.trim(),
                          album: trimmedAlbum.isEmpty ? null : trimmedAlbum,
                          coverAction: _coverAction,
                        ),
                      );
                    }
                  : null,
              child: const Text('保存'),
            ),
          ],
        );
      },
    );
  }
}

class RemovedTracksDecision {
  const RemovedTracksDecision({
    required this.deleteHashes,
    required this.archiveHashes,
  });

  final List<String> deleteHashes;
  final List<String> archiveHashes;
}

Future<RemovedTracksDecision?> showRemovedCachedTracksDialog({
  required BuildContext context,
  required List<LocalTrack> tracks,
}) {
  return showDialog<RemovedTracksDecision>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => _RemovedCachedTracksDialog(tracks: tracks),
  );
}

class _RemovedCachedTracksDialog extends StatefulWidget {
  const _RemovedCachedTracksDialog({required this.tracks});

  final List<LocalTrack> tracks;

  @override
  State<_RemovedCachedTracksDialog> createState() =>
      _RemovedCachedTracksDialogState();
}

class _RemovedCachedTracksDialogState
    extends State<_RemovedCachedTracksDialog> {
  final Set<String> _selectedForDelete = <String>{};

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final cs = Theme.of(context).colorScheme;
    final selectedCount = _selectedForDelete.length;
    final allHashes = widget.tracks.map((t) => t.hash).toList();

    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text('服务端已移除 ${widget.tracks.length} 首已缓存曲目'),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '以下已下载曲目已从服务端音乐库删除。请选择是否删除本地缓存；未删除的曲目将划入「本地归档」，仍可离线播放或重新上传回服务端。',
                style: TextStyle(color: palette.inkSecondary, fontSize: 12),
              ),
              const SizedBox(height: 10),
              const Divider(),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 260),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: widget.tracks.length,
                  itemBuilder: (context, index) {
                    final track = widget.tracks[index];
                    final checked = _selectedForDelete.contains(track.hash);
                    return CheckboxListTile(
                      value: checked,
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${formatTrackSubtitle(track)} · ${formatBytes(track.localFileSize)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: palette.inkSecondary,
                        ),
                      ),
                      onChanged: (val) {
                        setState(() {
                          if (val == true) {
                            _selectedForDelete.add(track.hash);
                          } else {
                            _selectedForDelete.remove(track.hash);
                          }
                        });
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (selectedCount == 0)
            TextButton(
              onPressed: () => Navigator.of(context).pop(
                RemovedTracksDecision(
                  deleteHashes: allHashes,
                  archiveHashes: const [],
                ),
              ),
              style: TextButton.styleFrom(foregroundColor: cs.error),
              child: const Text('全部删除缓存'),
            )
          else
            TextButton(
              onPressed: () => Navigator.of(context).pop(
                RemovedTracksDecision(
                  deleteHashes: const [],
                  archiveHashes: allHashes,
                ),
              ),
              child: const Text('全部归档'),
            ),
          if (selectedCount == 0)
            FilledButton(
              onPressed: () => Navigator.of(context).pop(
                RemovedTracksDecision(
                  deleteHashes: const [],
                  archiveHashes: allHashes,
                ),
              ),
              child: const Text('全部归入本地归档'),
            )
          else if (selectedCount == widget.tracks.length)
            FilledButton(
              onPressed: () => Navigator.of(context).pop(
                RemovedTracksDecision(
                  deleteHashes: allHashes,
                  archiveHashes: const [],
                ),
              ),
              style: FilledButton.styleFrom(
                backgroundColor: cs.error,
                foregroundColor: cs.onError,
              ),
              child: const Text('全部删除缓存'),
            )
          else
            FilledButton(
              onPressed: () {
                final toDelete = widget.tracks
                    .where((t) => _selectedForDelete.contains(t.hash))
                    .map((t) => t.hash)
                    .toList();
                final toArchive = widget.tracks
                    .where((t) => !_selectedForDelete.contains(t.hash))
                    .map((t) => t.hash)
                    .toList();
                Navigator.of(context).pop(
                  RemovedTracksDecision(
                    deleteHashes: toDelete,
                    archiveHashes: toArchive,
                  ),
                );
              },
              child: Text('删除所选($selectedCount)，其余归档'),
            ),
        ],
      ),
    );
  }
}

Future<String?> showLyricsEditorDialog({
  required BuildContext context,
  required String initialLyrics,
}) {
  return showDialog<String>(
    context: context,
    builder: (ctx) => _LyricsEditorDialog(initialLyrics: initialLyrics),
  );
}

class _LyricsEditorDialog extends StatefulWidget {
  const _LyricsEditorDialog({required this.initialLyrics});

  final String initialLyrics;

  @override
  State<_LyricsEditorDialog> createState() => _LyricsEditorDialogState();
}

class _LyricsEditorDialogState extends State<_LyricsEditorDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialLyrics);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _controller,
      builder: (context, value, _) {
        final canSave = value.text.trim().isNotEmpty;
        return AlertDialog(
          title: const Text('编辑歌词 (LRC / 纯文本)'),
          content: SizedBox(
            width: double.maxFinite,
            height: 260,
            child: TextField(
              controller: _controller,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              decoration: const InputDecoration(
                hintText: '[00:12.34] 输入 LRC 或纯文本歌词...',
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: canSave
                  ? () => Navigator.of(context).pop(_controller.text)
                  : null,
              child: const Text('保存歌词'),
            ),
          ],
        );
      },
    );
  }
}

Future<String?> showLyricsSearchDialog({
  required BuildContext context,
  required String initialQuery,
  required Future<List<OnlineLyricsResult>> Function(String query) onSearch,
}) {
  return showDialog<String>(
    context: context,
    builder: (ctx) => _LyricsSearchDialog(
      initialQuery: initialQuery,
      onSearch: onSearch,
    ),
  );
}

class _LyricsSearchDialog extends StatefulWidget {
  const _LyricsSearchDialog({
    required this.initialQuery,
    required this.onSearch,
  });

  final String initialQuery;
  final Future<List<OnlineLyricsResult>> Function(String query) onSearch;

  @override
  State<_LyricsSearchDialog> createState() => _LyricsSearchDialogState();
}

class _LyricsSearchDialogState extends State<_LyricsSearchDialog> {
  late final TextEditingController _queryController;
  List<OnlineLyricsResult> _results = const [];
  bool _isSearching = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _queryController = TextEditingController(text: widget.initialQuery);
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  Future<void> _doSearch() async {
    final q = _queryController.text.trim();
    if (q.isEmpty || _isSearching) return;
    setState(() {
      _isSearching = true;
      _error = null;
    });
    try {
      final results = await widget.onSearch(q);
      if (!mounted) return;
      setState(() {
        _results = results;
        _isSearching = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isSearching = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final cs = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('在线搜索歌词 (lrclib)'),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _queryController,
                    decoration: const InputDecoration(
                      hintText: '歌曲名 艺术家',
                      isDense: true,
                    ),
                    onSubmitted: (_) => _doSearch(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _isSearching ? null : _doSearch,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 46),
                    padding: EdgeInsets.zero,
                  ),
                  child: const Icon(Icons.search_rounded, size: 20),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_isSearching)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            else if (_error != null)
              Text(_error!, style: TextStyle(color: cs.error, fontSize: 12))
            else if (_results.isEmpty)
              Text(
                '输入关键词点击搜索按钮查找歌词。',
                style: TextStyle(color: palette.inkSecondary, fontSize: 12),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _results.length,
                  separatorBuilder: (_, _) => const Divider(),
                  itemBuilder: (context, index) {
                    final item = _results[index];
                    final hasSynced =
                        item.syncedLyrics?.trim().isNotEmpty ?? false;
                    final chosen = hasSynced
                        ? item.syncedLyrics!
                        : (item.plainLyrics ?? '');
                    final tag = hasSynced ? '同步 LRC' : '纯文本';
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        item.trackName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${item.artistName} · $tag · ${formatDurationSeconds(item.duration)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => Navigator.of(context).pop(chosen),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}
