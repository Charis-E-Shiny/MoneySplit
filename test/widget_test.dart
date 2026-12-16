import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paisa_vasool/data/deals.dart';
import 'package:paisa_vasool/services/gemini.dart';
import 'package:paisa_vasool/services/optimizer.dart';

void main() {
  const offer = Rule(id: 'gift', name: 'Gift Card + UPI', subtitle: 'test', icon: Icons.card_giftcard, pct: 6, cap: 600, min: 500);

  test('optimizer picks a live offer when it beats Direct UPI', () {
    final o = Optimizer.compare(amount: 8000, category: 'Travel', offers: [offer]);
    expect(o.first.id, 'gift');
    expect(o.first.savings, 480);
    expect(o.first.effective, 7520);
  });

  test('with no live offers, Direct UPI is the only option at full price', () {
    final o = Optimizer.compare(amount: 8000, category: 'Travel');
    expect(o.length, 1);
    expect(o.first.id, 'upi');
    expect(o.first.effective, 8000);
  });

  test('Direct UPI wins ties when an offer does not apply', () {
    final o = Optimizer.compare(amount: 300, category: 'Food', offers: [offer]); // below 500 minimum
    expect(o.first.id, 'upi');
  });

  test('parses Gemini JSON wrapped in fences and prose', () {
    final j = Gemini.extractJson('Here you go:\n```json\n{"deals":[{"title":"Goa stay","price":"₹12,400","url":"https://x.in/a","category":"Stay"}]}\n```');
    final d = Deal.fromJson(Map<String, dynamic>.from((j['deals'] as List).first as Map))!;
    expect(d.price, 12400);
    expect(d.category, 'Stay');
  });

  test('drops deals without a link or price, and unrealistic offers', () {
    expect(Deal.fromJson({'title': 'No link', 'price': 100}), isNull);
    expect(Deal.fromJson({'title': 'No price', 'url': 'https://x.in'}), isNull);
    expect(Rule.fromJson({'name': 'Too good', 'pct': 90}, 0), isNull);
  });
}
