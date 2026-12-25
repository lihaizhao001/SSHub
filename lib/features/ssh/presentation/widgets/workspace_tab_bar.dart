import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:sshub/core/theme/app_theme.dart';
import 'package:sshub/core/theme/server_colors.dart';
import 'package:sshub/core/widgets/app_menu.dart';
import 'package:sshub/features/sftp/domain/entities/remote_file.dart';
import 'package:sshub/features/ssh/presentation/cubit/workspace_session.dart';
import 'package:sshub/features/ssh/presentation/cubit/workspace_sessions_cubit.dart';

class WorkspaceTabBar extends StatelessWidget {
  final VoidCallback onNewTab;
  final bool desktop;
  const WorkspaceTabBar({
    super.key,
    required this.onNewTab,
    this.desktop = false,
  });

  static const height = 44.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return BlocBuilder<WorkspaceSessionsCubit, WorkspaceSessionsState>(
      builder: (context, state) {
        final sessions = context.read<WorkspaceSessionsCubit>();
        return Container(
          height: height,
          width: double.infinity,
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: scheme.outlineVariant),
              bottom: BorderSide(color: scheme.outlineVariant),
            ),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                for (var index = 0; index < state.sessions.length; index++) ...[
                  if (index > 0) const SizedBox(width: 6),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      border: desktop && index == state.activeIndex
                          ? const Border(
                              bottom: BorderSide(
                                color: Color(0xff51dbac),
                                width: 2,
                              ),
                            )
                          : null,
                    ),
                    child: SizedBox(
                      height: height,
                      child: _Tab(
                        session: state.sessions[index],
                        index: index,
                        selected: index == state.activeIndex,
                        onTap: () => sessions.setActive(index),
                        onClose: () => closeWorkspaceTab(
                          context,
                          sessions,
                          state.sessions[index],
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 6),
                IconButton(
                  tooltip: sessions.isFull
                      ? "Tab limit reached"
                      : "New session (Ctrl+Shift+T)",
                  icon: const Icon(LucideIcons.plus, size: 20),
                  onPressed: sessions.isFull ? null : onNewTab,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Tab extends StatelessWidget {
  final WorkspaceSession session;
  final int index;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onClose;

  const _Tab({
    required this.session,
    required this.index,
    required this.selected,
    required this.onTap,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final (IconData, String) kind = switch (session) {
      TerminalWorkspaceSession() => (
        LucideIcons.terminal,
        session.server.label,
      ),
      FileWorkspaceSession() => (LucideIcons.folder, session.server.label),
      FileViewerWorkspaceSession(:final file) => (
        LucideIcons.fileText,
        file.name,
      ),
    };
    return _TabChrome(
      session: session,
      index: index,
      selected: selected,
      typeIcon: kind.$1,
      label: kind.$2,
      onTap: onTap,
      onClose: onClose,
    );
  }
}

// Opens another session to the same server, matching this tab's kind.
void _duplicate(WorkspaceSessionsCubit sessions, WorkspaceSession session) {
  switch (session) {
    case TerminalWorkspaceSession():
      sessions.openTerminal(session.server, focusExisting: false);
    case FileWorkspaceSession():
      sessions.openFiles(session.server, focusExisting: false);
    case FileViewerWorkspaceSession(:final file, :final source):
      sessions.openFileViewer(file, source);
  }
}

Future<void> changeInlineEditor(
  BuildContext context,
  TerminalWorkspaceSession owner,
  RemoteFile? file,
) async {
  final current = owner.editor;
  if (current?.file.path == file?.path || current?.state.saving == true) return;
  if (owner.unsaved && !await _confirmDiscard(context)) return;
  if (!context.mounted || current != owner.editor) return;
  context.read<WorkspaceSessionsCubit>().setEditor(owner, file);
}

Future<void> closeCurrentTab(
  BuildContext context,
  WorkspaceSessionsCubit sessions,
  WorkspaceSession session,
) async {
  if (session is TerminalWorkspaceSession && session.shells.length > 1) {
    sessions.closeShell(session, session.current);
    return;
  }
  await closeWorkspaceTab(context, sessions, session);
}

Future<void> closeWorkspaceTab(
  BuildContext context,
  WorkspaceSessionsCubit sessions,
  WorkspaceSession session,
) async {
  if (session is TerminalWorkspaceSession &&
      session.editor?.state.saving == true) {
    return;
  }
  final hasEdits =
      session is TerminalWorkspaceSession && session.unsaved ||
      sessions.state.sessions.whereType<FileViewerWorkspaceSession>().any(
        (viewer) =>
            viewer.cubit.state.dirty &&
            (viewer == session ||
                session is TerminalWorkspaceSession &&
                    session.openedFiles == viewer.source ||
                session is FileWorkspaceSession &&
                    session.cubit == viewer.source),
      );
  if (hasEdits) {
    final discard = await _confirmDiscard(context);
    if (!discard || !context.mounted) return;
  }
  // The dialog may have shifted indices, so look the tab up again.
  final index = sessions.state.sessions.indexOf(session);
  if (index != -1) sessions.closeSession(index);
}

Future<bool> _confirmDiscard(BuildContext context) async {
  final discard = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text("Discard changes?"),
      content: const Text("This file has edits that have not been saved."),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text("Keep editing"),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(dialogContext).colorScheme.error,
          ),
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text("Discard"),
        ),
      ],
    ),
  );
  return discard ?? false;
}

class _TabChrome extends StatelessWidget {
  final WorkspaceSession session;
  final int index;
  final bool selected;
  final IconData typeIcon;
  final String label;
  final VoidCallback onTap;
  final VoidCallback onClose;

