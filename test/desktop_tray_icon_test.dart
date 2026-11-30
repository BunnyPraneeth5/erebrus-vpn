import 'dart:io';

import 'package:erebrus_vpn/platform/desktop_shell.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Windows tray uses .ico files for both states', () {
    final on = trayIconAsset(connected: true, windows: true);
    final off = trayIconAsset(connected: false, windows: true);
    expect(on, endsWith('.ico'));
    expect(off, endsWith('.ico'));
    expect(on, isNot(off));
  });

  test('other desktops keep the PNG glyphs', () {
    expect(trayIconAsset(connected: true, windows: false), endsWith('.png'));
    expect(trayIconAsset(connected: false, windows: false), endsWith('.png'));
  });

  test('every tray icon is bundled and declared in pubspec', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    for (final connected in [true, false]) {
      for (final windows in [true, false]) {
        final asset = trayIconAsset(connected: connected, windows: windows);
        expect(File(asset).existsSync(), isTrue, reason: asset);
        expect(pubspec, contains('- $asset'), reason: asset);
      }
    }
  });

  test('Windows .ico files carry a 16px frame', () {
    for (final connected in [true, false]) {
      final bytes = File(
        trayIconAsset(connected: connected, windows: true),
      ).readAsBytesSync();
      // ICONDIR: reserved=0, type=1, count>0; entries are 16 bytes each and
      // width 0 means 256.
      expect(bytes[2], 1);
      final count = bytes[4] | (bytes[5] << 8);
      final widths = [for (var i = 0; i < count; i++) bytes[6 + i * 16]];
      expect(widths, contains(16));
    }
  });
}
