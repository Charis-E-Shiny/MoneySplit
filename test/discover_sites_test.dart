import 'package:flutter_test/flutter_test.dart';
import 'package:paisa_vasool/data/deals.dart';

void main() {
  const sites = ['makemytrip.com', 'swiggy.com', 'amazon.in'];
  Deal deal(String url, [String merchant = '']) => Deal(title: 'Offer', merchant: merchant, category: 'Travel', price: 0, url: url);

  test('keeps offers whose link is on a chosen site (incl. subdomains)', () {
    expect(Deal.fromSites(deal('https://www.makemytrip.com/offers/'), sites), isTrue);
    expect(Deal.fromSites(deal('https://offers.swiggy.com/x'), sites), isTrue);
    expect(Deal.fromSites(deal('https://amazon.in/deals'), sites), isTrue);
  });

  test('drops offers from other sites and lookalike domains', () {
    expect(Deal.fromSites(deal('https://www.desidime.com/deals/1'), sites), isFalse);
    expect(Deal.fromSites(deal('https://notmakemytrip.com/offers'), sites), isFalse);
    expect(Deal.fromSites(deal('https://amazon.com/deals'), sites), isFalse);
  });

  test('Google redirect links are kept only when the merchant is a chosen site', () {
    const g = 'https://vertexaisearch.cloud.google.com/grounding-api-redirect/abc';
    expect(Deal.fromSites(deal(g, 'MakeMyTrip'), sites), isTrue);
    expect(Deal.fromSites(deal(g, 'DesiDime'), sites), isFalse);
  });

  test('deal survives the shared-cache round trip', () {
    const d = Deal(title: 'Flat 20% off', merchant: 'Swiggy', category: 'Food', price: 0, badge: '20% OFF', url: 'https://swiggy.com/o', source: 'Gemini');
    final back = Deal.fromMap(d.toMap())!;
    expect(back.title, d.title);
    expect(back.badge, '20% OFF');
    expect(back.category, 'Food');
  });
}
