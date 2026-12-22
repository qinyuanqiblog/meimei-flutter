import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dlna_dart/dlna.dart';

/// Unicast SSDP M-SEARCH fallback.
///
/// Many routers drop multicast (239.255.255.250), so normal discovery finds
/// nothing. Sending M-SEARCH straight to each host's UDP 1900 still works
/// as long as the devices can reach each other (no AP isolation).
///
/// Responses are fed into [onMessage] (e.g. `DeviceManager.onMessage`).
Future<void> unicastSsdpScan({
  required List<String> targets,
  required void Function(String message) onMessage,
  Duration wait = const Duration(seconds: 5),
  bool Function()? isCancelled,
}) async {
  if (targets.isEmpty) return;

  final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  final sub = socket.listen((event) {
    if (event != RawSocketEvent.read) return;
    while (true) {
      final d = socket.receive();
      if (d == null) break;
      try {
        onMessage(String.fromCharCodes(d.data).trim());
      } catch (_) {}
    }
  }, onError: (_) {});

  const stList = [
    'urn:schemas-upnp-org:device:MediaRenderer:1',
    'urn:schemas-upnp-org:service:AVTransport:1',
    'upnp:rootdevice',
  ];

  List<int> packet(String st, String host) => utf8.encode(
        'M-SEARCH * HTTP/1.1\r\n'
        'HOST: $host:1900\r\n'
        'ST: $st\r\n'
        'MX: 2\r\n'
        'MAN: "ssdp:discover"\r\n\r\n',
      );

  try {
    // Two rounds: UDP can be lost on busy Wi-Fi.
    for (var round = 0; round < 2; round++) {
      var sent = 0;
      for (final ip in targets) {
        if (isCancelled?.call() ?? false) return;
        final addr = InternetAddress(ip);
        for (final st in stList) {
          try {
            socket.send(packet(st, ip), addr, 1900);
          } catch (_) {}
        }
        // Don't flood the Wi-Fi: small pause every few hosts.
        if (++sent % 12 == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
      }
      await Future<void>.delayed(Duration(milliseconds: round == 0 ? 800 : 0));
    }
    await Future<void>.delayed(wait);
  } finally {
    await sub.cancel();
    socket.close();
  }
}

/// Every host in the local /24 subnets (excluding this phone and .0/.255).
Future<List<String>> localSubnetHosts() async {
  final addrs = await localIpv4Addresses();
  final out = <String>{};
  for (final a in addrs) {
    final raw = a.rawAddress;
    if (raw.length != 4) continue;
    // Skip cellular-ish / VPN ranges that are clearly not a home LAN.
    final isPrivate = raw[0] == 10 ||
        (raw[0] == 172 && raw[1] >= 16 && raw[1] <= 31) ||
        (raw[0] == 192 && raw[1] == 168);
    if (!isPrivate) continue;
    for (var i = 1; i <= 254; i++) {
      if (i == raw[3]) continue;
      out.add('${raw[0]}.${raw[1]}.${raw[2]}.$i');
    }
  }
  return out.toList();
}

bool isValidIpv4(String s) {
  final m = RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$').firstMatch(s);
  if (m == null) return false;
  return [for (var i = 1; i <= 4; i++) int.parse(m.group(i)!)]
      .every((n) => n >= 0 && n <= 255);
}
