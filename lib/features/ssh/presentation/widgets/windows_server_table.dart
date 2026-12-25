import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:sshub/core/di/service_locator.dart';
import 'package:sshub/core/widgets/app_snack_bar.dart';
import 'package:sshub/core/widgets/tag_input.dart';
import 'package:sshub/features/help/presentation/pages/help_page.dart';
import 'package:sshub/features/snippets/presentation/pages/snippets_page.dart';
import 'package:sshub/features/ssh/data/datasources/server_profile.dart';
import 'package:sshub/features/ssh/data/datasources/ssh_client_factory.dart';
import 'package:sshub/features/ssh/domain/entities/ssh_server.dart';
import 'package:sshub/features/ssh/presentation/bloc/server_list_bloc.dart';
import 'package:sshub/features/ssh/presentation/widgets/server_card.dart';
import 'package:sshub/features/ssh/presentation/widgets/server_dialog.dart';
import 'package:sshub/features/stats/presentation/widgets/server_stats_sheet.dart';
import 'package:sshub/features/workflows/presentation/pages/workflows_page.dart';
import 'package:uuid/uuid.dart';

part 'windows_server_row.dart';

const _green = Color(0xff35dc83);
const _muted = Color(0xff9da9b9);

enum _Column {
  system('系统', 58),
  latency('延迟', 90),
  name('名称', 128),
  address('地址', 154),
  info('信息', 140);

  final String label;
  final double min;
  const _Column(this.label, this.min);
  bool get sortable => this != system && this != info;
}

class WindowsServerTable extends StatefulWidget {
  final ServerListState state;
  final List<SshServer> servers;
  final List<String> tags;
  final String? tag;
  final ValueChanged<String?> changeTag;
  final FocusNode searchFocus;
  final String searchBinding;
  final ValueChanged<String> search;
  final VoidCallback add, settings, palette;
  final VoidCallback? reveal;
  final bool revealed;
  const WindowsServerTable({
    super.key,
    required this.state,
    required this.servers,
    required this.tags,
    required this.tag,
    required this.changeTag,
    required this.searchFocus,
    required this.searchBinding,
    required this.search,
    required this.add,
    required this.settings,
    required this.palette,
    this.reveal,
    required this.revealed,
  });
  @override
  State<WindowsServerTable> createState() => _TableState();
}

