import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meimei_application/core/adaptive/form_factor.dart';

void main() {
  test('phone compact portrait', () {
    final ff = resolveFormFactor(
      size: const Size(390, 844),
      orientation: Orientation.portrait,
      platform: TargetPlatform.android,
    );
    expect(ff, AppFormFactor.phone);
  });

  test('tablet by shortest side', () {
    final ff = resolveFormFactor(
      size: const Size(800, 1200),
      orientation: Orientation.portrait,
      platform: TargetPlatform.android,
    );
    expect(ff, AppFormFactor.tablet);
  });

  test('tv leanback override', () {
    final ff = resolveFormFactor(
      size: const Size(390, 844),
      orientation: Orientation.portrait,
      platform: TargetPlatform.android,
      leanback: true,
    );
    expect(ff, AppFormFactor.tv);
  });

  test('large landscape heuristic tv', () {
    final ff = resolveFormFactor(
      size: const Size(1920, 1080),
      orientation: Orientation.landscape,
      platform: TargetPlatform.android,
    );
    expect(ff, AppFormFactor.tv);
  });

  test('desktop host', () {
    final ff = resolveFormFactor(
      size: const Size(1280, 800),
      orientation: Orientation.landscape,
      platform: TargetPlatform.windows,
    );
    expect(ff, AppFormFactor.desktop);
  });
}
