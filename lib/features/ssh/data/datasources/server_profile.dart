import 'dart:convert';

import 'package:dartssh2/dartssh2.dart';
import 'package:sshub/features/ssh/domain/entities/ssh_server.dart';

// Read once over an authenticated connection, independent of the shell's cwd.
Future<ServerProfile?> readServerProfile(SSHClient client) async {
  final output = await client
      .run(r'''
awk -F= '/^ID=/{gsub(/"/,"",$2); print "os=" $2; exit}' /etc/os-release
printf 'cores='; nproc || echo 0
awk '/^MemTotal:/{print "kb=" $2}' /proc/meminfo
df -Pk / | awk 'NR==2 {print "root=" $2}'
''', stderr: false)
      .timeout(const Duration(seconds: 10));
  return parseServerProfile(utf8.decode(output, allowMalformed: true));
}

ServerProfile? parseServerProfile(String output) {
  final values = <String, String>{};
  for (final line in const LineSplitter().convert(output)) {
    final parts = line.split('=');
    if (parts.length == 2) values[parts.first] = parts.last.trim();
  }
  int number(String key) =>
      (int.tryParse(values[key] ?? '') ?? 0).clamp(0, 1 << 50);
  final id = values['os']?.toLowerCase() ?? '';
  final os = switch (id) {
    'ubuntu' => 'Ubuntu',
    'debian' => 'Debian',
    'centos' => 'CentOS',
    'rhel' => 'RHEL',
    'fedora' => 'Fedora',
    'rocky' => 'Rocky Linux',
    'almalinux' => 'AlmaLinux',
    'alpine' => 'Alpine',
    'arch' => 'Arch',
    'opensuse-leap' => 'openSUSE',
    _ => id.isEmpty ? '' : 'Linux',
  };
  final cores = number('cores'),
      memory = number('kb') * 1024,
      disk = number('root') * 1024;
  if (os.isEmpty && cores == 0 && memory == 0 && disk == 0) return null;
  return (os: os, cores: cores, memory: memory, disk: disk);
}
