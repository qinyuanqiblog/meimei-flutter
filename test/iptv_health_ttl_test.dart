import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:meimei_application/data/iptv/iptv_health.dart';
import 'package:meimei_application/data/iptv/iptv_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

IptvChannel _channel(String id, List<String> urls) => IptvChannel(
  id: id,
  name: id,
  lines: [for (final u in urls) IptvLine(url: u, sourceId: 's')],
);

Future<IptvHealth> _loaded(Map<String, List<int>> stored) async {
  SharedPreferences.setMockInitialValues({
    'meimei_iptv_health_v1': jsonEncode(stored),
  });
  final h = IptvHealth(prefs: await SharedPreferences.getInstance());
  await h.load();
  return h;
}

int _ago(Duration d) =>
    DateTime.now().millisecondsSinceEpoch - d.inMilliseconds;

void main() {
  test('TTLs: playable 2 days, failed 12 hours', () {
    expect(IptvHealth.okTtl, const Duration(days: 2));
    expect(IptvHealth.deadTtl, const Duration(hours: 12));
  });

  test('fresh playable line: ok, nothing to probe', () async {
    final c = _channel('a', ['u1']);
    final h = await _loaded({
      'u1': [1, 300, _ago(const Duration(hours: 30))],
    });
    expect(h.statusOf(c), IptvChannelStatus.ok);
    expect(h.needsProbe(c), isFalse);
  });

  test('playable line past 2 days stays ok but is re-probed', () async {
    final c = _channel('a', ['u1']);
    final h = await _loaded({
      'u1': [1, 300, _ago(const Duration(days: 3))],
    });
    // Still shown as playable (no flip back to "检测中…")...
    expect(h.statusOf(c), IptvChannelStatus.ok);
    expect(h.orderLines(c).first.url, 'u1');
    // ...but queued for a background re-check.
    expect(h.needsProbe(c), isTrue);
    expect(h.lineOk('u1'), isNull);
  });

  test('playable line older than the grace period is forgotten', () async {
    final c = _channel('a', ['u1']);
    final h = await _loaded({
      'u1': [1, 300, _ago(const Duration(days: 8))],
    });
    expect(h.statusOf(c), IptvChannelStatus.unknown);
    expect(h.needsProbe(c), isTrue);
  });

  test('failed line: dead within 12 hours, unknown (retried) after', () async {
    final c = _channel('a', ['u1']);
    final young = await _loaded({
      'u1': [0, 0, _ago(const Duration(hours: 11))],
    });
    expect(young.statusOf(c), IptvChannelStatus.dead);
    expect(young.needsProbe(c), isFalse);

    final old = await _loaded({
      'u1': [0, 0, _ago(const Duration(hours: 13))],
    });
    // Must reappear and be probed again, never stay hidden.
    expect(old.statusOf(c), IptvChannelStatus.unknown);
    expect(old.needsProbe(c), isTrue);
  });
}