class _TableState extends State<WindowsServerTable> {
  final selected = <String>{};
  final hidden = <_Column>{};
  final delta = <_Column, double>{};
  final search = TextEditingController();
  final horizontal = ScrollController();
  _Column? sort;
  bool reverse = false;
  late final Timer refreshTimer;
  ServerListBloc get bloc => context.read<ServerListBloc>();
  bool get dark => Theme.of(context).brightness == Brightness.dark;
  Color get bar => dark ? const Color(0xff111924) : const Color(0xfff1f5f8);
  Color get line => dark ? const Color(0xff28323e) : const Color(0xffd8e0e6);
  @override
  void initState() {
    super.initState();
    refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (ModalRoute.of(context)?.isCurrent == true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        refresh(widget.servers.map((s) => s.id).toSet());
      }
    });
  }

  @override
  void dispose() {
    refreshTimer.cancel();
    search.dispose();
    horizontal.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(WindowsServerTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    selected.retainAll(widget.servers.map((s) => s.id));
  }

  void refresh(Set<String> ids) {
    if (ids.isNotEmpty) bloc.add(ServerReachabilityRequested(Set.of(ids)));
  }

  int compare(SshServer a, SshServer b) {
    final times = widget.state.latency;
    if (sort == _Column.latency &&
        (times[a.id] == null) != (times[b.id] == null)) {
      return times[a.id] == null ? 1 : -1;
    }
    final result = switch (sort) {
      _Column.name => a.label.toLowerCase().compareTo(b.label.toLowerCase()),
      _Column.address => _hostKey(a.host).compareTo(_hostKey(b.host)),
      _Column.latency => (times[a.id] ?? 0).compareTo(times[b.id] ?? 0),
      _ => 0,
    };
    return result == 0
        ? a.id.compareTo(b.id)
        : reverse
        ? -result
        : result;
  }

  String _hostKey(String host) => host.toLowerCase().replaceAllMapped(
    RegExp('[0-9]+'),
    (m) => m[0]!.padLeft(6, '0'),
  );

  Widget action(IconData icon, String tip, VoidCallback? run) => IconButton(
    tooltip: tip,
    visualDensity: VisualDensity.compact,
    onPressed: run,
    icon: Icon(icon, size: 18),
  );
  Widget top() => ColoredBox(
    color: bar,
    child: SizedBox(
      height: 44,
      child: Row(
        children: [
          const SizedBox(width: 18),
          Container(
            height: 26,
            width: 26,
            decoration: BoxDecoration(
              color: _green,
              borderRadius: BorderRadius.circular(6),
            ),
            child: const Icon(
              LucideIcons.terminal,
              size: 19,
              color: Colors.black,
            ),
          ),
          const SizedBox(width: 10),
          const Text(
            'SSHub',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const Spacer(),
          if (widget.reveal != null)
            action(
              widget.revealed ? LucideIcons.eyeOff : LucideIcons.lock,
              widget.revealed ? '隐藏受保护的服务器' : '显示受保护的服务器',
              widget.reveal,
            ),
          action(LucideIcons.searchCode, '命令面板', widget.palette),
          action(
            LucideIcons.zap,
            '快捷命令',
            () => Navigator.pushNamed(context, SnippetsPage.route),
          ),
          action(
            LucideIcons.workflow,
            '工作流',
            () => Navigator.pushNamed(context, WorkflowsPage.route),
          ),
          action(
            LucideIcons.circleHelp,
            '帮助',
            () => Navigator.pushNamed(context, HelpPage.route),
          ),
          action(LucideIcons.settings, '设置', widget.settings),
          const SizedBox(width: 10),
        ],
      ),
    ),
  );
  Widget group() => PopupMenuButton<String>(
    tooltip: '按分组筛选',
    onSelected: (v) => widget.changeTag(v.isEmpty ? null : v),
    itemBuilder: (_) => [
      for (final t in ['', ...widget.tags])
        CheckedPopupMenuItem(
          value: t,
          checked: t == (widget.tag ?? ''),
          child: Text(t.isEmpty ? '全部分组' : t),
        ),
    ],
    child: Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 11),
      decoration: BoxDecoration(
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 104),
            child: Text(
              widget.tag ?? '全部分组',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13),
            ),
          ),
          const SizedBox(width: 7),
          const Icon(LucideIcons.chevronDown, size: 15),
        ],
      ),
    ),
  );
  Widget columns() => PopupMenuButton<_Column>(
    tooltip: '显示列与重置列宽',
    icon: const Icon(LucideIcons.slidersHorizontal, size: 17),
    onSelected: (col) => setState(() {
      if (col == _Column.name) {
        hidden.clear();
        delta.clear();
      } else if (!hidden.remove(col)) {
        hidden.add(col);
        if (sort == col) sort = null;
      }
    }),
    itemBuilder: (_) => [
      for (final col in _Column.values)
        if (col != _Column.name)
          CheckedPopupMenuItem(
            value: col,
            checked: !hidden.contains(col),
            child: Text(col.label),
          ),
      const PopupMenuDivider(),
      const PopupMenuItem(value: _Column.name, child: Text('恢复默认列宽和显示')),
    ],
  );
  Widget toolbar(double width) {
    final compact = width < 890;
    final chosen = selected.isNotEmpty;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 10 : 20,
        vertical: 14,
      ),
      child: Row(
        children: [
          if (!compact) ...[
            const Text(
              '服务器列表',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
            ),
            const SizedBox(width: 13),
            Text(
              '${widget.servers.length} 台',
              style: const TextStyle(color: _muted),
            ),
            const SizedBox(width: 24),
          ],
          group(),
          const SizedBox(width: 12),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 500),
                child: SizedBox(
                  height: 38,
                  child: TextField(
                    focusNode: widget.searchFocus,
                    controller: search,
                    onChanged: widget.search,
                    style: const TextStyle(fontSize: 14),
                    decoration: InputDecoration(
                      filled: false,
                      isDense: true,
                      hintText: '搜索名称、IP 或标签',
                      hintStyle: const TextStyle(fontSize: 13, color: _muted),
                      prefixIcon: const Icon(LucideIcons.search, size: 17),
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                      enabledBorder: OutlineInputBorder(
                        borderSide: BorderSide(color: line),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      suffixIcon: search.text.isEmpty
                          ? compact
                                ? null
                                : Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      5,
                                      9,
                                      12,
                                      0,
                                    ),
                                    child: Text(
                                      widget.searchBinding,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: _muted,
                                      ),
                                    ),
                                  )
                          : action(LucideIcons.x, '清空搜索', () {
                              search.clear();
                              widget.search('');
                            }),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 9),
          if (chosen && !compact)
            Text(
              '已选 ${selected.length} 台',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          action(
            LucideIcons.refreshCw,
            chosen ? '刷新选中服务器的延迟' : '刷新列表延迟',
            () => refresh(
              chosen ? selected : widget.servers.map((s) => s.id).toSet(),
            ),
          ),
          columns(),
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: widget.add,
            style: FilledButton.styleFrom(
              backgroundColor: _green,
              foregroundColor: const Color(0xff032617),
              padding: const EdgeInsets.symmetric(horizontal: 15),
              minimumSize: const Size(0, 38),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(7),
              ),
            ),
            icon: const Icon(LucideIcons.plus, size: 18),
            label: Text(
              compact ? '新建' : '新建服务器',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Widget footer() {
    int count(Reachability status) => widget.servers
        .where((s) => widget.state.reachability[s.id] == status)
        .length;
    final online = count(Reachability.online),
        offline = count(Reachability.offline),
        other = widget.servers.length - online - offline;
    return ColoredBox(
      color: bar,
      child: SizedBox(
        height: 40,
        child: Row(
          children: [
            const SizedBox(width: 20),
            Text('共 ${widget.servers.length} 台'),
            VerticalDivider(width: 36, indent: 12, endIndent: 12, color: line),
            const Icon(Icons.circle, color: _green, size: 10),
            Text('  $online 台在线     '),
            const Icon(Icons.circle, color: _muted, size: 10),
            Text('  $offline 台离线'),
            if (other > 0) Text('    $other 台待检测'),
            if (selected.isNotEmpty) ...[
              const Spacer(),
              TextButton(
                onPressed: () => setState(selected.clear),
                child: Text('取消选择 (${selected.length})'),
              ),
            ],
            const SizedBox(width: 10),
          ],
        ),
      ),
    );
  }

  Widget heading(_Column col, _Column? next, Map<_Column, double> widths) {
    final active = sort == col;
    return SizedBox(
      width: widths[col],
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: col.sortable
                  ? () => setState(() {
                      reverse = active && !reverse;
                      sort = col;
                    })
                  : null,
              child: Row(
                children: [
                  const SizedBox(width: 9),
                  Text(
                    col.label,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  if (col.sortable)
                    Icon(
                      active
                          ? (reverse
                                ? LucideIcons.arrowDown
                                : LucideIcons.arrowUp)
                          : LucideIcons.chevronsUpDown,
                      size: 14,
                      color: active ? _green : _muted,
                    ),
                ],
              ),
            ),
          ),
          MouseRegion(
            cursor: next == null
                ? MouseCursor.defer
                : SystemMouseCursors.resizeColumn,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragUpdate: next == null
                  ? null
                  : (event) => setState(() {
                      final amount = event.delta.dx
                          .clamp(
                            col.min - widths[col]!,
                            math.max(0, widths[next]! - next.min),
                          )
                          .toDouble();
                      delta[col] = (delta[col] ?? 0) + amount;
                      delta[next] = (delta[next] ?? 0) - amount;
                    }),
              onDoubleTap: () => setState(delta.clear),
              child: VerticalDivider(
                width: 12,
                indent: 12,
                endIndent: 12,
                color: line,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = widget.servers.toList();
    if (sort != null) rows.sort(compare);
    return Material(
      color: dark ? const Color(0xff090e15) : Colors.white,
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          final cols = _Column.values
              .where(
                (col) =>
                    !hidden.contains(col) &&
                    !(width < 915 && col == _Column.info) &&
                    !(width < 690 && col == _Column.system),
              )
              .toList();
          final actions = width < 800 ? 162.0 : 212.0;
          final min = cols.fold<double>(0, (v, col) => v + col.min);
          final tableWidth = math.max(width, min + actions + 46);
          final extra = tableWidth - min - actions - 46;
          const weights = {
            _Column.system: .05,
            _Column.latency: .07,
            _Column.name: .16,
            _Column.address: .12,
            _Column.info: .60,
          };
          final sum = cols.fold<double>(0, (v, col) => v + weights[col]!);
          final widths = {
            for (final col in cols)
              col: math.max(
                col.min,
                col.min + extra * weights[col]! / sum + (delta[col] ?? 0),
              ),
          };
          final actual = widths.values.fold<double>(0, (a, b) => a + b);
          final usable = tableWidth - actions - 46;
          if (actual > usable && actual > min) {
            for (final col in cols) {
              widths[col] =
                  col.min + (widths[col]! - col.min) * extra / (actual - min);
            }
          } else {
            widths[cols.last] = widths[cols.last]! + usable - actual;
          }
          final state = widget.state;
          final loading =
              state.status == ServerListStatus.loading ||
              state.status == ServerListStatus.initial;
          return Column(
            children: [
              top(),
              toolbar(width),
              Expanded(
                child: Scrollbar(
                  controller: horizontal,
                  thumbVisibility: tableWidth > width,
                  notificationPredicate: (n) =>
                      n.metrics.axis == Axis.horizontal,
                  child: SingleChildScrollView(
                    controller: horizontal,
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: tableWidth,
                      child: Column(
                        children: [
                          Container(
                            height: 44,
                            color: bar,
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 46,
                                  child: Checkbox(
                                    tristate: true,
                                    value: selected.isEmpty
                                        ? false
                                        : selected.length == rows.length
                                        ? true
                                        : null,
                                    onChanged: rows.isEmpty
                                        ? null
                                        : (_) => setState(() {
                                            if (selected.length ==
                                                rows.length) {
                                              selected.clear();
                                            } else {
                                              selected.addAll(
                                                rows.map((s) => s.id),
                                              );
                                            }
                                          }),
                                  ),
                                ),
                                for (int i = 0; i < cols.length; i++)
                                  heading(
                                    cols[i],
                                    i + 1 < cols.length ? cols[i + 1] : null,
                                    widths,
                                  ),
                                const Padding(
                                  padding: EdgeInsets.only(left: 16),
                                  child: Text(
                                    '操作',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Divider(color: line, height: 1),
                          Expanded(
                            child: loading
                                ? const Center(
                                    child: CircularProgressIndicator(),
                                  )
                                : state.status == ServerListStatus.failure
                                ? Center(
                                    child: TextButton(
                                      onPressed: () =>
                                          bloc.add(ServerListLoaded()),
                                      child: const Text('加载失败，点击重试'),
                                    ),
                                  )
                                : rows.isEmpty
                                ? Center(
                                    child: Text(
                                      search.text.isNotEmpty ||
                                              widget.tag != null
                                          ? '没有匹配的服务器'
                                          : '暂无可见服务器，点击「新建服务器」添加连接',
                                    ),
                                  )
                                : ListView.builder(
                                    itemCount: rows.length,
                                    itemBuilder: (context, i) {
                                      final s = rows[i];
                                      return _ServerRow(
                                        key: ValueKey(s.id),
                                        server: s,
                                        widths: widths,
                                        tags: widget.tags,
                                        actionWidth: actions,
                                        line: line,
                                        checked: selected.contains(s.id),
                                        check: () => setState(() {
                                          if (!selected.remove(s.id)) {
                                            selected.add(s.id);
                                          }
                                        }),
                                        status:
                                            state.reachability[s.id] ??
                                            Reachability.unknown,
                                        latency: state.latency[s.id],
                                      );
                                    },
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              footer(),
            ],
          );
        },
      ),
    );
  }
}
