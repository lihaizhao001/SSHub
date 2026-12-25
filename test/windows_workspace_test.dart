import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';
import 'package:file_picker/file_picker.dart' as picker;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sshub/core/di/service_locator.dart';
import 'package:sshub/core/theme/app_theme.dart';
import 'package:sshub/features/settings/domain/entities/app_settings.dart';
import 'package:sshub/features/settings/domain/repositories/settings_repository.dart';
import 'package:sshub/features/settings/presentation/cubit/settings_cubit.dart';
import 'package:sshub/features/sftp/domain/entities/remote_file.dart';
import 'package:sshub/features/sftp/domain/repositories/sftp_repository.dart';
import 'package:sshub/features/sftp/domain/usecases/open_sftp_session.dart';
import 'package:sshub/features/ssh/data/datasources/ssh_client_factory.dart';
import 'package:sshub/features/ssh/domain/entities/ssh_server.dart';
import 'package:sshub/features/ssh/domain/repositories/ssh_connection_repository.dart';
import 'package:sshub/features/ssh/domain/usecases/connect_to_server.dart';
import 'package:sshub/features/ssh/presentation/bloc/server_list_bloc.dart';
import 'package:sshub/features/ssh/presentation/cubit/workspace_layout.dart';
import 'package:sshub/features/ssh/presentation/cubit/workspace_session.dart';
import 'package:sshub/features/ssh/presentation/cubit/workspace_sessions_cubit.dart';
import 'package:sshub/features/ssh/presentation/pages/workspace_page.dart';
import 'package:sshub/features/ssh/presentation/widgets/terminal_session_view.dart';
import 'package:sshub/features/ssh/presentation/widgets/workspace_monitor.dart';
import 'package:sshub/features/stats/presentation/cubit/network_meter.dart';

class _Servers extends Fake implements ServerListBloc {
  @override
  void add(ServerListEvent event) {}
}

class _Settings extends Fake implements SettingsRepository {
  @override
  Future<void> save(AppSettings settings) async {}
}

class _Picker extends picker.FilePickerPlatform {
  final chosen = Completer<String?>();
  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    String? initialDirectory,
    picker.AndroidOptions androidOptions = const picker.AndroidOptions(),
    picker.WindowsOptions windowsOptions = const picker.WindowsOptions(),
    picker.LinuxOptions linuxOptions = const picker.LinuxOptions(),
    picker.WebOptions webOptions = const picker.WebOptions(),
  }) => chosen.future;
}

class _Shell extends Fake implements SshSessionHandle {
  @override
  Stream<String> get output => const Stream.empty();
  @override
  final done = Completer<void>().future;
  @override
  void resize(int width, int height, int pixelWidth, int pixelHeight) {}
  @override
  void write(String data) {}
  @override
  Future<void> close() async {}
}

class _Connect extends Fake implements ConnectToServer {
  @override
  Future<SshSessionHandle> call(SshServer server) async => _Shell();
}

class _Files extends Fake implements SftpSession {
  String? saved;
  (String, String, bool)? uploaded;
  @override
  Future<bool> exists(String path) async => false;
  @override
  Future<void> uploadDirectory(
    String localPath,
    String remoteDir, {
    bool includeAll = false,
    void Function(int)? onProgress,
  }) async {
    uploaded = (localPath, remoteDir, includeAll);
  }

  @override
  Future<Uint8List> readBytes(RemoteFile file, {required int maxBytes}) async =>
      Uint8List.fromList('original'.codeUnits);
  @override
  Future<void> writeBytes(String path, Uint8List bytes) async {
    saved = String.fromCharCodes(bytes);
  }

  @override
  Future<void> close() async {}
  @override
  Future<String> home() async => '/var/www/app';
  @override
  Future<List<RemoteFile>> list(String path) async {
    final names = switch (path) {
      '/' => ['bin', 'etc', 'home', 'opt', 'usr', 'var'],
      '/var' => ['log', 'www'],
      '/var/www' => ['app'],
      '/var/www/app' => [
        'config',
        'public',
        'src',
        'package.json',
        'README.md',
      ],
      _ => ['index.js'],
    };
    return [
      for (final name in names)
        RemoteFile(
          name: name,
          path: path == '/' ? '/$name' : '$path/$name',
          isDirectory: !name.contains('.'),
          isLink: false,
          size: 8,
        ),
    ];
  }
}

class _Open extends Fake implements OpenSftpSession {
  @override
  Future<SftpSession> call(SshServer server) async => _Files();
}

class _Stats extends Fake implements SSHClient {
  int i = 0;
  @override
  bool isClosed = false;
  @override
  void close() {
    isClosed = true;
  }

