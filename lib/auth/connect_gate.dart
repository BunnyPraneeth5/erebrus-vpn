/// Client-side pre-check before asking the gateway for a VPN config.
///
/// The gateway is the authority: `GET /api/v2/subscriptions` reports
/// `entitled=true` for any active workspace membership (every account gets a
/// Personal workspace), and provisioning answers 402/403 with a code when it
/// refuses. This gate only avoids a pointless round-trip and explains *why*
/// the user cannot connect yet. There is no trial and no NFT gating any more,
/// so nothing here may point the user at one.
enum ConnectGateResult {
  /// Let the connect go to the gateway.
  allowed,

  /// No session — the user must sign in.
  signedOut,

  /// The plan is still being fetched (or has never been fetched).
  loading,

  /// The plan fetch failed and nothing cached says the user is entitled.
  loadFailed,

  /// The gateway answered and the account has no active workspace.
  notEntitled,

  /// A private org node the account has no membership for.
  privateNodeNoAccess,
}

/// Inputs the gate needs, kept plain so it can be unit-tested without GetX.
class ConnectGateInput {
  const ConnectGateInput({
    required this.signedIn,
    required this.loading,
    required this.loadedOnce,
    required this.entitled,
    this.error,
    this.isAdmin = false,
    this.nodeIsPrivate = false,
    this.hasPrivateNodeAccess = false,
  });

  final bool signedIn;

  /// A subscription fetch is in flight.
  final bool loading;

  /// At least one subscription fetch succeeded for this session.
  final bool loadedOnce;

  /// Last known `entitled` value from the gateway.
  final bool entitled;

  /// Message from the last failed fetch, if it failed.
  final String? error;
  final bool isAdmin;
  final bool nodeIsPrivate;

  /// The account is a member of the private node's org (or of any org when the
  /// node list cannot tell).
  final bool hasPrivateNodeAccess;
}

ConnectGateResult evaluateConnectGate(ConnectGateInput i) {
  if (!i.signedIn) return ConnectGateResult.signedOut;
  if (i.isAdmin || i.entitled) return ConnectGateResult.allowed;
  // Private org nodes are reachable through that org's membership even when the
  // subscription view has not caught up.
  if (i.nodeIsPrivate && i.hasPrivateNodeAccess) {
    return ConnectGateResult.allowed;
  }
  if (i.loading) return ConnectGateResult.loading;
  final hasError = i.error != null && i.error!.isNotEmpty;
  if (hasError) return ConnectGateResult.loadFailed;
  if (!i.loadedOnce) return ConnectGateResult.loading;
  if (i.nodeIsPrivate) return ConnectGateResult.privateNodeNoAccess;
  return ConnectGateResult.notEntitled;
}

/// User-facing copy for a blocked connect. `null` for [ConnectGateResult.allowed].
String? connectGateMessage(ConnectGateResult r) => switch (r) {
  ConnectGateResult.allowed => null,
  ConnectGateResult.signedOut => 'Sign in to connect',
  ConnectGateResult.loading => 'Checking your plan…',
  ConnectGateResult.loadFailed =>
    "Couldn't load your plan — check your connection and tap Connect to retry",
  ConnectGateResult.notEntitled =>
    'VPN access needs a workspace — check erebrus.io',
  ConnectGateResult.privateNodeNoAccess =>
    'Accept your workspace invite to connect to private org nodes',
};
