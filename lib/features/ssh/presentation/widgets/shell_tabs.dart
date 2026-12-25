import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:sshub/features/ssh/presentation/cubit/terminal_cubit.dart';
import 'package:sshub/features/ssh/presentation/cubit/workspace_session.dart';
import 'package:sshub/features/ssh/presentation/cubit/workspace_sessions_cubit.dart';

class ShellTabs extends StatelessWidget {
  final TerminalWorkspaceSession owner;
  const ShellTabs({super.key, required this.owner});

  @override
  Widget build(BuildContext context) {
    final tabs = context.read<WorkspaceSessionsCubit>();
    final scheme = Theme.of(context).colorScheme;
    final full = owner.shells.length >= WorkspaceSessionsCubit.maxSessions;
    return SizedBox(
      height: 36,
      child: Row(
        children: [
          Flexible(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final tab in owner.shells)
                    _ShellLabel(
                      key: ObjectKey(tab),
                      tab: tab,
                      selected: owner.current == tab,
                      select: () => tabs.selectShell(owner, tab),
                      close: owner.shells.length > 1
                          ? () => tabs.closeShell(owner, tab)
                          : null,
                    ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: full ? '已达到 Shell 上限' : '新建 Shell',
            onPressed: full ? null : () => tabs.addShell(owner),
            icon: Icon(LucideIcons.plus, size: 17, color: scheme.primary),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}

class _ShellLabel extends StatefulWidget {
  final ShellTab tab;
  final bool selected;
  final VoidCallback select;
  final VoidCallback? close;
  const _ShellLabel({
    super.key,
    required this.tab,
    required this.selected,
    required this.select,
    required this.close,
  });
  @override
  State<_ShellLabel> createState() => _LabelState();
}

class _LabelState extends State<_ShellLabel> {
  void reveal() {
    if (widget.selected) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.selected) {
          Scrollable.ensureVisible(context, alignment: .5);
        }
      });
    }
  }

  @override
  void initState() {
    super.initState();
    reveal();
  }

  @override
  void didUpdateWidget(_ShellLabel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.selected) reveal();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: widget.selected
          ? scheme.primary.withValues(alpha: .10)
          : Colors.transparent,
      child: InkWell(
        onTap: widget.select,
        child: Container(
          height: 36,
          padding: const EdgeInsets.only(left: 12, right: 6),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                width: 2,
                color: widget.selected ? scheme.primary : Colors.transparent,
              ),
            ),
          ),
          child: Row(
            children: [
              BlocBuilder<TerminalCubit, TerminalState>(
                bloc: widget.tab.terminal,
                builder: (_, state) => Icon(
                  Icons.circle,
                  size: 7,
                  color: state is TerminalConnected
                      ? const Color(0xff40cd98)
                      : state is TerminalConnecting ||
                            state is TerminalReconnecting
                      ? Colors.orange
                      : scheme.error,
                ),
              ),
              const SizedBox(width: 7),
              Text(
                'Shell ${widget.tab.number}',
                style: TextStyle(
                  fontSize: 12,
                  color: widget.selected
                      ? scheme.onSurface
                      : scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 6),
              if (widget.close != null)
                IconButton(
                  tooltip: '关闭 Shell ${widget.tab.number}',
                  icon: const Icon(LucideIcons.x, size: 13),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 24,
                    height: 24,
                  ),
                  onPressed: widget.close,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
