part of 'windows_server_table.dart';

class _ServerRow extends StatefulWidget {
  final SshServer server;
  final Map<_Column, double> widths;
  final List<String> tags;
  final double actionWidth;
  final Color line;
  final bool checked;
  final VoidCallback check;
  final Reachability status;
  final int? latency;
  const _ServerRow({
    super.key,
    required this.server,
    required this.widths,
    required this.tags,
    required this.actionWidth,
    required this.line,
    required this.checked,
    required this.check,
    required this.status,
    required this.latency,
  });
  @override
  State<_ServerRow> createState() => _RowState();
}

class _RowState extends State<_ServerRow> with ServerActions<_ServerRow> {
  @override
  SshServer get server => widget.server;
  bool busy = false;
  Future<void> copyIp() async {
    await Clipboard.setData(ClipboardData(text: server.host));
    if (mounted) showAppSnackBar(context, '已复制地址');
  }

  Future<void> duplicate() async {
    final bloc = context.read<ServerListBloc>();
    final result = await ServerDialog.show(
      context,
      duplicate: true,
      server: SshServer(
        id: const Uuid().v7(),
        label: '${server.label} 副本',
        host: server.host,
        port: server.port,
        username: server.username,
        description: server.description,
        authType: server.authType,
        tags: server.tags,
        colorValue: server.colorValue,
      ),
    );
    if (result != null && !bloc.isClosed) bloc.add(ServerAdded(result));
  }