  @override
  Future<Uint8List> run(
    String command, {
    bool runInPty = false,
    bool stdout = true,
    bool stderr = true,
    Map<String, String>? environment,
  }) async {
    i++;
    return Uint8List.fromList(
      [
        'server',
        'linux',
        'Ubuntu 24.04 LTS',
        '50',
        '1 1 1',
        '4',
        'cpu ${25 * i} 0 0 ${75 * i} 0',
        'MemTotal: 8388608 kB\nMemAvailable: 4800000 kB',
        '/ 85899345920 49821620633',
        '',
        '',
        'eth0: ${i * 1000} 0 0 0 0 0 0 0 ${i * 200}',
      ].join('<<>>').codeUnits,
    );
  }
}

class _Factory extends Fake implements SshClientFactory {
  final clients = <_Stats>[];
  @override
  Future<SSHClient> authenticated(
    SshServer server, {
    String? password,
    String? privateKey,
    String? keyPassphrase,
  }) async {
    final client = _Stats();
    clients.add(client);
    return client;
  }
}

void main() {
  test('Monitor settings persist separately for each server', () async {
    final dir = await Directory.systemTemp.createTemp('sshub-layout-');
    final file = File('${dir.path}/workspace-layout.json');
    addTearDown(() async {
      if (await file.exists()) await file.delete();
      await dir.delete();
    });
    final layout = WorkspaceLayout();
    await layout.load(file);
    layout.monitors['one'] = false;
    layout.intervals['one'] = 30;
    await layout.save();
    final other = WorkspaceLayout();
    await other.load(file);
    expect(other.monitors['one'], isFalse);
    expect(other.intervals['one'], 30);
    expect(other.monitors['two'] ?? other.defaultMonitor, isTrue);
  });
  test('Network rates account for elapsed time, resets and loopback', () {
    final meter = NetworkMeter();
    String sample(int i) =>
        'lo: ${i * 99} 0 0 0 0 0 0 0 0\neth0: $i 0 0 0 0 0 0 0 ${i * 2}';
    expect(meter.read(sample(1), Duration.zero), isNull);
    expect(meter.read(sample(10), const Duration(seconds: 3)), (
      rx: 3.0,
      tx: 6.0,
    ));
    expect(meter.read(sample(1), const Duration(seconds: 4)), isNull);
    meter.reset();
    expect(meter.read(sample(9), const Duration(seconds: 9)), isNull);
  });
  testWidgets('Windows shell, directory navigation, resize and panel controls', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 850);
    addTearDown(tester.view.reset);
    final settings = SettingsCubit(
      _Settings(),
      const AppSettings(sftpReadOnly: false),
    );
    final sessions = WorkspaceSessionsCubit(_Connect(), _Open(), settings);
    final factory = _Factory();
    sl.registerSingleton<SshClientFactory>(factory);
    addTearDown(() async {
      await sessions.close();
      await settings.close();
      await sl.reset();
    });
    const server = SshServer(
      id: 'one',
      label: 'prod-web-01',
      host: '10.0.1.24',
      username: 'deploy',
    );
    sessions.openTerminal(server);
    await tester.pump();
    final active = sessions.state.active! as TerminalWorkspaceSession;
    active.cubit.terminal.write(
      'Welcome to Ubuntu 24.04 LTS\r\n\r\ndeploy@prod-web-01:/var/www/app\$ ls\r\nconfig   public   src   package.json   README.md\r\n',
    );
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          RepositoryProvider<ServerListBloc>.value(value: _Servers()),
          BlocProvider.value(value: settings),
          BlocProvider.value(value: sessions),
        ],
        child: MaterialApp(theme: AppTheme.dark, home: const WorkspacePage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.text('CPU 使用率'), findsOneWidget);
    expect(tester.getSize(find.byType(WorkspaceMonitor)).width, 300);
    final first = factory.clients.single;
    expect(first.i, greaterThanOrEqualTo(2));
    await tester.tap(find.byTooltip('刷新间隔'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<int>, '10 秒'));
    await tester.pumpAndSettle();
    final count = first.i;
    await tester.pump(const Duration(seconds: 6));
    expect(first.i, count);
    await tester.pump(const Duration(seconds: 5));
    expect(first.i, count + 1);
    await tester.drag(find.text('CPU 使用率'), const Offset(0, -540));
    await tester.pumpAndSettle();
    expect(find.text('活跃进程'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭监控并停止采集'));
    await tester.pump();
    expect(first.isClosed, isTrue);
    await tester.pump(const Duration(seconds: 32));
    expect(first.i, count + 1);
    expect(factory.clients.length, 1);
    expect(find.byType(WorkspaceMonitor), findsNothing);
    await tester.tap(find.byTooltip('开启服务器监控'));
    await tester.pump();
    await tester.pump();
    expect(find.text('10s'), findsOneWidget);
    expect(factory.clients.length, 2);
    expect(find.text('src'), findsOneWidget);
    final original = picker.FilePickerPlatform.instance;
    final chooser = _Picker();
    picker.FilePickerPlatform.instance = chooser;
    addTearDown(() => picker.FilePickerPlatform.instance = original);
    await tester.tap(find.byTooltip('上传文件夹'));
    await tester.pump();
    await active.files.goToPath('/var/www/app/src');
    chooser.chosen.complete('D:/project');
    await tester.pump();
    await tester.pump();
    expect((active.files.session as _Files).uploaded, (
      'D:/project',
      '/var/www/app',
      true,
    ));
    await active.files.goToPath('/var/www/app');
    await tester.pump();
    active.files.toggleReadOnly();
    await tester.pump();
    expect(find.byTooltip('上传文件夹 · 请先解锁'), findsOneWidget);
    active.files.toggleReadOnly();
    await tester.pump();
    final barriers = find.byType(ModalBarrier).evaluate().length;
    expect(find.byTooltip('上传文件夹'), findsOneWidget);
    await tester.tap(
      find.text('README.md'),
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(find.text('授权'), findsOneWidget);
    expect(find.text('删除'), findsOneWidget);
    expect(find.byType(ModalBarrier), findsNWidgets(barriers));
    await tester.tap(find.text('Shell 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('README.md'));
    await tester.pump(const Duration(milliseconds: 70));
    await tester.tap(find.text('README.md'));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(find.byTooltip('关闭编辑器'), findsOneWidget);
    final editor = find.widgetWithText(TextField, 'original');
    expect(editor, findsOneWidget);
    expect(
      tester.getCenter(editor).dy,
      lessThan(tester.getCenter(find.byType(TerminalSessionView)).dy),
    );
    await tester.enterText(editor, 'edited');
    await tester.pump();
    await tester.tap(find.byTooltip('新建 Shell'));
    await tester.pump();
    await tester.pump();
    expect(active.shells.length, 2);
    expect(active.selectedShell, 1);
    expect(find.text('edited'), findsOneWidget);
    await tester.tap(find.text('Shell 1'));
    await tester.pump();
    expect(active.selectedShell, 0);
    await tester.tap(find.byTooltip('关闭 Shell 2'));
    await tester.pump();
    expect(active.shells.length, 1);
    await tester.tap(find.byTooltip('保存 (Ctrl+S)'));
    await tester.pump();
    await tester.pump();
    expect((active.files.session as _Files).saved, 'edited');
    await tester.tap(find.byTooltip('关闭编辑器'));
    await tester.pump();
    expect(find.byTooltip('关闭编辑器'), findsNothing);
    await tester.tap(find.text('src'));
    await tester.pump();
    await tester.pump();
    expect(find.text('index.js'), findsOneWidget);
    for (final width in [945.0, 720.0, 1280.0]) {
      tester.view.physicalSize = Size(width, 630);
      await tester.pump();
    }
    await tester.tap(find.byTooltip('最大化终端'));
    await tester.pump();
    expect(find.text('服务器监控'), findsNothing);
    await tester.tap(find.byTooltip('恢复布局'));
    await tester.pump();
    await tester.pump();
    expect(find.text('index.js'), findsOneWidget);
    expect(find.byType(TerminalSessionView), findsOneWidget);
    final previous = factory.clients.last;
    sessions.openTerminal(
      const SshServer(
        username: 'deploy',
        id: 'two',
        label: 'db-02',
        host: '10.0.1.25',
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('deploy@10.0.1.25'), findsOneWidget);
    expect(previous.isClosed, isTrue);
    expect(find.text('2s'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭监控并停止采集'));
    await tester.pump();
    expect(factory.clients.last.isClosed, isTrue);
    sessions.closeSession(1);
    await tester.pump();
    await tester.pump();
    expect(find.text('deploy@10.0.1.24'), findsOneWidget);
    expect(find.text('10s'), findsOneWidget);
    await tester.tap(find.byTooltip('分屏 · 新建独立 Shell'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(TerminalSessionView), findsNWidgets(2));
    await tester.tap(find.byTooltip('关闭第二个 Shell'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(TerminalSessionView), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpWidget(const SizedBox.shrink());
  }, skip: !Platform.isWindows);
}
