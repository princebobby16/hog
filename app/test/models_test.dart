import 'dart:convert';

import 'package:app/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Proc.fromJson', () {
    final p = Proc.fromJson(
      jsonDecode(
            '{"pid":4480,"name":"chrome.exe","memoryUsage":292468736,'
            '"cpuUsage":5,"createdAt":1797978077623,"protected":false}',
          )
          as Map<String, Object?>,
    );
    expect(p.pid, 4480);
    expect(p.name, 'chrome.exe');
    expect(p.memory, 292468736);
    expect(p.cpu, 5.0); // sent without a decimal point
    expect(p.createdAt, 1797978077623);
    expect(p.protected, isFalse);
    expect(p.toTarget(), {'pid': 4480, 'createdAt': 1797978077623});
  });

  test('formatBytes', () {
    expect(formatBytes(0), '0 B');
    expect(formatBytes(1023), '1023 B');
    expect(formatBytes(1024), '1 KB');
    expect(formatBytes(870 << 20), '870 MB');
    expect(formatBytes((1 << 30) - 1), '1.0 GB'); // not 1024 MB
    expect(formatBytes(1536 * 1024 * 1024), '1.5 GB');
  });

  test('counts', () {
    expect(plural(1, 'file', 'files'), '1 file');
    expect(plural(214, 'file', 'files'), '214 files');
    expect(plural(8214, 'file', 'files'), '8,214 files');
    expect(formatCount(1234567), '1,234,567');
  });
}
