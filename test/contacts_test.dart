import 'package:flutter_test/flutter_test.dart';
import 'package:paisa_vasool/models.dart';
import 'package:paisa_vasool/services/contacts_service.dart';

void main() {
  group('phone normalisation', () {
    test('Indian formats all map to the same E.164 number', () {
      for (final raw in ['98765 43210', '+91 98765-43210', '09876543210', '919876543210', '0091 9876543210', '(987) 654-3210']) {
        expect(ContactsService.normalize(raw), '+919876543210', reason: raw);
      }
    });
    test('keeps foreign numbers that start with +', () {
      expect(ContactsService.normalize('+44 7700 900123'), '+447700900123');
    });
    test('rejects junk', () {
      expect(ContactsService.normalize(''), isNull);
      expect(ContactsService.normalize('123'), isNull);
      expect(ContactsService.normalize('call me'), isNull);
    });
    test('hash is stable and does not contain the number', () {
      final h = ContactsService.hash('+919876543210');
      expect(h, ContactsService.hash('+919876543210'));
      expect(h.length, 64);
      expect(h.contains('9876543210'), isFalse);
    });
  });

  group('unread', () {
    Group g({String sender = 'b', DateTime? at, Map<String, DateTime> reads = const {}}) => Group(
          id: 'g', name: 'Goa', category: 'Travel', adminId: 'a', inviteCode: 'X', budgetLimit: 0, spent: 0,
          saved: 0, pendingAmount: 0, memberIds: const ['a', 'b'], members: const [], createdAt: DateTime(2026),
          lastText: 'hi', lastSenderId: sender, lastAt: at, reads: reads,
        );
    final t = DateTime(2026, 11, 12, 10);
    test('new message from someone else is unread', () => expect(g(at: t).unreadFor('a'), isTrue));
    test('own message is never unread', () => expect(g(sender: 'a', at: t).unreadFor('a'), isFalse));
    test('read after the message clears it', () => expect(g(at: t, reads: {'a': t.add(const Duration(minutes: 1))}).unreadFor('a'), isFalse));
    test('no messages yet', () => expect(g(at: null).unreadFor('a'), isFalse));
  });
}