  Future<void> group() async {
    final bloc = context.read<ServerListBloc>();
    var tags = server.tags;
    final id = server.id;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('移动到分组'),
          content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: TagInput(
                tags: tags,
                suggestions: widget.tags,
                onChanged: (v) => update(() => tags = v),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (saved != true || bloc.isClosed) return;
    final current = bloc.state.servers.where((s) => s.id == id).firstOrNull;
    if (current != null) bloc.add(ServerUpdated(current.copyWith(tags: tags)));
  }

  Future<void> refreshProfile() async {
    if (busy) return;
    final bloc = context.read<ServerListBloc>();
    final source = server;
    setState(() => busy = true);
    try {
      final client = await sl<SshClientFactory>().authenticated(
        source,
        password: source.authType == AuthType.password ? source.password : null,
        privateKey: source.authType == AuthType.key ? source.privateKey : null,
        keyPassphrase: source.passphrase,
      );
      try {
        final info = await readServerProfile(client);
        if (info == null) throw StateError('No profile');
        if (!bloc.isClosed) bloc.add(ServerProfileReceived(source, info));
        if (mounted) showAppSnackBar(context, '已读取服务器信息');
      } finally {
        client.close();
      }
    } catch (_) {
      if (mounted) {
        showAppSnackBar(context, '读取失败，请检查 SSH 连接和登录凭据', success: false);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget menu() => MenuAnchor(
    builder: (context, controller, child) => TextButton(
      onPressed: controller.isOpen ? controller.close : controller.open,
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [Text('更多'), Icon(LucideIcons.ellipsisVertical, size: 14)],
      ),
    ),
    menuChildren: [
      for (final item in <(String, IconData, VoidCallback)>[
        ('复制连接', LucideIcons.copyPlus, duplicate),
        ('复制 IP', LucideIcons.copy, copyIp),
        ('打开文件管理', LucideIcons.folderOpen, browseFiles),
        ('移动到分组', LucideIcons.tags, group),
        ('刷新服务器信息', LucideIcons.refreshCw, refreshProfile),
        (
          '服务器监控',
          LucideIcons.activity,
          () => ServerStatsSheet.show(context, server),
        ),
        ('忘记主机密钥', LucideIcons.keyRound, forgetHostKey),
        ('删除服务器', LucideIcons.trash2, confirmDeleteServer),
      ])
        MenuItemButton(
          leadingIcon: Icon(item.$2, size: 16),
          onPressed: item.$3,
          child: Text(
            item.$1,
            style: TextStyle(
              color: item.$2 == LucideIcons.trash2 ? Colors.redAccent : null,
            ),
          ),
        ),
    ],
  );
  Widget actions() {
    final narrow = widget.actionWidth < 200;
    final style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(narrow ? 44 : 58, 32)),
      padding: WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: narrow ? 4 : 8),
      ),
      foregroundColor: WidgetStatePropertyAll(
        Theme.of(context).colorScheme.onSurface,
      ),
      textStyle: WidgetStatePropertyAll(
        Theme.of(context).textTheme.labelLarge?.copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    return Container(
      width: widget.actionWidth,
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: widget.line)),
      ),
      child: TextButtonTheme(
        data: TextButtonThemeData(style: style),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xff159859),
                foregroundColor: Colors.white,
                minimumSize: Size(narrow ? 48 : 64, 32),
                padding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              onPressed: connectServer,
              child: const Text(
                '连接',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
              ),
            ),
            TextButton(onPressed: editServer, child: const Text('编辑')),
            menu(),
          ],
        ),
      ),
    );
  }

  Widget system() {
    final (icon, color) = switch (server.profile?.os) {
      'Ubuntu' => (FontAwesomeIcons.ubuntu, const Color(0xfff55726)),
      'Debian' => (FontAwesomeIcons.debian, const Color(0xffef2661)),
      'CentOS' => (FontAwesomeIcons.centos, const Color(0xffbe85ff)),
      'RHEL' => (FontAwesomeIcons.redhat, Colors.red),
      'Fedora' => (FontAwesomeIcons.fedora, Colors.blue),
      _ => (FontAwesomeIcons.linux, _muted),
    };
    return server.profile == null
        ? const Icon(LucideIcons.server, size: 21, color: _muted)
        : FaIcon(icon, size: 25, color: color);
  }

  String capacity(int n) => n >= 1 << 40
      ? '${(n / (1 << 40)).toStringAsFixed(1)}T'
      : n < 1 << 30
      ? '${(n / (1 << 20)).round()}M'
      : '${(n / (1 << 30)).round()}G';
  Widget info() {
    final p = server.profile;
    if (busy) {
      return const SizedBox.square(
        dimension: 16,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }
    if (p == null) return const Text('—', style: TextStyle(color: _muted));
    final labels = [
      if (p.os.isNotEmpty) p.os,
      if (p.cores > 0) '${p.cores} 核',
      if (p.memory > 0) '${capacity(p.memory)} 内存',
      if (p.disk > 0) '${capacity(p.disk)} 硬盘',
    ];
    return Tooltip(
      message: '${labels.join(" · ")}（硬盘为根分区容量）',
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            for (final label in labels.take(
              box.maxWidth < 195
                  ? 2
                  : box.maxWidth < 272
                  ? 3
                  : 4,
            ))
              Flexible(
                flex: label.length + 5,
                child: Container(
                  margin: const EdgeInsets.only(right: 7),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: widget.line.withValues(alpha: .48),
                    border: Border.all(color: widget.line),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget latency() {
    final ms = widget.latency;
    final color = widget.status != Reachability.online
        ? _muted
        : (ms ?? 0) >= 100
        ? const Color(0xffffba46)
        : _green;
    return Tooltip(
      message: 'SSH 端口 TCP 连接耗时',
      child: Row(
        children: [
          Icon(Icons.circle, size: 8, color: color),
          const SizedBox(width: 7),
          Flexible(
            child: Text(switch (widget.status) {
              Reachability.online =>
                ms == null
                    ? '在线'
                    : ms == 0
                    ? '<1 ms'
                    : '$ms ms',
              Reachability.offline => '离线',
              Reachability.checking => '检测中',
              _ => '—',
            }, style: TextStyle(fontSize: 13, color: color)),
          ),
        ],
      ),
    );
  }

  Widget cell(_Column c) => switch (c) {
    _Column.system => system(),
    _Column.latency => latency(),
    _Column.name => Tooltip(
      message: [server.label, ...server.tags].join(' · '),
      child: Text(
        server.label,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      ),
    ),
    _Column.address => Row(
      children: [
        Flexible(
          child: Tooltip(
            message: '${server.username}@${server.host}:${server.port}',
            child: Text(
              server.host,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontFamily: 'Consolas', fontSize: 14),
            ),
          ),
        ),
        IconButton(
          tooltip: '复制地址',
          onPressed: copyIp,
          visualDensity: VisualDensity.compact,
          icon: const Icon(LucideIcons.copy, color: _muted, size: 14),
        ),
      ],
    ),
    _Column.info => info(),
  };
  @override
  Widget build(BuildContext context) => Material(
    color: widget.checked ? _green.withValues(alpha: .08) : Colors.transparent,
    child: InkWell(
      onTap: widget.check,
      hoverColor: _green.withValues(alpha: .055),
      child: Container(
        height: 62,
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: widget.line)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 46,
              child: Checkbox(
                value: widget.checked,
                onChanged: (_) => widget.check(),
              ),
            ),
            for (final e in widget.widths.entries)
              SizedBox(
                width: e.value,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onDoubleTap: connectServer,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 9, right: 5),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: cell(e.key),
                    ),
                  ),
                ),
              ),
            actions(),
          ],
        ),
      ),
    ),
  );
}
