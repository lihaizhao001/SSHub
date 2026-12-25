import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:sshub/core/logging/app_log.dart';

class WorkspaceLayout {
  static final instance = WorkspaceLayout();
  bool enabled(String id) => monitors[id] ?? defaultMonitor;
  File? _file;
  Future<void> _pending = Future.value();
  double left = .17;
  double? monitorWidth;
  bool files = true, defaultMonitor = true;
  final monitors = <String, bool>{};
  final intervals = <String, int>{};
  Future<void> load([File? source]) async {
    try {
      final file = _file =
          source ??
          File(
            '${(await getApplicationSupportDirectory()).path}/workspace-layout.json',
          );
      if (!await file.exists()) return;
      final m = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      defaultMonitor = m['monitor'] as bool? ?? true;
      monitors.addAll(Map<String, bool>.from(m['monitors'] ?? {}));
      intervals.addAll(
        Map<String, int>.from(m['intervals'] ?? {})
          ..removeWhere((_, v) => ![2, 5, 10, 30].contains(v)),
      );
      left = (m['left'] as num?)?.toDouble().clamp(.12, .42) ?? .17;
      monitorWidth = (m['monitorWidth'] as num?)?.toDouble();
      files = m['files'] as bool? ?? true;
    } catch (e, st) {
      defaultMonitor = false;
      appLog('Could not restore workspace layout', e, st);
    }
  }

  Future<void> save() {
    final file = _file;
    if (file == null) return Future.value();
    final json = jsonEncode({
      'left': left,
      'monitorWidth': monitorWidth,
      'files': files,
      'monitor': defaultMonitor,
      'monitors': monitors,
      'intervals': intervals,
    });
    return _pending = _pending.then((_) async {
      try {
        await file.writeAsString(json, flush: true);
      } catch (e, st) {
        appLog('Could not store workspace layout', e, st);
      }
    });
  }
}
