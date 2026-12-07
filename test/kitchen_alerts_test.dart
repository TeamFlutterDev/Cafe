import 'package:cafe/core/services/device_settings_service.dart';
import 'package:cafe/features/kitchen/kitchen_alerts.dart';
import 'package:cafe/features/kitchen/widgets/kds_prep_rail.dart';
import 'package:cafe/features/kitchen/widgets/kds_style.dart';
import 'package:cafe/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

KotMaster kot(
  String id, {
  String kind = 'order',
  String status = KotStatus.pending,
  DateTime? createdAt,
  DateTime? seenAt,
  String? reason,
  List<KotItem> items = const [],
}) => KotMaster(
  id: id,
  companyId: 'c',
  billId: 'b',
  kotNumber: id.toUpperCase(),
  status: status,
  createdBy: 'u',
  kind: kind,
  cancelReason: reason,
  seenAt: seenAt,
  createdAt: createdAt,
  items: items,
);

KotItem item(String name, int qty) => KotItem(
  id: 'i-$name',
  kotId: 'k',
  billItemId: 'b-$name',
  itemNameSnapshot: name,
  qty: qty,
);

void main() {
  group('KotMaster cancel fields', () {
    test('reads kind, reason and seen time from a database row', () {
      final k = KotMaster.fromJson({
        'id': 'k1',
        'company_id': 'c',
        'bill_id': 'b',
        'kot_number': 'K0042',
        'kind': 'cancel',
        'cancel_reason': 'Customer cancelled',
        'seen_at': '2026-12-07T10:00:00Z',
        'waiter_id': 'w1',
      });
      expect(k.isCancel, isTrue);
      expect(k.cancelReason, 'Customer cancelled');
      expect(k.seenAt, isNotNull);
      expect(k.waiterId, 'w1');
    });

    test('rows from before the SQL are normal order KOTs', () {
      final k = KotMaster.fromJson({
        'id': 'k1',
        'company_id': 'c',
        'bill_id': 'b',
        'kot_number': 'K1',
      });
      expect(k.isCancel, isFalse);
      expect(k.seenAt, isNull);
    });
  });

  group('computeSlaTier with a late-after setting', () {
    final now = DateTime(2026, 12, 7, 12);
    KotMaster waiting(int minutes) =>
        kot('a', createdAt: now.subtract(Duration(minutes: minutes)));

    test('keeps the old 5 / 10 minute behaviour by default', () {
      expect(computeSlaTier(waiting(4), now), SlaTier.fresh);
      expect(computeSlaTier(waiting(6), now), SlaTier.warn);
      expect(computeSlaTier(waiting(10), now), SlaTier.urgent);
    });

    test('turns red at the configured minutes, amber at half', () {
      expect(computeSlaTier(waiting(7), now, lateMinutes: 15), SlaTier.fresh);
      expect(computeSlaTier(waiting(8), now, lateMinutes: 15), SlaTier.warn);
      expect(computeSlaTier(waiting(14), now, lateMinutes: 15), SlaTier.warn);
      expect(computeSlaTier(waiting(15), now, lateMinutes: 15), SlaTier.urgent);
    });

    test('a finished ticket is never late', () {
      final done = kot(
        'a',
        status: KotStatus.done,
        createdAt: now.subtract(const Duration(minutes: 60)),
      );
      expect(computeSlaTier(done, now, lateMinutes: 15), SlaTier.fresh);
    });

    test('a cancel slip is never "late" (it has its own red style)', () {
      final c = kot(
        'a',
        kind: 'cancel',
        createdAt: now.subtract(const Duration(minutes: 60)),
      );
      expect(computeSlaTier(c, now, lateMinutes: 15), SlaTier.fresh);
    });
  });

  group('aggregateActivePrep', () {
    test('cancel slips are not cooking work', () {
      final prep = aggregateActivePrep([
        kot('a', items: [item('Dosa', 2)]),
        kot('b', kind: 'cancel', items: [item('Dosa', 1)]),
      ]);
      expect(prep.single.name, 'Dosa');
      expect(prep.single.totalQty, 2);
    });
  });

  group('kitchenSoundAsset', () {
    test('maps each choice to its bundled file', () {
      expect(kitchenSoundAsset('Bell'), 'sounds/bell.wav');
      expect(kitchenSoundAsset('Ding-dong'), 'sounds/ding_dong.wav');
      expect(kitchenSoundAsset('Soft chime'), 'sounds/soft_chime.wav');
      expect(kitchenSoundAsset('Alarm'), 'sounds/alarm.wav');
      expect(kitchenSoundAsset('Buzzer'), 'sounds/buzzer.wav');
    });

    test('an unknown choice falls back to the bell', () {
      expect(kitchenSoundAsset('???'), 'sounds/bell.wav');
    });

    test('every choice offered in Settings has a file', () {
      for (final name in [...kKitchenChimeSounds, ...kKitchenCancelSounds]) {
        if (name == 'Same as chime') continue;
        expect(kitchenSoundAsset(name), isNot(equals('sounds/bell.wav')),
            skip: name == 'Bell' ? 'bell is the fallback' : null);
      }
    });

    test('cancel slips use the cancel sound, or the chime when "Same"', () {
      const settings = DeviceSettings(
        kitchenChimeSound: 'Soft chime',
        kitchenCancelSound: 'Buzzer',
      );
      expect(alertSoundAsset(settings, isCancel: false), 'sounds/soft_chime.wav');
      expect(alertSoundAsset(settings, isCancel: true), 'sounds/buzzer.wav');

      final same = settings.copyWith(kitchenCancelSound: 'Same as chime');
      expect(alertSoundAsset(same, isCancel: true), 'sounds/soft_chime.wav');
    });
  });

  group('classifyArrivals', () {
    test('splits new tickets into orders and cancel slips', () {
      final a = classifyArrivals([
        kot('a'),
        kot('b', kind: 'cancel'),
        kot('c'),
      ]);
      expect(a.orders.map((k) => k.id), ['a', 'c']);
      expect(a.cancels.map((k) => k.id), ['b']);
      expect(a.isEmpty, isFalse);
      expect(classifyArrivals(const []).isEmpty, isTrue);
    });
  });

  group('repeat chime', () {
    final t0 = DateTime(2026, 12, 7, 12);

    test('rings again only after the interval', () {
      expect(repeatChimeDue(null, t0), isTrue);
      expect(repeatChimeDue(t0, t0.add(const Duration(seconds: 10))), isFalse);
      expect(repeatChimeDue(t0, t0.add(const Duration(seconds: 20))), isTrue);
    });

    test('only tickets still active and unseen keep ringing', () {
      final active = [
        kot('a'),
        kot('b', seenAt: t0),
        kot('c', status: KotStatus.done),
      ];
      expect(
        stillRinging({'a', 'b', 'c', 'gone'}, active, seenLocally: {}),
        {'a'},
      );
      expect(
        stillRinging({'a'}, active, seenLocally: {'a'}),
        isEmpty,
      );
    });
  });
}
