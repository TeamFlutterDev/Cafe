import 'package:cafe/models/menu_timing.dart';
import 'package:flutter_test/flutter_test.dart';

MenuSession session(
  String id,
  String start,
  String end, {
  int days = kAllDays,
  bool active = true,
  int order = 0,
}) => MenuSession(
  id: id,
  companyId: 'co',
  name: id,
  startMinute: parseTimeOfDay(start),
  endMinute: parseTimeOfDay(end),
  daysMask: days,
  isActive: active,
  sortOrder: order,
);

// 2026-12-07 is a Monday.
DateTime mon(int h, [int m = 0]) => DateTime(2026, 12, 7, h, m);
DateTime tue(int h, [int m = 0]) => DateTime(2026, 12, 8, h, m);

void main() {
  group('parseTimeOfDay / formatTimeOfDay', () {
    test('reads database time strings', () {
      expect(parseTimeOfDay('07:30:00'), 450);
      expect(parseTimeOfDay('23:59'), 1439);
    });

    test('formats for the database and for people', () {
      expect(formatTimeOfDay(450), '07:30');
      expect(formatTimeOfDay12h(450), '7:30 am');
      expect(formatTimeOfDay12h(13 * 60), '1:00 pm');
      expect(formatTimeOfDay12h(0), '12:00 am');
    });
  });

  group('MenuSession.isActiveAt', () {
    test('same-day window includes start, excludes end', () {
      final s = session('m', '07:00', '11:30');
      expect(s.isActiveAt(mon(6, 59)), isFalse);
      expect(s.isActiveAt(mon(7)), isTrue);
      expect(s.isActiveAt(mon(11, 29)), isTrue);
      expect(s.isActiveAt(mon(11, 30)), isFalse);
    });

    test('a window crossing midnight covers both sides', () {
      final s = session('n', '22:00', '02:00');
      expect(s.crossesMidnight, isTrue);
      expect(s.isActiveAt(mon(22)), isTrue);
      expect(s.isActiveAt(mon(23, 59)), isTrue);
      expect(s.isActiveAt(tue(1, 59)), isTrue);
      expect(s.isActiveAt(tue(2)), isFalse);
      expect(s.isActiveAt(mon(12)), isFalse);
    });

    test('days: after midnight belongs to the day the window started', () {
      // Monday only (bit 0). Monday 23:00 and Tuesday 01:00 are active,
      // Tuesday 23:00 is not.
      final s = session('n', '22:00', '02:00', days: 1);
      expect(s.isActiveAt(mon(23)), isTrue);
      expect(s.isActiveAt(tue(1)), isTrue);
      expect(s.isActiveAt(tue(23)), isFalse);
      expect(s.isActiveAt(mon(1)), isFalse); // Mon 01:00 = Sunday's window
    });

    test('a session off today is inactive', () {
      final s = session('m', '07:00', '11:00', days: 2); // Tuesday only
      expect(s.isActiveAt(mon(8)), isFalse);
      expect(s.isActiveAt(tue(8)), isTrue);
    });

    test('a hidden session is never active', () {
      expect(session('m', '07:00', '11:00', active: false).isActiveAt(mon(8)),
          isFalse);
    });
  });

  group('MenuTimingData', () {
    final morning = session('morning', '07:00', '11:30', order: 1);
    final afternoon = session('afternoon', '12:00', '16:00', order: 2);
    final night = session('night', '19:00', '23:30', order: 3);
    final data = MenuTimingData(
      sessions: [night, morning, afternoon],
      itemSessions: {
        'idli': {'morning'},
        'dosa': {'morning', 'night'},
        'ghost': {'deleted-session'},
      },
    );

    test('an item with no timing is all day and never out of time', () {
      expect(data.isAllDay('coffee'), isTrue);
      expect(data.isOutOfTime('coffee', mon(3)), isFalse);
    });

    test('links to unknown or hidden sessions count as all day', () {
      expect(data.isAllDay('ghost'), isTrue);
      final hidden = MenuTimingData(
        sessions: [session('m', '07:00', '11:00', active: false)],
        itemSessions: {'a': {'m'}},
      );
      expect(hidden.isAllDay('a'), isTrue);
    });

    test('an item is out of time when none of its timings is running', () {
      expect(data.isOutOfTime('idli', mon(8)), isFalse);
      expect(data.isOutOfTime('idli', mon(13)), isTrue);
      expect(data.isOutOfTime('dosa', mon(13)), isTrue);
      expect(data.isOutOfTime('dosa', mon(20)), isFalse);
    });

    test('activeAt is ordered by sort order', () {
      final overlap = MenuTimingData(
        sessions: [
          session('b', '08:00', '12:00', order: 2),
          session('a', '09:00', '10:00', order: 1),
        ],
        itemSessions: const {},
      );
      expect(overlap.activeAt(mon(9, 30)).map((s) => s.id), ['a', 'b']);
    });

    test('grid shows current-timing items and all-day items', () {
      expect(data.visibleInGrid('idli', mon(8)), isTrue);
      expect(data.visibleInGrid('idli', mon(13)), isFalse);
      expect(data.visibleInGrid('coffee', mon(13)), isTrue);
    });

    test('a manual switch changes the grid but not the out-of-time flag', () {
      expect(data.visibleInGrid('dosa', mon(13), pickedSessionId: 'night'),
          isTrue);
      expect(data.visibleInGrid('idli', mon(8), pickedSessionId: 'night'),
          isFalse);
      expect(data.isOutOfTime('dosa', mon(13)), isTrue);
    });

    test('between timings only all-day items show', () {
      expect(data.activeAt(mon(17)), isEmpty);
      expect(data.visibleInGrid('idli', mon(17)), isFalse);
      expect(data.visibleInGrid('coffee', mon(17)), isTrue);
    });

    test('stamp records the running timing and the out-of-time flag', () {
      final inTime = data.stampFor('idli', mon(8));
      expect(inTime.sessionId, 'morning');
      expect(inTime.outOfTime, isFalse);

      final late = data.stampFor('idli', mon(13));
      expect(late.sessionId, 'afternoon');
      expect(late.outOfTime, isTrue);

      final between = data.stampFor('idli', mon(17));
      expect(between.sessionId, isNull);
      expect(between.outOfTime, isTrue);

      final allDay = data.stampFor('coffee', mon(8));
      expect(allDay.sessionId, 'morning');
      expect(allDay.outOfTime, isFalse);
    });

    test('stamp prefers the item\'s own running timing', () {
      final both = MenuTimingData(
        sessions: [
          session('a', '08:00', '12:00', order: 1),
          session('b', '09:00', '10:00', order: 2),
        ],
        itemSessions: {'x': {'b'}},
      );
      expect(both.stampFor('x', mon(9, 30)).sessionId, 'b');
    });
  });

  group('MenuSession json and validation', () {
    test('round-trips a database row', () {
      final s = MenuSession.fromJson({
        'id': 's1',
        'company_id': 'co',
        'name': 'Morning',
        'start_time': '07:00:00',
        'end_time': '11:30:00',
        'days_mask': 31,
        'color': '#D97706',
        'sort_order': 1,
        'is_active': true,
      });
      expect(s.startMinute, 420);
      expect(s.endMinute, 690);
      expect(s.toJson()['start_time'], '07:00');
      expect(s.toJson()['days_mask'], 31);
    });

    test('rejects a window where start equals end', () {
      expect(validateMenuSession('Lunch', 600, 600, kAllDays),
          'Start and end must be different');
    });

    test('rejects no days selected and empty names', () {
      expect(validateMenuSession('Lunch', 600, 700, 0), 'Pick at least one day');
      expect(validateMenuSession('  ', 600, 700, kAllDays), 'Enter a name');
    });

    test('accepts a normal and a midnight-crossing window', () {
      expect(validateMenuSession('Lunch', 720, 960, kAllDays), isNull);
      expect(validateMenuSession('Late', 1320, 120, kAllDays), isNull);
    });

    test('lists overlaps with other sessions', () {
      final others = [session('morning', '07:00', '11:30')];
      expect(
        overlappingSessions(
          candidate: session('x', '11:00', '13:00'),
          others: others,
        ).map((s) => s.id),
        ['morning'],
      );
      expect(
        overlappingSessions(
          candidate: session('x', '12:00', '13:00'),
          others: others,
        ),
        isEmpty,
      );
    });
  });
}
