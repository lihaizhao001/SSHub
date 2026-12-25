import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:sshub/core/di/service_locator.dart';
import 'package:sshub/core/format/byte_size.dart';
import 'package:sshub/features/ssh/domain/entities/ssh_server.dart';
import 'package:sshub/features/stats/domain/entities/server_stats.dart';
import 'package:sshub/features/stats/presentation/cubit/server_stats_cubit.dart';
import 'package:sshub/features/stats/presentation/widgets/process_list_sheet.dart';

class WorkspaceMonitor extends StatefulWidget {
  final SshServer server;
  final int seconds;
  final ValueChanged<int> onInterval;
  final VoidCallback onClose;
  const WorkspaceMonitor({
    super.key,
    required this.server,
    required this.seconds,
    required this.onInterval,
    required this.onClose,
  });
  @override
  State<WorkspaceMonitor> createState() => _MonitorState();
}

class _MonitorState extends State<WorkspaceMonitor> {
  late final stats = ServerStatsCubit(
    widget.server,
    sl(),
    seconds: widget.seconds,
  );
  final scroll = ScrollController();
  String nic = '';
  bool byMemory = false;
  @override
  void didUpdateWidget(WorkspaceMonitor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.seconds != widget.seconds) stats.setInterval(widget.seconds);
  }

  final history = <ServerStats>[];
  @override
  void dispose() {
    scroll.dispose();
    stats.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final green = dark ? const Color(0xff61edbf) : const Color(0xff00876a);
    final purple = dark ? const Color(0xffd49aff) : const Color(0xff8843c4);
    final blue = dark ? const Color(0xff59bfff) : const Color(0xff1674c1);
    final amber = dark ? const Color(0xffffbd59) : const Color(0xffad6200);
    return BlocConsumer<ServerStatsCubit, ServerStatsState>(
      bloc: stats,
      listener: (_, state) {
        if (state.stats != null && !state.stale) {
          history.add(state.stats!);
          if (history.length > 60) history.removeAt(0);
        }
      },
      builder: (context, state) {
        final s = state.stats;

        final name = s?.totals.containsKey(nic) == true ? nic : '';
        TransferRate? rate(ServerStats v) =>
            name.isEmpty ? v.traffic : v.rates[name];
        final network = s == null ? null : rate(s);
        final totals = name.isEmpty
            ? s?.totals.values.fold<(int, int)>((
                0,
                0,
              ), (v, n) => (v.$1 + n.$1, v.$2 + n.$2))
            : s?.totals[name];
        final processes = [...?s?.processes];
        if (byMemory) {
          processes.sort((a, b) => b.memPercent.compareTo(a.memPercent));
        }
        final peak = history.fold<double>(
          1024,
          (v, p) => math.max(v, math.max(rate(p)?.rx ?? 0, rate(p)?.tx ?? 0)),
        );
        Widget title(String label, String value, Color color) => Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 10),
          child: Row(
            children: [
              Icon(
                switch (label) {
                  'CPU 使用率' => LucideIcons.cpu,
                  '内存' => LucideIcons.memoryStick,
                  '磁盘' => LucideIcons.hardDrive,
                  'GPU' => LucideIcons.monitor,
                  _ => LucideIcons.activity,
                },
                size: 16,
                color: color,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
              ),
              Text(
                value,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.bold,
                  fontSize: 20,
                ),
              ),
            ],
          ),
        );
        Widget chart(
          Color color,
          double? Function(ServerStats) sample, {
          bool net = false,
        }) => SizedBox(
          height: (MediaQuery.sizeOf(context).height * .115).clamp(72, 132),
          child: Row(
            children: [
              SizedBox(
                width: 40,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final i in [4, 3, 2, 1, 0])
                      FittedBox(
                        child: Text(
                          net
                              ? formatBytes((i * peak / 4).round())
                              : '${25 * i}%',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _Plot(
                    Theme.of(context).dividerColor.withValues(alpha: .40),
                    {
                      color: history.map(sample).toList(),
                      if (net)
                        amber: history
                            .map(
                              (s) =>
                                  rate(s) == null ? null : rate(s)!.tx / peak,
                            )
                            .toList(),
                    },
                  ),
                ),
              ),
            ],
          ),
        );
        String speed(double? v) =>
            v == null ? '—' : '${formatBytes(v.round())}/s';

        String percent(double? value) =>
            value == null ? '—' : '${value.round()}%';
        Color warning(double f, Color base) => f >= .9
            ? Colors.redAccent
            : f >= .8
            ? amber
            : base;
        Widget detail(String l, [String r = '']) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  l,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              if (r.isNotEmpty)
                Flexible(
                  child: Text(
                    r,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
            ],
          ),
        );
        const line = Divider(height: 1);
        return Column(
          children: [
            SizedBox(
              height: 48,
              child: Row(
                children: [
                  const SizedBox(width: 12),
                  Icon(LucideIcons.activity, color: green, size: 20),
                  const SizedBox(width: 9),
                  const Expanded(
                    child: Text(
                      '服务器监控',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                  ),

                  Tooltip(
                    message: state.stale
                        ? '数据已过期'
                        : s == null
                        ? '等待采集'
                        : '实时',
                    child: Icon(
                      Icons.circle,
                      size: 8,
                      color: state.stale
                          ? amber
                          : s == null
                          ? Colors.grey
                          : green,
                    ),
                  ),
                  PopupMenuButton<int>(
                    tooltip: '刷新间隔',
                    onSelected: widget.onInterval,
                    itemBuilder: (_) => [
                      for (final v in [2, 5, 10, 30])
                        CheckedPopupMenuItem(
                          value: v,
                          checked: v == widget.seconds,
                          child: Text('$v 秒'),
                        ),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9,
                      ),
                      child: Row(
                        children: [
                          Text('${widget.seconds}s'),
                          const Icon(Icons.expand_more, size: 16),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭监控并停止采集',
                    visualDensity: VisualDensity.compact,
                    onPressed: widget.onClose,
                    icon: const Icon(LucideIcons.x, size: 18),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: s == null
                  ? Center(
                      child: state.loading
                          ? const CircularProgressIndicator()
                          : TextButton(
                              onPressed: stats.refresh,
                              child: Text('${state.error ?? "无法获取监控"} · 重试'),
                            ),
                    )
                  : Scrollbar(
                      controller: scroll,
                      thumbVisibility: true,
                      child: ScrollConfiguration(
                        behavior: ScrollConfiguration.of(
                          context,
                        ).copyWith(scrollbars: false),
                        child: ListView(
                          controller: scroll,
                          primary: false,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              child: Row(
                                children: [
                                  Icon(
                                    LucideIcons.server,
                                    size: 16,
                                    color: amber,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '${s.os.isEmpty ? s.kernel : s.os} · ${s.cores} 核 / ${formatBytes(s.memTotal)}',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            line,
                            detail(
                              '运行  ${s.uptimeSeconds ~/ 86400} 天 ${s.uptimeSeconds ~/ 3600 % 24} 小时',
                            ),
                            line,
                            Tooltip(
                              message: '最近 1、5、15 分钟的平均负载',
                              child: detail(
                                '平均负载',
                                '${s.load1}   ${s.load5}   ${s.load15}',
                              ),
                            ),
                            line,
                            title(
                              'CPU 使用率',
                              percent(s.cpuPercent),
                              warning((s.cpuPercent ?? 0) / 100, green),
                            ),
                            chart(
                              green,
                              (p) => p.cpuPercent == null
                                  ? null
                                  : p.cpuPercent! / 100,
                            ),
                            detail(
                              '用户  ${percent(s.userCpu)}',
                              '系统  ${percent(s.systemCpu)}',
                            ),
                            line,
                            title(
                              '内存',
                              s.memTotal == 0
                                  ? '—'
                                  : percent(s.memFraction * 100),
                              warning(s.memFraction, purple),
                            ),
                            chart(
                              purple,
                              (p) => p.memTotal == 0 ? null : p.memFraction,
                            ),
                            detail(
                              '${formatBytes(s.memUsed)} / ${formatBytes(s.memTotal)}',
                              s.swapTotal > 0
                                  ? 'Swap ${percent(s.swapFraction * 100)}'
                                  : '',
                            ),
                            line,
                            Row(
                              children: [
                                const Icon(LucideIcons.network, size: 16),
                                const Text(
                                  '  网络',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                const Spacer(),
                                PopupMenuButton<String>(
                                  tooltip: '选择网卡',
                                  onSelected: (v) => setState(() => nic = v),
                                  itemBuilder: (_) => [
                                    for (final n in ['', ...s.totals.keys])
                                      CheckedPopupMenuItem(
                                        value: n,
                                        checked: n == name,
                                        child: Text(n.isEmpty ? '全部网卡' : n),
                                      ),
                                  ],
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 10,
                                    ),
                                    child: Row(
                                      children: [
                                        ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            maxWidth: 110,
                                          ),
                                          child: Text(
                                            name.isEmpty ? '全部网卡' : name,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        const Icon(Icons.expand_more, size: 16),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              spacing: 6,
                              children: [
                                Text(
                                  '↓ ${speed(network?.rx)}',
                                  style: TextStyle(color: blue),
                                ),
                                Text(
                                  '↑ ${speed(network?.tx)}',
                                  style: TextStyle(color: amber),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            chart(
                              blue,
                              (p) =>
                                  rate(p) == null ? null : rate(p)!.rx / peak,
                              net: true,
                            ),
                            if (totals != null && s.totals.isNotEmpty)
                              detail(
                                '累计接收 ${formatBytes(totals.$1)}',
                                '累计发送 ${formatBytes(totals.$2)}',
                              ),
                            line,
                            title('磁盘', '', green),
                            if (s.diskRate case final io?)
                              detail('读 ${speed(io.rx)}', '写 ${speed(io.tx)}'),
                            for (final disk in s.disks) ...[
                              detail(
                                disk.mount,
                                '${formatBytes(disk.used)} / ${formatBytes(disk.total)}',
                              ),
                              Row(
                                children: [
                                  Expanded(
                                    child: LinearProgressIndicator(
                                      value: disk.fraction.clamp(0, 1),
                                      color: warning(disk.fraction, green),
                                      borderRadius: BorderRadius.circular(4),
                                      minHeight: 7,
                                    ),
                                  ),
                                  Text('   ${percent(disk.fraction * 100)}'),
                                ],
                              ),
                              const SizedBox(height: 6),
                            ],
                            if (s.gpu case final gpu?) ...[
                              line,
                              title('GPU', '${gpu.utilPercent}%', purple),
                              detail(
                                '显存',
                                '${gpu.memUsedMb} / ${gpu.memTotalMb} MB',
                              ),
                            ],
                            line,
                            Row(
                              children: [
                                const Text(
                                  '活跃进程',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                const Spacer(),
                                TextButton(
                                  onPressed: () => ProcessListSheet.show(
                                    context,
                                    widget.server,
                                  ),
                                  child: const Text('全部进程 ›'),
                                ),
                              ],
                            ),
                            Row(
                              children: [
                                const Expanded(child: Text('进程名')),
                                const SizedBox(width: 52, child: Text('PID')),
                                for (final mem in [false, true])
                                  InkWell(
                                    onTap: () => setState(() => byMemory = mem),
                                    child: SizedBox(
                                      width: mem ? 64 : 52,
                                      height: 30,
                                      child: Align(
                                        alignment: Alignment.centerRight,
                                        child: Text(
                                          (mem ? '内存' : 'CPU') +
                                              (byMemory == mem ? ' ↓' : ''),
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            for (final proc in processes) ...[
                              line,
                              SizedBox(
                                height: 33,
                                child: DefaultTextStyle.merge(
                                  style: const TextStyle(fontSize: 12),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Tooltip(
                                          message: proc.command,
                                          child: Text(
                                            proc.command,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ),
                                      SizedBox(
                                        width: 52,
                                        child: Text('${proc.pid}'),
                                      ),
                                      SizedBox(
                                        width: 52,
                                        child: Text(
                                          '${proc.cpuPercent}%',
                                          textAlign: TextAlign.right,
                                        ),
                                      ),
                                      SizedBox(
                                        width: 64,
                                        child: Text(
                                          proc.rssKb == null
                                              ? '${proc.memPercent}%'
                                              : formatBytes(proc.rssKb! * 1024),
                                          textAlign: TextAlign.right,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 18),
                          ],
                        ),
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _Plot extends CustomPainter {
  final Color grid;
  final Map<Color, List<double?>> traces;
  _Plot(this.grid, this.traces);
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final pen = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (int i = 0; i <= 8; i++) {
      canvas.drawLine(Offset(w * i / 8, 0), Offset(w * i / 8, h), pen);
    }
    for (int i = 0; i <= 4; i++) {
      canvas.drawLine(Offset(0, h * i / 4), Offset(w, h * i / 4), pen);
    }
    traces.forEach((color, values) {
      Offset? last;
      for (int i = 0; i < values.length; i++) {
        final value = values[i];
        if (value == null) {
          last = null;
          continue;
        }
        final point = Offset(
          w * (60 - values.length + i) / 59,
          h * (1 - value.clamp(0, 1)),
        );
        if (last != null) {
          final fill = Path()
            ..moveTo(last.dx, h)
            ..lineTo(last.dx, last.dy)
            ..lineTo(point.dx, point.dy)
            ..lineTo(point.dx, h)
            ..close();
          canvas.drawPath(
            fill,
            Paint()
              ..shader = LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  color.withValues(alpha: .38),
                  color.withValues(alpha: .03),
                ],
              ).createShader(Offset.zero & size),
          );
          canvas.drawLine(
            last,
            point,
            Paint()
              ..color = color
              ..strokeWidth = 1.7
              ..strokeCap = StrokeCap.round,
          );
        } else {
          canvas.drawCircle(point, 2, Paint()..color = color);
        }
        last = point;
      }
    });
  }

  @override
  bool shouldRepaint(_Plot old) => true;
}
