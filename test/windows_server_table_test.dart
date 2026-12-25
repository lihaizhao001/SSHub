import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sshub/core/theme/app_theme.dart';
import 'package:sshub/features/ssh/data/datasources/reachability_checker.dart';
import 'package:sshub/features/ssh/data/datasources/server_profile.dart';
import 'package:sshub/features/ssh/data/models/ssh_server_model.dart';
import 'package:sshub/features/ssh/domain/entities/ssh_server.dart';
import 'package:sshub/features/ssh/domain/repositories/ssh_repository.dart';
import 'package:sshub/features/ssh/presentation/bloc/server_list_bloc.dart';
import 'package:sshub/features/ssh/presentation/widgets/windows_server_table.dart';

const _a = SshServer(id: 'a', label: 'a', host: 'host-a', username: 'user');

class _Repository extends Fake implements SshRepository {
  final writes = <SshServer>[];
  @override
  Future<List<SshServer>> getServers() async => [
    _a,
    const SshServer(id: 'b', label: 'b', host: 'host-b', username: 'user'),
  ];
  @override
  Future<void> updateServer(SshServer server) async {
    writes.add(server);
  }
}

class _Checker extends ReachabilityChecker {
  final calls = <String>[];
  @override
  Future<bool> isReachable(
    String host,
    int port, {
    Duration timeout = const Duration(seconds: 3),
  }) async {
    calls.add(host);
    return host == 'host-a';
  }
}

void main() {
  test('Selected checks and late profiles respect endpoint edits', () async {
    final repo = _Repository(), checker = _Checker();
    final bloc = ServerListBloc(repo, checker: checker);
    addTearDown(bloc.close);
    bloc.add(ServerListLoaded());
    await bloc.stream.firstWhere((s) => s.status == ServerListStatus.success);
    bloc.add(ServerReachabilityRequested({'a'}));
    final online = await bloc.stream.firstWhere(
      (s) => s.reachability['a'] == Reachability.online,
    );
    expect(checker.calls, ['host-a']);
    expect(online.latency['a'], greaterThanOrEqualTo(0));
    const info = (os: 'Ubuntu', cores: 8, memory: 0, disk: 0);
    bloc.add(ServerUpdated(_a.copyWith(host: 'changed')));
    bloc.add(ServerProfileReceived(_a, info));
    bloc.add(ServerConnected('a'));
    await bloc.stream.firstWhere(
      (s) => s.servers.first.lastConnectedAt != null,
    );
    expect(repo.writes.length, 2);
    expect(repo.writes.last.profile, isNull);
    expect(repo.writes.last.host, 'changed');
    expect(bloc.state.latency, isEmpty);
    expect(checker.calls, ['host-a', 'changed']);
  });

  test('Profile survives storage and clears on endpoint change', () {
    final p = parseServerProfile('os=ubuntu\ncores=4\nkb=1048576\nroot=2048');
    expect(p, (os: 'Ubuntu', cores: 4, memory: 1 << 30, disk: 2 << 20));
    expect(parseServerProfile('unavailable'), isNull);
    final s = SshServer(
      id: 'a',
      host: 'test',
      label: 'test',
      username: 'root',
      profile: p,
    );
    final json = SshServerModel.fromEntity(s).toJson();
    expect(SshServerModel.fromJson(json).profile, p);
    expect(s.copyWith(port: 24).profile, isNull);
    expect(SshServerModel.fromJson(json..remove('profile')).profile, isNull);
  });
  testWidgets('Windows list supports sorting, selection and compact windows', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 850);
    addTearDown(tester.view.reset);
    final focus = FocusNode();
    addTearDown(focus.dispose);
    const names = [
      'web-prod-01',
      'web-prod-02',
      'db-master',
      'db-replica',
      'redis-cache',
      'api-gateway',
      'monitor-01',
      'dev-server',
      'test-node',
      'backup-01',
    ];
    const ms = [23, 28, 12, 16, 35, 128, 44, 63, 0, 39];
    final servers = List.generate(
      10,
      (i) => SshServer(
        id: '$i',
        host: '192.168.${i ~/ 3 + 1}.${101 + i}',
        label: names[i],
        username: 'root',
        profile: i == 8
            ? null
            : (
                os: ['Ubuntu', 'Ubuntu', 'Debian', 'CentOS'][i % 4],
                cores: [8, 4, 16][i % 3],
                memory: [32, 16, 64][i % 3] << 30,
                disk: [96, 48, 256][i % 3] << 30,
              ),
      ),
    );
    final state = ServerListState(
      status: ServerListStatus.success,
      servers: servers,
      reachability: {
        for (final s in servers)
          s.id: s.id == '8' ? Reachability.offline : Reachability.online,
      },
      latency: {
        for (var i = 0; i < 10; i++)
          if (i != 8) '$i': ms[i],
      },
    );
    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('capture'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.dark,
          home: Scaffold(
            body: WindowsServerTable(
              state: state,
              servers: servers,
              tags: const ['dev'],
              tag: null,
              changeTag: (_) {},
              searchFocus: focus,
              searchBinding: 'Ctrl+F',
              search: (_) {},
              add: () {},
              settings: () {},
              palette: () {},
              revealed: false,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('连接'), findsNWidgets(10));
    await tester.tap(find.text('延迟'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('db-master')).dy,
      lessThan(tester.getTopLeft(find.text('web-prod-01')).dy),
    );
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    expect(find.text('已选 10 台'), findsOneWidget);
    await tester.tap(find.text('更多').first);
    await tester.pumpAndSettle();
    expect(find.text('刷新服务器信息'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    for (final width in [1024, 920, 800, 720, 600]) {
      tester.view.physicalSize = Size(width.toDouble(), 700);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
