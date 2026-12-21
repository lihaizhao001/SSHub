import 'dart:convert';

import 'package:sshub/core/app_info.dart';
import 'package:sshub/core/backup/backup_crypto.dart';
import 'package:sshub/features/settings/data/datasources/settings_datasource.dart';
import 'package:sshub/features/settings/data/models/app_settings_model.dart';
import 'package:sshub/features/settings/domain/repositories/backup_repository.dart';
import 'package:sshub/features/snippets/data/datasources/snippet_datasource.dart';
import 'package:sshub/features/snippets/data/models/snippet_model.dart';
import 'package:sshub/features/ssh/data/datasources/server_datasource.dart';
import 'package:sshub/features/ssh/data/models/ssh_server_model.dart';
import 'package:sshub/features/workflows/data/datasources/workflow_datasource.dart';
import 'package:sshub/features/workflows/data/models/workflow_model.dart';

class BackupRepositoryImpl implements BackupRepository {
  final ServerDatasource _serverDs;
  final SettingsDatasource _settingsDs;
  final SnippetDatasource _snippetDs;
  final WorkflowDatasource _workflowDs;

  const BackupRepositoryImpl(
    this._serverDs,
    this._settingsDs,
    this._snippetDs,
    this._workflowDs,
  );

  // Security is device-specific and onboarding is local; neither is backed up.
  static const _deviceOnlySettings = {
    'appLockEnabled',
    'lockPasswordReveal',
    'lockSnippetReveal',
    'lockedTags',
    'autoLockMinutes',
    'blockScreenshots',
    'onboardingComplete',
  };

  @override
  Future<String> export({
    required bool includeServers,
    required bool includeSettings,
    required bool includeSnippets,
    String? passphrase,
  }) async {
    final payload = <String, dynamic>{};

    if (includeServers) {
      final servers = await _serverDs.load();
      // Private keys stay out of backups: the key file already lives on disk,
      // so copying a reusable credential into a portable file is the risk we
      // avoid. Passwords remain, since SSHub is often their only store.
      payload['servers'] = [
        for (final s in servers)
          s.toJson()
            ..['privateKey'] = ''
            ..['passphrase'] = '',
      ];
    }

    if (includeSnippets) {
      final snippets = await _snippetDs.load();
      payload['snippets'] = [for (final s in snippets) s.toJson()];
      final workflows = await _workflowDs.load();
      payload['workflows'] = [for (final w in workflows) w.toJson()];
    }

    if (includeSettings) {
      final settings = (await _settingsDs.load()).toJson()
        ..removeWhere((key, _) => _deviceOnlySettings.contains(key));
      payload['settings'] = settings;
    }

    if (passphrase != null) {
      return BackupCrypto.encrypt(
        jsonEncode(payload),
        passphrase,
        AppInfo.version,
      );
    }
    return const JsonEncoder.withIndent('  ').convert({
      'app': 'sshub',
      'version': AppInfo.version,
      'encrypted': false,
      'data': payload,
    });
  }

  @override
  Future<int> import(String fileContent, String? passphrase) async {
    final Map<String, dynamic> data;
    if (BackupCrypto.isEncrypted(fileContent)) {
      if (passphrase == null) {
        throw const BackupException("This backup is encrypted.");
      }
      data =
          jsonDecode(await BackupCrypto.decrypt(fileContent, passphrase))
              as Map<String, dynamic>;
    } else {
      data =
          (jsonDecode(fileContent) as Map<String, dynamic>)['data']
              as Map<String, dynamic>;
    }

    var count = 0;
    if (data['servers'] != null) {
      final imported = [
        for (final e in data['servers'] as List) e as Map<String, dynamic>,
      ];
      final existing = await _serverDs.load();
      final byId = {for (final s in existing) s.id: s};
      for (final json in imported) {
        final model = SshServerModel.fromJson(json);
        byId[model.id] = model;
      }
      await _serverDs.save(byId.values.toList());
      count = imported.length;
    }

    if (data['snippets'] != null) {
      final imported = [
        for (final e in data['snippets'] as List) e as Map<String, dynamic>,
      ];
      final existing = await _snippetDs.load();
      final byId = {for (final s in existing) s.id: s};
      for (final json in imported) {
        final model = SnippetModel.fromJson(json);
        byId[model.id] = model;
      }
      await _snippetDs.save(byId.values.toList());
    }

    if (data['workflows'] != null) {
      final imported = [
        for (final e in data['workflows'] as List) e as Map<String, dynamic>,
      ];
      final existing = await _workflowDs.load();
      final byId = {for (final w in existing) w.id: w};
      for (final json in imported) {
        final model = WorkflowModel.fromJson(json);
        byId[model.id] = model;
      }
      await _workflowDs.save(byId.values.toList());
    }

    if (data['settings'] != null) {
      final current = (await _settingsDs.load()).toJson();
      final incoming = Map<String, dynamic>.from(
        data['settings'] as Map<String, dynamic>,
      )..removeWhere((key, _) => _deviceOnlySettings.contains(key));
      current.addAll(incoming);
      await _settingsDs.save(AppSettingsModel.fromJson(current));
    }
    return count;
  }
}