  const _TabChrome({
    required this.session,
    required this.index,
    required this.selected,
    required this.typeIcon,
    required this.label,
    required this.onTap,
    required this.onClose,
  });

  // Right-click on desktop, long-press on touch: both land on the same menu.
  Future<void> _showMenu(BuildContext context, Offset globalPos) {
    final sessions = context.read<WorkspaceSessionsCubit>();
    final onlyTab = sessions.state.sessions.length <= 1;
    return showAppMenu(
      context: context,
      globalPosition: globalPos,
      actions: [
        ContextMenuAction(
          icon: LucideIcons.copyPlus,
          label: "Duplicate",
          onPressed: () => _duplicate(sessions, session),
        ),
        ContextMenuAction(
          icon: LucideIcons.x,
          label: "Close",
          onPressed: () => closeWorkspaceTab(context, sessions, session),
        ),
        // Meaningless with a single tab, so left out rather than disabled.
        if (!onlyTab)
          ContextMenuAction(
            icon: LucideIcons.listX,
            label: "Close others",
            onPressed: () async {
              if (sessions.state.sessions
                      .whereType<TerminalWorkspaceSession>()
                      .any((s) => s != session && s.unsaved) &&
                  !await _confirmDiscard(context)) {
                return;
              }
              if (context.mounted) {
                sessions.closeOthers(sessions.state.sessions.indexOf(session));
              }
            },
          ),
        ContextMenuAction(
          icon: LucideIcons.xCircle,
          label: "Close all",
          onPressed: () async {
            if (sessions.state.sessions
                    .whereType<TerminalWorkspaceSession>()
                    .any((s) => s.unsaved) &&
                !await _confirmDiscard(context)) {
              return;
            }
            if (context.mounted) sessions.closeAll();
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = ServerColors.resolve(session.server.colorValue, scheme);
    final sessions = context.read<WorkspaceSessionsCubit>();
    final switcher = switch (session) {
      TerminalWorkspaceSession() => (
        icon: LucideIcons.folder,
        tip: "Browse files",
        run: () => sessions.openFiles(session.server),
      ),
      FileWorkspaceSession() => (
        icon: LucideIcons.terminal,
        tip: "Open terminal",
        run: () => sessions.openTerminal(session.server),
      ),
      FileViewerWorkspaceSession() => null,
    };

    return Center(
      child: GestureDetector(
        onSecondaryTapDown: (d) => _showMenu(context, d.globalPosition),
        onLongPressStart: (d) => _showMenu(context, d.globalPosition),
        child: Material(
          color: selected ? scheme.surfaceContainerHighest : Colors.transparent,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
            child: Container(
              height: 32,
              padding: const EdgeInsets.only(left: 10, right: 4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                border: Border.all(
                  color: selected
                      ? accent.withValues(alpha: 0.5)
                      : Colors.transparent,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(typeIcon, size: 13, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 120),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: selected
                            ? FontWeight.bold
                            : FontWeight.w500,
                        color: selected
                            ? scheme.onSurface
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  if (switcher != null) ...[
                    IconButton(
                      tooltip: switcher.tip,
                      icon: Icon(switcher.icon, size: 14),
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 24,
                        minHeight: 24,
                      ),
                      color: scheme.onSurfaceVariant,
                      onPressed: switcher.run,
                    ),
                    VerticalDivider(
                      width: 11,
                      indent: 9,
                      endIndent: 9,
                      color: scheme.outlineVariant,
                    ),
                  ],
                  IconButton(
                    tooltip: "Close (Ctrl+Shift+W)",
                    icon: const Icon(LucideIcons.x, size: 14),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 24,
                      minHeight: 24,
                    ),
                    color: scheme.onSurfaceVariant,
                    onPressed: onClose,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
