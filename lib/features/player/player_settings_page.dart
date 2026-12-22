import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme/meimei_palette.dart';
import '../../state/player_settings_store.dart';

class PlayerSettingsPage extends StatelessWidget {
  const PlayerSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = MeimeiPalette.of(context);
    final settings = context.watch<PlayerSettingsStore>();

    return Scaffold(
      backgroundColor: colors.bgPrimary,
      appBar: AppBar(
        title: const Text('播放设置'),
        backgroundColor: colors.bgPrimary,
        foregroundColor: colors.textPrimary,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _sectionCard(
            colors,
            children: [
              SwitchListTile(
                title: Text(
                  '硬件加速',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  '使用 GPU / 解码芯片播放。若花屏、绿屏可关闭。\n下次起播生效。',
                  style: TextStyle(color: colors.textSecondary, fontSize: 12),
                ),
                value: settings.hardwareAcceleration,
                activeThumbColor: colors.accent,
                onChanged: (v) async {
                  await settings.setHardwareAcceleration(v);
                  if (!v) {
                    await settings.setHardwareDecoder('no');
                  } else if (settings.hardwareDecoder == 'no') {
                    await settings.setHardwareDecoder('auto');
                  }
                },
              ),
              const Divider(height: 1),
              ListTile(
                title: Text(
                  '硬件解码器',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  kHardwareDecoders[settings.hardwareDecoder] ??
                      settings.hardwareDecoder,
                  style: TextStyle(color: colors.textSecondary, fontSize: 12),
                ),
                trailing: Icon(Icons.chevron_right, color: colors.textTertiary),
                onTap: () => _pickDecoder(context, settings),
              ),
              if (!kIsWeb && Platform.isAndroid) ...[
                const Divider(height: 1),
                ListTile(
                  title: Text(
                    'Android 渲染器',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    kAndroidRenderers[settings.androidRenderer] ??
                        settings.androidRenderer,
                    style:
                        TextStyle(color: colors.textSecondary, fontSize: 12),
                  ),
                  trailing:
                      Icon(Icons.chevron_right, color: colors.textTertiary),
                  onTap: () => _pickRenderer(context, settings),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          _sectionCard(
            colors,
            children: [
              SwitchListTile(
                title: Text(
                  '低内存模式',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  '减小播放缓冲（约 15MB），弱机更稳，弱网可能更易卡顿。\n下次起播生效。',
                  style: TextStyle(color: colors.textSecondary, fontSize: 12),
                ),
                value: settings.lowMemoryMode,
                activeThumbColor: colors.accent,
                onChanged: settings.setLowMemoryMode,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _sectionCard(MeimeiPalette colors, {required List<Widget> children}) {
    return Card(
      color: colors.bgCard,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }

  Future<void> _pickDecoder(
    BuildContext context,
    PlayerSettingsStore settings,
  ) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) {
        final colors = MeimeiPalette.of(ctx);
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final e in kHardwareDecoders.entries)
                ListTile(
                  title: Text(e.value),
                  trailing: settings.hardwareDecoder == e.key
                      ? Icon(Icons.check, color: colors.accent)
                      : null,
                  onTap: () => Navigator.pop(ctx, e.key),
                ),
            ],
          ),
        );
      },
    );
    if (picked != null) await settings.setHardwareDecoder(picked);
  }

  Future<void> _pickRenderer(
    BuildContext context,
    PlayerSettingsStore settings,
  ) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) {
        final colors = MeimeiPalette.of(ctx);
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final e in kAndroidRenderers.entries)
                ListTile(
                  title: Text(e.value),
                  trailing: settings.androidRenderer == e.key
                      ? Icon(Icons.check, color: colors.accent)
                      : null,
                  onTap: () => Navigator.pop(ctx, e.key),
                ),
            ],
          ),
        );
      },
    );
    if (picked != null) await settings.setAndroidRenderer(picked);
  }
}
