import 'package:erebrus_vpn/auth/connect_gate.dart';
import 'package:flutter_test/flutter_test.dart';

ConnectGateResult gate({
  bool signedIn = true,
  bool loading = false,
  bool loadedOnce = true,
  bool entitled = false,
  String? error,
  bool isAdmin = false,
  bool nodeIsPrivate = false,
  bool hasPrivateNodeAccess = false,
}) => evaluateConnectGate(
  ConnectGateInput(
    signedIn: signedIn,
    loading: loading,
    loadedOnce: loadedOnce,
    entitled: entitled,
    error: error,
    isAdmin: isAdmin,
    nodeIsPrivate: nodeIsPrivate,
    hasPrivateNodeAccess: hasPrivateNodeAccess,
  ),
);

void main() {
  test('signed out asks the user to sign in, whatever is cached', () {
    expect(gate(signedIn: false), ConnectGateResult.signedOut);
    expect(gate(signedIn: false, entitled: true), ConnectGateResult.signedOut);
    expect(
      connectGateMessage(ConnectGateResult.signedOut),
      'Sign in to connect',
    );
  });

  test('a fetch in flight or never completed reads as loading', () {
    expect(gate(loading: true, loadedOnce: false), ConnectGateResult.loading);
    expect(gate(loadedOnce: false), ConnectGateResult.loading);
    expect(gate(loading: true, error: 'x'), ConnectGateResult.loading);
  });

  test('a failed fetch with nothing cached offers a retry', () {
    final r = gate(loadedOnce: false, error: 'timeout');
    expect(r, ConnectGateResult.loadFailed);
    expect(connectGateMessage(r), contains("Couldn't load your plan"));
  });

  test('a failed refresh does not block a cached entitlement', () {
    expect(gate(entitled: true, error: 'offline'), ConnectGateResult.allowed);
  });

  test('a successful answer of entitled=false points at a workspace', () {
    final r = gate();
    expect(r, ConnectGateResult.notEntitled);
    expect(
      connectGateMessage(r),
      'VPN access needs a workspace — check erebrus.io',
    );
  });

  test('entitled and admin accounts are allowed', () {
    expect(gate(entitled: true), ConnectGateResult.allowed);
    expect(gate(isAdmin: true), ConnectGateResult.allowed);
  });

  test('private node: membership allows, otherwise the invite message', () {
    expect(
      gate(nodeIsPrivate: true, hasPrivateNodeAccess: true),
      ConnectGateResult.allowed,
    );
    final r = gate(nodeIsPrivate: true);
    expect(r, ConnectGateResult.privateNodeNoAccess);
    expect(connectGateMessage(r), contains('invite'));
  });

  test('no gate message ever mentions a trial', () {
    for (final r in ConnectGateResult.values) {
      expect(
        connectGateMessage(r)?.toLowerCase() ?? '',
        isNot(contains('trial')),
      );
    }
  });
}
