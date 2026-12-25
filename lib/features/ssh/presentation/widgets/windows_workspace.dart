import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:sshub/features/ssh/presentation/cubit/terminal_cubit.dart';
import 'package:sshub/features/ssh/presentation/cubit/workspace_layout.dart';
import 'package:sshub/features/ssh/presentation/cubit/workspace_session.dart';
import 'package:sshub/features/ssh/presentation/widgets/workspace_monitor.dart';
import 'package:sshub/features/ssh/presentation/widgets/workspace_tree.dart';

class WindowsWorkspace extends StatefulWidget {
  final TerminalWorkspaceSession active;
  final Widget tabs, actions, body;
  final VoidCallback palette, toggleSplit;
  const WindowsWorkspace({
    super.key,
    required this.active,
    required this.tabs,
    required this.actions,
    required this.body,
    required this.palette,
    required this.toggleSplit,
  });
  @override
  State<WindowsWorkspace> createState() => _WindowsWorkspaceState();
}

class _WindowsWorkspaceState extends State<WindowsWorkspace> {
  final layout = WorkspaceLayout.instance;
  bool full = false, preferRight = false;
  bool get left => layout.files;
  set left(bool value) => layout.files = value;
  String get id => widget.active.server.id;
  bool get right => layout.enabled(id);
  set right(bool value) => layout.monitors[id] = value;
  double get leftRatio => layout.left;
  set leftRatio(double value) => layout.left = value;
  void save() => unawaited(layout.save());
  Widget handle(bool first, double width) => MouseRegion(
    cursor: SystemMouseCursors.resizeColumn,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: (d) => setState(() {
        if (first) {
          leftRatio = (d.globalPosition.dx / width).clamp(.12, .42);
        } else {
          layout.monitorWidth = (width - d.globalPosition.dx).clamp(
            252.0,
            width * .42,
          );
        }
      }),
      onHorizontalDragEnd: (_) => save(),
      onDoubleTap: () {
        setState(() {
          if (first) {
            leftRatio = .20;
          } else {
            layout.monitorWidth = null;
          }
        });
        save();
      },
      child: const VerticalDivider(width: 6, thickness: 1),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final accent = dark ? const Color(0xff62edbb) : const Color(0xff007358);
    final active = widget.active;
    final server = active.server;
    Widget button(
      IconData icon,
      String label,
      VoidCallback? action, [
      bool on = false,
    ]) => IconButton(
      visualDensity: VisualDensity.compact,
      tooltip: label,
      onPressed: action,
      icon: Icon(icon, size: 18, color: on ? accent : null),
    );
    return Material(
      color: dark ? const Color(0xff111620) : theme.colorScheme.surface,
      child: LayoutBuilder(
        builder: (context, c) {
          final width = c.maxWidth;
          final canShow = width >= 700;
          final both = width >= 945;
          final showLeft =
              !full && canShow && left && (both || !right || !preferRight);
          final showRight =
              !full && canShow && right && (both || !left || preferRight);
          final lw = showLeft
              ? (width * leftRatio)
                    .clamp(
                      216.0,
                      math.min(
                        width * .42,
                        width - 442.0 - (showRight ? 258 : 0),
                      ),
                    )
                    .toDouble()
              : 0.0;
          final rw = showRight
              ? (layout.monitorWidth ?? 300.0)
                    .clamp(252.0, math.min(width * .42, width - 442.0 - lw))
                    .toDouble()
              : 0.0;
          void toggle(bool files) {
            setState(() {
              full = false;
              preferRight = !files;
              if (files) {
                left = !showLeft;
              } else {
                right = !showRight;
              }
            });
            save();
          }

          return Column(
            children: [
              SizedBox(
                height: 44,
                child: Row(
                  children: [
                    const SizedBox(width: 12),
                    Icon(LucideIcons.squareTerminal, color: accent, size: 23),
                    if (width > 740) ...[
                      const SizedBox(width: 7),
                      const Text(
                        'SSHub',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 17,
                        ),
                      ),
                    ],
                    const VerticalDivider(width: 26, indent: 11, endIndent: 11),
                    TextButton.icon(
                      onPressed: () => Navigator.maybePop(context),
                      icon: const Icon(LucideIcons.server, size: 16),
                      label: const Text('服务器'),
                    ),
                    Expanded(child: widget.tabs),
                    if (canShow) ...[
                      button(
                        LucideIcons.panelLeft,
                        '远程文件',
                        () => toggle(true),
                        showLeft,
                      ),
                    ],
                    const SizedBox(width: 8),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: BlocBuilder<TerminalCubit, TerminalState>(
                  bloc: active.cubit,
                  builder: (context, state) {
                    final connected =
                        state is TerminalConnected ||
                        active.shells.any((tab) => tab.terminal.isConnected);
                    Widget waiting() => Center(
                      child: Text(
                        state is TerminalConnecting ? '正在连接…' : '等待终端连接',
                        style: theme.textTheme.bodySmall,
                      ),
                    );
                    return Row(
                      children: [
                        if (showLeft) ...[
                          SizedBox(
                            width: lw,
                            child: connected
                                ? WorkspaceTree(
                                    key: ObjectKey(active),
                                    owner: active,
                                  )
                                : waiting(),
                          ),
                          handle(true, width),
                        ],
                        Expanded(
                          key: const ValueKey('shell'),
                          child: Column(
                            children: [
                              SizedBox(
                                height: 48,
                                child: Row(
                                  children: [
                                    const SizedBox(width: 11),
                                    const Icon(LucideIcons.terminal, size: 18),
                                    const SizedBox(width: 7),
                                    const Text(
                                      '终端',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 15,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        '${server.username}@${server.host}',
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ),
                                    button(
                                      LucideIcons.searchCode,
                                      '命令面板',
                                      widget.palette,
                                    ),
                                    widget.actions,
                                    button(
                                      LucideIcons.columns2,
                                      active.split == null
                                          ? '分屏 · 新建独立 Shell'
                                          : '关闭第二个 Shell',
                                      widget.toggleSplit,
                                      active.split != null,
                                    ),
                                    button(
                                      full
                                          ? LucideIcons.minimize2
                                          : LucideIcons.maximize2,
                                      full ? '恢复布局' : '最大化终端',
                                      () => setState(() => full = !full),
                                    ),
                                    if (canShow)
                                      button(
                                        LucideIcons.activity,
                                        showRight ? '关闭监控面板' : '开启服务器监控',
                                        () => toggle(false),
                                        showRight,
                                      ),
                                    const SizedBox(width: 4),
                                  ],
                                ),
                              ),
                              const Divider(height: 1),
                              Expanded(child: widget.body),
                            ],
                          ),
                        ),
                        if (showRight) ...[
                          handle(false, width),
                          SizedBox(
                            width: rw,
                            child: state is TerminalConnected
                                ? WorkspaceMonitor(
                                    key: ObjectKey(active),
                                    server: server,
                                    seconds: layout.intervals[server.id] ?? 2,
                                    onInterval: (seconds) {
                                      setState(
                                        () => layout.intervals[server.id] =
                                            seconds,
                                      );
                                      save();
                                    },
                                    onClose: () => toggle(false),
                                  )
                                : waiting(),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ),
              const Divider(height: 1),
              _Status(key: ObjectKey(active.cubit), session: active.cubit),
            ],
          );
        },
      ),
    );
  }
}

class _Status extends StatefulWidget {
  final TerminalCubit session;
  const _Status({super.key, required this.session});
  @override
  State<_Status> createState() => _StatusState();
}

class _StatusState extends State<_Status> {
  late final Timer timer;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.session;
    final duration = t.connectedAt == null
        ? Duration.zero
        : DateTime.now().difference(t.connectedAt!);
    String two(int n) => n.toString().padLeft(2, '0');
    final label = switch (t.state) {
      TerminalConnected() => '已连接',
      TerminalConnecting() => '正在连接',
      TerminalReconnecting() => '重连中',
      TerminalFailure() => '连接失败',
      TerminalDisconnected() => '已断开',
    };
    return SizedBox(
      height: 33,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: DefaultTextStyle(
          style: Theme.of(context).textTheme.bodySmall!,
          child: Row(
            children: [
              Icon(
                Icons.circle,
                size: 9,
                color: t.state is TerminalConnected
                    ? const Color(0xff46dca2)
                    : Colors.orange,
              ),
              const SizedBox(width: 8),
              Text(label),
              const VerticalDivider(width: 26, indent: 8, endIndent: 8),
              const Icon(LucideIcons.lock, size: 13),
              const Text('  SSH'),
              if (t.state is TerminalConnected)
                Text(
                  '     会话时长  ${two(duration.inHours)}:${two(duration.inMinutes % 60)}:${two(duration.inSeconds % 60)}',
                ),
              const Spacer(),
              Text(
                'UTF-8      ${t.terminal.viewWidth} × ${t.terminal.viewHeight}',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
