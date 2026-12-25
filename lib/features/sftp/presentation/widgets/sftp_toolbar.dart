import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:sshub/features/sftp/presentation/cubit/sftp_cubit.dart';
import 'package:sshub/features/sftp/presentation/widgets/name_prompt_dialog.dart';

// The file browser's app-bar actions, shared by every host of a file session.
// The cubit is passed explicitly so this works from the workspace app bar,
// which sits outside the session's provider.
List<Widget> buildSftpActions(
  BuildContext context,
  SftpCubit cubit,
  SftpState state,
) {
  final scheme = Theme.of(context).colorScheme;
  final busy = state.transfer != null;

  void uploadFile() => cubit.upload(
    confirmOverwrite: (name) => confirmSftpOverwrite(context, name),
  );
  void uploadFolder() => cubit.uploadFolder(
    confirmOverwrite: (name) => confirmSftpOverwrite(context, name),
  );

  final search = IconButton(
    tooltip: state.searching ? "Close search" : "Search this folder",
    icon: Icon(
      LucideIcons.search,
      color: state.searching ? scheme.primary : null,
    ),
    onPressed: cubit.toggleSearch,
  );
  final select = IconButton(
    tooltip: state.selecting ? "Cancel selection" : "Select files",
    icon: Icon(
      LucideIcons.listChecks,
      color: state.selecting ? scheme.primary : null,
    ),
    onPressed: state.selecting ? cubit.exitSelection : cubit.enterSelection,
  );

  if (MediaQuery.sizeOf(context).width < 600) {
    return [
      search,
      select,
      PopupMenuButton<VoidCallback>(
        tooltip: "More actions",
        icon: const Icon(LucideIcons.ellipsisVertical),
        onSelected: (action) => action(),
        itemBuilder: (context) => [
          _menuItem(
            state.showHidden ? LucideIcons.eyeOff : LucideIcons.eye,
            state.showHidden ? "Hide hidden files" : "Show hidden files",
            cubit.toggleHidden,
          ),
          _menuItem(
            state.gridView ? LucideIcons.list : LucideIcons.layoutGrid,
            state.gridView ? "List view" : "Grid view",
            cubit.toggleGridView,
          ),
          _menuItem(
            state.readOnly ? LucideIcons.lockOpen : LucideIcons.lock,
            state.readOnly ? "Allow changes" : "Switch to read-only",
            () => _toggleReadOnly(context, cubit, state),
          ),
          if (!state.readOnly) ...[
            _menuItem(
              LucideIcons.folderPlus,
              "New folder",
              () => _createFolder(context, cubit),
            ),
            _menuItem(
              LucideIcons.fileUp,
              "Upload a file",
              uploadFile,
              enabled: !busy,
            ),
            _menuItem(
              LucideIcons.folderUp,
              "Upload a folder",
              uploadFolder,
              enabled: !busy,
            ),
          ],
          _menuItem(LucideIcons.refreshCw, "Refresh", cubit.refresh),
        ],
      ),
    ];
  }

  return [
    IconButton(
      tooltip: state.showHidden ? "Hide hidden files" : "Show hidden files",
      icon: Icon(state.showHidden ? LucideIcons.eye : LucideIcons.eyeOff),
      onPressed: cubit.toggleHidden,
    ),
    IconButton(
      tooltip: state.gridView ? "List view" : "Grid view",
      icon: Icon(state.gridView ? LucideIcons.list : LucideIcons.layoutGrid),
      onPressed: cubit.toggleGridView,
    ),
    search,
    select,
    IconButton(
      tooltip: state.readOnly ? "Read-only mode is on" : "Changes are allowed",
      icon: Icon(
        state.readOnly ? LucideIcons.lock : LucideIcons.lockOpen,
        color: state.readOnly ? scheme.primary : null,
      ),
      onPressed: () => _toggleReadOnly(context, cubit, state),
    ),
    if (!state.readOnly) ...[
      IconButton(
        tooltip: "New folder",
        icon: const Icon(LucideIcons.folderPlus),
        onPressed: () => _createFolder(context, cubit),
      ),
      IconButton(
        tooltip: "Upload a file",
        icon: const Icon(LucideIcons.fileUp),
        onPressed: busy ? null : uploadFile,
      ),
      IconButton(
        tooltip: "Upload a folder",
        icon: const Icon(LucideIcons.folderUp),
        onPressed: busy ? null : uploadFolder,
      ),
    ],
    IconButton(
      tooltip: "Refresh",
      icon: const Icon(LucideIcons.refreshCw),
      onPressed: cubit.refresh,
    ),
    const SizedBox(width: 4),
  ];
}

PopupMenuItem<VoidCallback> _menuItem(
  IconData icon,
  String label,
  VoidCallback onSelected, {
  bool enabled = true,
}) => PopupMenuItem<VoidCallback>(
  value: onSelected,
  enabled: enabled,
  child: Row(
    children: [Icon(icon, size: 18), const SizedBox(width: 12), Text(label)],
  ),
);

Future<void> _toggleReadOnly(
  BuildContext context,
  SftpCubit cubit,
  SftpState state,
) async {
  if (!state.readOnly) {
    cubit.toggleReadOnly();
    return;
  }
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text("Allow changes?"),
      content: const Text(
        "Uploading, renaming, creating folders and deleting will be turned "
        "on for every server until you switch read-only back on.",
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text("Cancel"),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text("Allow"),
        ),
      ],
    ),
  );
  if (confirmed ?? false) cubit.toggleReadOnly();
}

Future<bool> confirmSftpOverwrite(
  BuildContext context,
  String name, {
  bool folder = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(folder ? "合并文件夹？" : "Replace file?"),
      content: Text(
        folder
            ? '目标已存在“$name”。将上传全部子目录和文件，覆盖同名文件，保留其他文件。'
            : '"$name" already exists here. Uploading replaces it, and the copy on '
                  'the server cannot be recovered.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text("Cancel"),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(dialogContext).colorScheme.error,
          ),
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(folder ? "合并并覆盖" : "Replace"),
        ),
      ],
    ),
  );
  return result ?? false;
}

Future<void> _createFolder(BuildContext context, SftpCubit cubit) async {
  final name = await NamePromptDialog.show(
    context,
    title: "New folder",
    actionLabel: "Create",
  );
  if (name != null) await cubit.createDirectory(name);
}
