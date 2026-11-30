import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../auth/wallet_auth_controller.dart';
import '../theme/app_theme.dart';
import '../theme/premium_widgets.dart';
import '../vpn/singbox_engine.dart';
import '../vpn/vpn_controller.dart';
import '../vpn/vpn_models.dart';
import 'desktop_prefs_storage.dart';
import 'desktop_system_proxy.dart';
import 'platform_capabilities.dart';

/// Tray glyph for the current state. Windows needs `.ico` files; macOS uses a
/// template image when live; Linux takes the PNGs.
String trayIconAsset({required bool connected, required bool windows}) {
  if (windows) {
    return connected
        ? BrandAssets.trayIconWindows
        : BrandAssets.trayIconInactiveWindows;
  }
  return connected ? BrandAssets.trayIcon : BrandAssets.trayIconInactive;
}

/// Pref key: the "still running in the tray" notice was already shown.
const kTrayNoticeShownKey = 'desktop_tray_notice_shown';

/// Menu bar / system tray wrapper for macOS, Windows, and Linux.
class DesktopShell extends StatefulWidget {
  const DesktopShell({super.key, required this.child});

  final Widget child;

  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell> with TrayListener, WindowListener {
  bool? _trayShowsConnected;
  bool _closing = false;
  bool _quitting = false;
  Future<void>? _traySync;
  bool _traySyncAgain = false;

  @override
  void initState() {
    super.initState();
    if (!PlatformCapabilities.supportsTray) return;
    trayManager.addListener(this);
    windowManager.addListener(this);
    _initDesktop();
  }

  Future<void> _initDesktop() async {
    await windowManager.ensureInitialized();
    const options = WindowOptions(
      size: Size(1080, 780),
      minimumSize: Size(760, 620),
      center: true,
      title: 'Erebrus VPN',
    );
    windowManager.waitUntilReadyToShow(options, () async {
      await windowManager.show();
      await windowManager.focus();
    });
    await windowManager.setPreventClose(true);

    await _syncTrayMenu();
  }

  @override
  void dispose() {
    trayManager.removeListener(this);
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onTrayIconMouseDown() async {
    await _showWindow();
  }

  @override
  void onTrayIconRightMouseDown() {
    trayManager.popUpContextMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'connect':
        _toggleConnection();
      case 'open':
        _showWindow();
      case 'hide':
        _hideToTray();
      case 'quit':
        _quit();
    }
  }

  /// Closing the window keeps the tunnel up in the tray. Minimize is left as a
  /// normal minimize: hiding on minimize removed the window from the Windows
  /// taskbar and, with no tray icon, the app looked like it had quit.
  @override
  void onWindowClose() async {
    if (_closing || _quitting) return;
    _closing = true;
    try {
      final quit = await _maybeShowTrayNotice();
      if (quit) {
        await _quit();
      } else {
        await _hideToTray();
      }
    } finally {
      _closing = false;
    }
  }

  /// Shows a one-time explanation the first time the window is closed. Returns
  /// true when the user chose to quit instead.
  Future<bool> _maybeShowTrayNotice() async {
    try {
      if (await DesktopPrefsStorage.read(kTrayNoticeShownKey) == '1') {
        return false;
      }
      await DesktopPrefsStorage.write(kTrayNoticeShownKey, '1');
    } catch (e) {
      debugPrint('[DesktopShell] tray notice pref unavailable: $e');
      return false;
    }
    if (!mounted) return false;
    final where = Platform.isMacOS ? 'menu bar' : 'system tray';
    final quit = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(
          'Erebrus is still running in the $where',
          style: grotesk(size: 17, weight: FontWeight.w600),
        ),
        content: Text(
          'Closing the window keeps your VPN running. Open Erebrus again from '
          'the $where icon, or choose Quit Erebrus there to disconnect and exit.',
          style: grotesk(size: 13.5, color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Quit now'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep running'),
          ),
        ],
      ),
    );
    return quit == true;
  }

  Future<void> _showWindow() async {
    if (Platform.isMacOS) {
      await windowManager.setSkipTaskbar(false);
    }
    if (await windowManager.isMinimized()) {
      await windowManager.restore();
    }
    await windowManager.show();
    await windowManager.focus();
  }

  Future<void> _hideToTray() async {
    await windowManager.hide();
    if (Platform.isMacOS) {
      await windowManager.setSkipTaskbar(true);
    }
  }

  Future<void> _toggleConnection() async {
    if (!Get.isRegistered<VpnController>()) return;
    final vpn = Get.find<VpnController>();
    if (vpn.stage.value == VpnStage.connecting) {
      await vpn.cancelConnect();
      await _syncTrayMenu();
      return;
    }
    if (vpn.isBusy) return;
    final auth = Get.isRegistered<WalletAuthController>()
        ? Get.find<WalletAuthController>()
        : null;
    if (auth != null && !auth.isAuthenticated) {
      await _showWindow();
      await auth.openSignIn();
      return;
    }
    await vpn.toggle();
    await _syncTrayMenu();
  }

  /// Quit from the tray: tear the tunnel down and clear the system proxy
  /// before the process goes, whatever state the connection is in. Each step
  /// is guarded so one failure cannot leave the process running headless.
  Future<void> _quit() async {
    if (_quitting) return;
    _quitting = true;
    try {
      if (Get.isRegistered<VpnController>()) {
        final vpn = Get.find<VpnController>();
        if (vpn.stage.value == VpnStage.connecting) {
          await vpn.cancelConnect();
        }
        if (vpn.isConnected || vpn.stage.value == VpnStage.disconnecting) {
          await vpn.disconnect();
        }
      }
    } catch (e) {
      debugPrint('[DesktopShell] disconnect on quit failed: $e');
    }
    try {
      await DesktopSystemProxy.disable();
    } catch (e) {
      debugPrint('[DesktopShell] proxy reset on quit failed: $e');
    }
    try {
      await trayManager.destroy();
    } catch (_) {}
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  }

  /// Coalesces tray updates: the Obx below schedules one per rebuild, and
  /// overlapping setIcon/setContextMenu calls race on Windows.
  Future<void> _syncTrayMenu() {
    if (_traySync != null) {
      _traySyncAgain = true;
      return _traySync!;
    }
    return _traySync = () async {
      try {
        do {
          _traySyncAgain = false;
          await _applyTrayMenu();
        } while (_traySyncAgain && !_quitting);
      } catch (e) {
        debugPrint('[DesktopShell] tray update failed: $e');
      } finally {
        _traySync = null;
      }
    }();
  }

  Future<void> _applyTrayMenu() async {
    if (_quitting) return;
    if (!Get.isRegistered<VpnController>()) return;
    final vpn = Get.find<VpnController>();
    final stage = vpn.stage.value;
    final transport = vpn.activeTransport.value?.label;
    await _syncTrayIcon(stage);
    final statusLabel = switch (stage) {
      VpnStage.connected => 'Connected${transport != null ? ' · $transport' : ''}',
      VpnStage.connecting => 'Connecting…',
      VpnStage.disconnecting => 'Disconnecting…',
      VpnStage.error => 'Error',
      _ => 'Disconnected',
    };
    final actionLabel = switch (stage) {
      VpnStage.connected => 'Disconnect',
      VpnStage.connecting => 'Cancel',
      _ => 'Connect',
    };

    await trayManager.setToolTip('Erebrus VPN — $statusLabel');
    await trayManager.setContextMenu(Menu(
      items: [
        MenuItem(key: 'status', label: statusLabel, disabled: true),
        MenuItem.separator(),
        MenuItem(key: 'connect', label: actionLabel),
        MenuItem(key: 'open', label: 'Open dashboard'),
        MenuItem(key: 'hide', label: 'Hide to tray'),
        MenuItem.separator(),
        MenuItem(key: 'quit', label: 'Quit Erebrus'),
      ],
    ));
  }

  Future<void> _syncTrayIcon(VpnStage stage) async {
    final connected = stage == VpnStage.connected;
    if (_trayShowsConnected == connected) return;

    if (Platform.isMacOS && connected) {
      // Template icons automatically render black or white to match the
      // current macOS menu-bar appearance.
      await trayManager.setIcon(
        BrandAssets.trayIconTemplate,
        isTemplate: true,
        iconSize: 18,
      );
    } else {
      // The regular glyph is intentionally subdued, making every non-live
      // state visually distinct from an active VPN connection.
      if (Platform.isMacOS) {
        await trayManager.setIcon(
          BrandAssets.trayIconInactive,
          isTemplate: false,
          iconSize: 18,
        );
      } else {
        await trayManager.setIcon(
          trayIconAsset(connected: connected, windows: Platform.isWindows),
          isTemplate: false,
        );
      }
    }
    _trayShowsConnected = connected;
  }

  @override
  Widget build(BuildContext context) {
    if (!PlatformCapabilities.supportsTray) return widget.child;

    return Obx(() {
      if (Get.isRegistered<VpnController>()) {
        Get.find<VpnController>().stage.value;
        Get.find<VpnController>().activeTransport.value;
        WidgetsBinding.instance.addPostFrameCallback((_) => _syncTrayMenu());
      }
      return widget.child;
    });
  }
}
