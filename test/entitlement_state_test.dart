import 'package:erebrus_vpn/auth/entitlement_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('EntitlementState.fromJson parses no subscription', () {
    final ent = EntitlementState.fromJson({
      'status': 'none',
      'entitled': false,
    });
    expect(ent.entitled, isFalse);
    expect(ent.status, 'none');
    expect(ent.planLabel, 'Free');
  });

  test('EntitlementState.fromJson parses the default Personal workspace', () {
    // What gateway.erebrus.io returns for a normal signed-in account.
    final ent = EntitlementState.fromJson({
      'entitled': true,
      'status': 'active',
      'source': 'org',
      'plan_id': 'personal.basic',
      'org_member': true,
      'trial_retired': true,
      'nft_gating': false,
      'connection_limit_enforced': false,
      'max_saved_configs': null,
    });
    expect(ent.entitled, isTrue);
    expect(ent.source, 'org');
    expect(ent.orgMember, isTrue);
    expect(ent.periodEnd, isNull);
  });

  test('EntitlementState.fromJson still parses a legacy trial row', () {
    final end = DateTime.utc(2026, 7, 5, 12);
    final ent = EntitlementState.fromJson({
      'status': 'active',
      'entitled': true,
      'plan_id': 'personal.pro',
      'capability_tier': 'pro',
      'source': 'trial',
      'current_period_end': end.toIso8601String(),
    });
    expect(ent.entitled, isTrue);
    expect(ent.planId, 'personal.pro');
    expect(ent.source, 'trial');
    expect(ent.planLabel, 'Personal · Pro');
    expect(ent.capabilityTier, 'pro');
    expect(ent.periodEnd, end);
  });

  test('EntitlementState.fromJson parses rank source', () {
    final ent = EntitlementState.fromJson({
      'status': 'active',
      'entitled': true,
      'source': 'rank',
      'plan_id': 'business.launch',
    });
    expect(ent.source, 'rank');
    expect(ent.entitled, isTrue);
  });

  test('daysRemaining counts down to zero', () {
    final ent = EntitlementState(
      entitled: true,
      planId: 'business.launch',
      source: 'trial',
      periodEnd: DateTime.now().toUtc().add(
        const Duration(days: 10, hours: 12),
      ),
    );
    expect(ent.daysRemaining, 10);
  });
}
