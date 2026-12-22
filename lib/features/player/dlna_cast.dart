import 'dart:async';

import 'package:dlna_dart/dlna.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/multicast_lock.dart';
import 'dlna_unicast_scan.dart';

/// Discover DLNA MediaRenderers and push a playable URL.
Future<void> showDlnaCastSheet(
  BuildContext context, {
  required String videoUrl,
  required String title,
  VoidCallback? onCastStarted,
}) async {
  await MulticastLock.acquire();

  final searcher = DLNAManager();
  DeviceManager? dlna;
  StreamSubscription<Map<String, DLNADevice>>? subscription;
  Timer? emptyTimer;
  final devices = <String, DLNADevice>{};
  var searching = true;
  var timedOut = false;
  var seeded = false;
  var scanning = false;
  var cancelled = false;

  void applyDevices(
    Map<String, DLNADevice> list,
    void Function(VoidCallback fn) setModal,
  ) {
    setModal(() {
      devices
        ..clear()
        ..addEntries(list.entries.where((e) => _isCastable(e.value)));
      if (devices.isNotEmpty) {
        searching = false;
        timedOut = false;
        emptyTimer?.cancel();
      }
    });
  }

  try {
    dlna = await searcher.start();
  } catch (e) {
    await MulticastLock.release();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('无法开始搜索：$e')),
      );
    }
    return;
  }

  if (!context.mounted) {
    searcher.stop();
    await MulticastLock.release();
    return;
  }

  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFF1A1A1A),
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setModal) {
          subscription ??= dlna!.devices.stream.listen((list) {
            if (!ctx.mounted) return;
            applyDevices(list, setModal);
          });

          // Seed once after first frame — never setState during build.
          if (!seeded) {
            seeded = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!ctx.mounted) return;
              final existing = dlna?.deviceList;
              if (existing != null && existing.isNotEmpty) {
                applyDevices(Map<String, DLNADevice>.from(existing), setModal);
              }
            });
          }

          emptyTimer ??= Timer(const Duration(seconds: 12), () {
            if (!ctx.mounted || scanning) return;
            setModal(() {
              if (devices.isEmpty) {
                searching = false;
                timedOut = true;
              }
            });
          });

          void toast(String msg) {
            if (!context.mounted) return;
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(msg)));
          }

          /// Unicast M-SEARCH fallback (works when multicast is filtered).
          Future<void> runScan(List<String> targets, String emptyHint) async {
            if (scanning) return;
            final dm = dlna;
            if (dm == null) return;
            if (targets.isEmpty) {
              toast('未获取到本机局域网 IP，请确认已连接 Wi‑Fi');
              return;
            }
            emptyTimer?.cancel();
            setModal(() {
              scanning = true;
              searching = true;
              timedOut = false;
            });
            try {
              await unicastSsdpScan(
                targets: targets,
                onMessage: (m) {
                  dm.onMessage(m);
                },
                isCancelled: () => cancelled || !ctx.mounted,
              );
              // Let in-flight device description fetches finish.
              await Future<void>.delayed(const Duration(seconds: 2));
            } catch (e) {
              toast('扫描失败：$e');
            }
            scanning = false;
            if (!ctx.mounted) return;
            setModal(() {
              searching = false;
              if (devices.isEmpty) timedOut = true;
            });
            if (devices.isEmpty) toast(emptyHint);
          }

          Future<void> scanSubnet() async {
            await runScan(
              await localSubnetHosts(),
              '扫描完成，未发现 DLNA 设备，请试试「系统投屏」',
            );
          }

          Future<void> manualIp() async {
            final controller = TextEditingController();
            final ip = await showDialog<String>(
              context: ctx,
              builder: (dctx) => AlertDialog(
                backgroundColor: const Color(0xFF252525),
                title: const Text(
                  '输入电视 IP',
                  style: TextStyle(color: Colors.white, fontSize: 16),
                ),
                content: TextField(
                  controller: controller,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    hintText: '例如 192.168.1.100',
                    hintStyle: TextStyle(color: Colors.white38),
                  ),
                  onSubmitted: (v) => Navigator.pop(dctx, v.trim()),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dctx),
                    child: const Text('取消'),
                  ),
                  TextButton(
                    onPressed: () =>
                        Navigator.pop(dctx, controller.text.trim()),
                    child: const Text('连接'),
                  ),
                ],
              ),
            );
            controller.dispose();
            if (ip == null || ip.isEmpty) return;
            if (!isValidIpv4(ip)) {
              toast('IP 格式不正确');
              return;
            }
            await runScan([ip], '$ip 没有 DLNA 响应，请试试「系统投屏」');
          }

          Future<void> openSystemCast() async {
            final ok = await MulticastLock.openSystemCastSettings();
            if (ok) {
              if (ctx.mounted) Navigator.pop(ctx);
            } else {
              toast('无法打开系统投屏，请在系统设置中查找「投屏 / 屏幕镜像」');
            }
          }

          Future<void> retrySearch() async {
            setModal(() {
              searching = true;
              timedOut = false;
              devices.clear();
            });
            emptyTimer?.cancel();
            emptyTimer = Timer(const Duration(seconds: 12), () {
              if (!ctx.mounted || scanning) return;
              setModal(() {
                if (devices.isEmpty) {
                  searching = false;
                  timedOut = true;
                }
              });
            });
            try {
              await searcher.stop();
              dlna = await searcher.start();
              await subscription?.cancel();
              subscription = dlna!.devices.stream.listen((list) {
                if (!ctx.mounted) return;
                applyDevices(list, setModal);
              });
            } catch (e) {
              if (!ctx.mounted) return;
              setModal(() {
                searching = false;
                timedOut = true;
              });
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('重新搜索失败：$e')),
                );
              }
            }
          }

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    '无线投屏',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    '请保持手机与电视在同一 Wi‑Fi，并关闭 VPN / 访客网络',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 280),
                    child: devices.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.symmetric(vertical: 28),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (searching || scanning) ...[
                                    const CircularProgressIndicator(
                                      color: Color(0xFFFB7299),
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      scanning ? '正在扫描局域网…' : '正在搜索设备…',
                                      style: const TextStyle(
                                        color: Colors.white70,
                                      ),
                                    ),
                                  ] else if (timedOut) ...[
                                    const Icon(
                                      Icons.cast_connected,
                                      color: Colors.white38,
                                      size: 36,
                                    ),
                                    const SizedBox(height: 12),
                                    const Text(
                                      '未发现可投屏设备',
                                      style: TextStyle(color: Colors.white70),
                                    ),
                                    const SizedBox(height: 6),
                                    const Text(
                                      '电视可能未开启 DLNA，或路由器屏蔽了组播。\n'
                                      '可尝试「扫描网段」「输入 IP」或「系统投屏」',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: Colors.white38,
                                        fontSize: 12,
                                        height: 1.4,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          )
                        : ListView(
                            shrinkWrap: true,
                            children: [
                              for (final entry in devices.entries)
                                ListTile(
                                  leading: const Icon(
                                    Icons.cast_connected,
                                    color: Colors.white70,
                                  ),
                                  title: Text(
                                    entry.value.info.friendlyName,
                                    style: const TextStyle(color: Colors.white),
                                  ),
                                  subtitle: Text(
                                    _deviceTypeName(entry.value.info.deviceType),
                                    style: const TextStyle(
                                      color: Colors.white54,
                                      fontSize: 12,
                                    ),
                                  ),
                                  onTap: () async {
                                    try {
                                      await entry.value.setUrl(
                                        videoUrl,
                                        title: title,
                                      );
                                      await entry.value.play();
                                      onCastStarted?.call();
                                      if (ctx.mounted) Navigator.pop(ctx);
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              '已投屏至 ${entry.value.info.friendlyName}',
                                            ),
                                          ),
                                        );
                                      }
                                    } catch (e) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(
                                            content: Text('投屏失败：$e'),
                                          ),
                                        );
                                      }
                                    }
                                  },
                                ),
                            ],
                          ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 4,
                    runSpacing: 0,
                    children: [
                      TextButton.icon(
                        onPressed: scanning ? null : retrySearch,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const Text('重新搜索'),
                      ),
                      TextButton.icon(
                        onPressed: scanning ? null : scanSubnet,
                        icon: const Icon(Icons.wifi_find, size: 18),
                        label: const Text('扫描网段'),
                      ),
                      TextButton.icon(
                        onPressed: scanning ? null : manualIp,
                        icon: const Icon(Icons.edit, size: 18),
                        label: const Text('输入 IP'),
                      ),
                      TextButton.icon(
                        onPressed: openSystemCast,
                        icon: const Icon(Icons.screen_share, size: 18),
                        label: const Text('系统投屏'),
                      ),
                    ],
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('关闭'),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );

  cancelled = true;
  emptyTimer?.cancel();
  await subscription?.cancel();
  searcher.stop();
  await MulticastLock.release();
}

bool _isCastable(DLNADevice device) {
  final type = device.info.deviceType;
  if (type.contains('MediaRenderer')) return true;
  return device.info.serviceList.any((service) {
    final id = '${service['serviceId']}';
    final st = '${service['serviceType']}';
    return id.contains('AVTransport') || st.contains('AVTransport');
  });
}

String _deviceTypeName(String deviceType) {
  final parts = deviceType.split(':');
  return parts.length > 3 ? parts[3] : deviceType;
}
