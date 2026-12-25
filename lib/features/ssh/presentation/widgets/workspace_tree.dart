import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:sshub/core/widgets/app_snack_bar.dart';
import 'package:sshub/features/sftp/domain/entities/remote_file.dart';
import 'package:sshub/features/sftp/domain/entities/remote_path.dart';
import 'package:sshub/features/sftp/presentation/cubit/sftp_cubit.dart';
import 'package:sshub/features/sftp/presentation/widgets/file_menu.dart';
import 'package:sshub/features/sftp/presentation/widgets/sftp_toolbar.dart';
import 'package:sshub/features/sftp/presentation/widgets/transfer_bar.dart';
import 'package:sshub/features/ssh/presentation/cubit/workspace_session.dart';
import 'package:sshub/features/ssh/presentation/widgets/workspace_tab_bar.dart';

class WorkspaceTree extends StatefulWidget {
  final TerminalWorkspaceSession owner;
  const WorkspaceTree({super.key, required this.owner});
  @override
  State<WorkspaceTree> createState() => _TreeState();
}

class _TreeState extends State<WorkspaceTree> {
  SftpCubit get files => widget.owner.files;
  final path = TextEditingController();
  final expanded = <String>{};
  final cache = <String, List<RemoteFile>>{};
  final pending = <String>{};
  String? selected;
  @override
  void initState() {
    super.initState();
    sync(files.state);
  }

  @override
  void dispose() {
    path.dispose();
    super.dispose();
  }

  void sync(SftpState state) {
    if (state.status != SftpStatus.ready || state.busy) return;
    final dir = state.path;
    cache[dir] = state.entries;
    if (selected == dir) return;
    selected = dir;
    path.text = dir;
    var current = dir;
    while (true) {
      expanded.add(current);
      if (current == '/') break;
      final parent = RemotePath.parentOf(current);
      if (!cache.containsKey(parent)) {
        // Keep a usable path even if an ancestor cannot be listed.
        cache[parent] = [
          RemoteFile(
            name: current.split('/').last,
            path: current,
            isDirectory: true,
            isLink: false,
            size: 0,
          ),
        ];
        loadParent(parent);
      }
      current = parent;
    }
  }

  Future<void> loadParent(String dir) async {
    if (!pending.add(dir)) return;
    try {
      final entries = await files.session?.list(dir);
      if (mounted && entries != null && files.state.path != dir) {
        setState(() => cache[dir] = entries);
      }
    } catch (_) {
      /* A traversable parent may not grant listing permission. */
    } finally {
      pending.remove(dir);
    }
  }

  void open(String dir) {
    if (expanded.contains(dir) && dir == files.state.path) {
      setState(() => expanded.remove(dir));
      return;
    }
    setState(() => expanded.add(dir));
    if (dir != files.state.path) files.goToPath(dir);
  }

