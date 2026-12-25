import 'package:sshub/features/stats/domain/entities/server_stats.dart';

// Sum interfaces present in both samples. Ignore loopback and counter resets.
class NetworkMeter {
  Map<String, (int, int)> _last = {};
  Duration? _time;
  Map<String, (int, int)> get totals => Map.unmodifiable(_last);
  Map<String, TransferRate> rates = {};
  void reset() {
    _time = null;
    _last = {};
    rates = {};
  }

  ({double rx, double tx})? read(String sample, Duration now) {
    final current = <String, (int, int)>{};
    int rx = 0, tx = 0;
    final seconds = (now - (_time ?? now)).inMicroseconds / 1e6;
    rates = {};
    bool valid = false;
    for (final line in sample.split('\n')) {
      final colon = line.lastIndexOf(':');
      if (colon < 1) continue;
      final name = line.substring(0, colon).trim();
      if (name == 'lo') continue;
      final data = line.substring(colon + 1).trim().split(RegExp(r'\s+'));
      if (data.length < 9) continue;
      final r = int.tryParse(data.first), t = int.tryParse(data[8]);
      if (r == null || t == null || r < 0 || t < 0) continue;
      current[name] = (r, t);
      final prev = _last[name];
      if (prev == null || r < prev.$1 || t < prev.$2) continue;
      rx += r - prev.$1;
      tx += t - prev.$2;
      valid = true;
      if (seconds > 0) {
        rates[name] = (
          rx: (r - prev.$1) / seconds,
          tx: (t - prev.$2) / seconds,
        );
      }
    }
    _time = now;
    _last = current;
    return !valid || seconds <= 0 ? null : (rx: rx / seconds, tx: tx / seconds);
  }
}