  Widget row(String dir, int depth, RemoteFile? file, SftpState state) {
    final folder = file?.isDirectory ?? true;
    final active = dir == state.path;
    final isOpen = expanded.contains(dir);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final green = dark ? const Color(0xff62ebbd) : const Color(0xff007358);
    final label = file?.name ?? '/';
    final tile = Material(
      color: active ? green.withValues(alpha: .18) : Colors.transparent,
      borderRadius: BorderRadius.circular(5),
      child: InkWell(
        onTap: folder ? () => open(dir) : null,
        onDoubleTap: folder
            ? null
            : () => changeInlineEditor(context, widget.owner, file!),
        child: SizedBox(
          height: 31,
          child: Row(
            children: [
              SizedBox(
                width: (depth * 14.0).clamp(0, 80),
                child: depth == 0
                    ? null
                    : const Align(
                        alignment: Alignment.centerRight,
                        child: VerticalDivider(width: 13),
                      ),
              ),
              SizedBox(
                width: 21,
                child: folder
                    ? InkWell(
                        onTap: () => isOpen
                            ? setState(() => expanded.remove(dir))
                            : open(dir),
                        child: Icon(
                          isOpen
                              ? Icons.keyboard_arrow_down
                              : Icons.keyboard_arrow_right,
                          size: 17,
                        ),
                      )
                    : null,
              ),
              Icon(
                folder
                    ? Icons.folder_rounded
                    : label.endsWith('.json')
                    ? LucideIcons.braces
                    : LucideIcons.fileText,
                size: folder ? 20 : 16,
                color: folder
                    ? (active ? green : const Color(0xff61b8f9))
                    : label.endsWith('.json')
                    ? Colors.orange
                    : null,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Tooltip(
                  message: dir,
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: active ? green : null,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (file == null) return tile;
    final writable = !state.readOnly && !state.busy && state.transfer == null;
    final currentEditor = widget.owner.editor?.file.path;
    final editing =
        currentEditor == dir || currentEditor?.startsWith('$dir/') == true;
    Future<void> mutate(
      Future<void> Function(BuildContext, RemoteFile, SftpCubit) action,
    ) async {
      await action(context, file, files);
      final parent = RemotePath.parentOf(dir);
      if (mounted && parent != files.state.path) await loadParent(parent);
    }

    Widget item(
      String label,
      IconData icon,
      VoidCallback? run, {
      bool danger = false,
    }) => MenuItemButton(
      leadingIcon: Icon(
        icon,
        size: 16,
        color: danger && run != null
            ? Theme.of(context).colorScheme.error
            : null,
      ),
      onPressed: run,
      child: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          color: danger && run != null
              ? Theme.of(context).colorScheme.error
              : null,
        ),
      ),
    );
    return MenuAnchor(
      key: ValueKey(dir),
      consumeOutsideTap: false,
      menuChildren: [
        item(
          folder ? '打开目录' : '打开编辑器',
          folder ? LucideIcons.folderOpen : LucideIcons.filePen,
          () => folder
              ? open(dir)
              : changeInlineEditor(context, widget.owner, file),
        ),
        item('下载', LucideIcons.download, () => files.download(file)),
        if (state.readOnly)
          item('允许更改', LucideIcons.lockOpen, files.toggleReadOnly),
        item(
          '重命名',
          LucideIcons.pencil,
          writable && !editing ? () => mutate(renameRemoteFile) : null,
        ),
        item(
          '授权',
          LucideIcons.shieldCheck,
          writable ? () => mutate(editRemotePermissions) : null,
        ),
        item(
          '删除',
          LucideIcons.trash2,
          writable && !editing ? () => mutate(deleteRemoteFile) : null,
          danger: true,
        ),
      ],
      builder: (context, controller, child) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTapDown: (details) {
          controller.open(position: details.localPosition);
        },
        child: child,
      ),
      child: tile,
    );
  }

  Iterable<(String, int, RemoteFile?)> nodes(
    String dir,
    int depth,
    RemoteFile? file,
    SftpState state,
  ) sync* {
    yield (dir, depth, file);
    if (!expanded.contains(dir) || depth >= 128) return;
    for (final entry in cache[dir] ?? const <RemoteFile>[]) {
      if (!state.showHidden &&
          entry.isHidden &&
          state.path != entry.path &&
          !state.path.startsWith('${entry.path}/')) {
        continue;
      }
      if (entry.isDirectory) {
        yield* nodes(entry.path, depth + 1, entry, state);
      } else {
        yield (entry.path, depth + 1, entry);
      }
    }
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<SftpCubit, SftpState>(
    bloc: files,
    listener: (context, s) {
      sync(s);
      if (s.status == SftpStatus.ready &&
          (s.errorMessage != null || s.noticeMessage != null)) {
        showAppSnackBar(
          context,
          s.errorMessage ?? s.noticeMessage!,
          success: s.errorMessage == null,
        );
        files.clearMessages();
      }
    },
    builder: (context, s) {
      final ready = s.status == SftpStatus.ready;
      final items = ready
          ? nodes('/', 0, null, s).toList()
          : const <(String, int, RemoteFile?)>[];
      Widget button(IconData icon, String tip, VoidCallback? action) =>
          IconButton(
            tooltip: tip,
            icon: Icon(icon, size: 16),
            constraints: const BoxConstraints.tightFor(width: 30, height: 32),
            padding: EdgeInsets.zero,
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: action,
          );
      return Column(
        children: [
          SizedBox(
            height: 48,
            child: Row(
              children: [
                const SizedBox(width: 12),
                const Icon(LucideIcons.folder, size: 18),
                const SizedBox(width: 7),
                const Expanded(
                  child: Text(
                    '远程文件',
                    maxLines: 1,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
                button(
                  LucideIcons.refreshCw,
                  '刷新目录',
                  ready && !s.busy
                      ? () {
                          for (final dir in expanded.toList()) {
                            if (dir != s.path) loadParent(dir);
                          }
                          files.refresh();
                        }
                      : null,
                ),
                button(
                  LucideIcons.upload,
                  s.readOnly ? '只读模式 · 请先解锁' : '上传文件',
                  ready && !s.readOnly && !s.busy
                      ? () => files.upload(
                          confirmOverwrite: (name) =>
                              confirmSftpOverwrite(context, name),
                        )
                      : null,
                ),
                button(
                  LucideIcons.folderUp,
                  s.readOnly ? '上传文件夹 · 请先解锁' : '上传文件夹',
                  ready && !s.readOnly && !s.busy
                      ? () => files.uploadFolder(
                          includeAll: true,
                          confirmOverwrite: (name) =>
                              confirmSftpOverwrite(context, name, folder: true),
                        )
                      : null,
                ),
                button(
                  s.readOnly ? LucideIcons.lock : LucideIcons.lockOpen,
                  s.readOnly ? '允许更改' : '切换为只读',
                  ready ? files.toggleReadOnly : null,
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (ready)
            Padding(
              padding: const EdgeInsets.all(9),
              child: TextField(
                controller: path,
                onSubmitted: (value) {
                  FocusScope.of(context).unfocus();
                  files.goToPath(value);
                  path.text = s.path;
                },
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 9,
                  ),
                  border: const OutlineInputBorder(),
                  suffixIconConstraints: const BoxConstraints(maxHeight: 32),
                  suffixIcon: button(
                    s.showHidden ? LucideIcons.eyeOff : LucideIcons.eye,
                    s.showHidden ? '隐藏点文件' : '显示点文件',
                    files.toggleHidden,
                  ),
                ),
              ),
            ),
          if (s.busy) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: ready
                ? ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    itemCount: items.length,
                    itemBuilder: (_, i) {
                      final (dir, depth, file) = items[i];
                      return row(dir, depth, file, s);
                    },
                  )
                : Center(
                    child: s.status == SftpStatus.connecting
                        ? const CircularProgressIndicator()
                        : TextButton(
                            onPressed: files.connect,
                            child: Text(
                              '${s.errorMessage ?? "SFTP 连接失败"} · 重试',
                            ),
                          ),
                  ),
          ),
          const Divider(height: 1),
          if (s.transfer != null || s.queue.isNotEmpty || s.paused.isNotEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: 380,
                child: TransferBar(
                  transfer: s.transfer,
                  queue: s.queue,
                  paused: s.paused,
                  cubit: files,
                ),
              ),
            )
          else
            const SizedBox(
              height: 40,
              child: Row(
                children: [
                  SizedBox(width: 14),
                  Icon(LucideIcons.arrowUpDown, size: 15),
                  SizedBox(width: 10),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '传输：0 个任务  ·  0 B/s',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    },
  );
}
