import 'package:flutter_test/flutter_test.dart';
import 'package:paisa_vasool/services/deal_feed.dart';

void main() {
  test('parses a nested JSON feed with network-style field names', () {
    const body = '''
    {"status": "success", "data": {"offers": [
      {"offer_name": "Flat 12% off on domestic flights", "store": {"name": "Goibibo", "logo": "https://img.example/gi.png"},
       "tracking_link": "https://track.example/x1", "coupon_code": "GOFLY12", "categories": ["Travel", "Flights"],
       "end_date": "31/12/2099", "discount": "12% OFF"},
      {"offer_name": "Expired dinner deal", "store_name": "Dineout", "tracking_link": "https://track.example/x2",
       "end_date": "2001-01-01"},
      {"offer_name": "No link deal", "store_name": "Nowhere"}
    ]}}''';
    final deals = DealFeed.parse(body, source: 'INRDeals');
    expect(deals.length, 1); // expired + linkless rows dropped
    final d = deals.single;
    expect(d.title, 'Flat 12% off on domestic flights');
    expect(d.merchant, 'Goibibo');
    expect(d.url, 'https://track.example/x1');
    expect(d.imageUrl, 'https://img.example/gi.png');
    expect(d.code, 'GOFLY12');
    expect(d.badge, '12% OFF');
    expect(d.category, 'Travel');
    expect(d.expiresAt, DateTime(2099, 12, 31, 23, 59));
    expect(d.source, 'INRDeals');
    expect(d.price, 0); // feed gave no fixed price
  });

  test('parses a CSV feed with quoted commas and maps categories', () {
    const body = 'Title,Merchant,Link,Category,Sale Price,Image URL\r\n'
        '"Pizza for 4, with drinks",Dominos,https://t.example/p,Food & Dining,"₹1,299",https://img.example/p.jpg\r\n'
        'Goa resort 3N,MakeMyTrip,https://t.example/g,Hotels,8000,\r\n';
    final deals = DealFeed.parse(body);
    expect(deals.length, 2);
    expect(deals[0].title, 'Pizza for 4, with drinks');
    expect(deals[0].category, 'Food');
    expect(deals[0].price, 1299);
    expect(deals[1].category, 'Stay');
    expect(deals[1].imageUrl, '');
  });

  test('accepts a top-level JSON array and unix-second expiry', () {
    final deals = DealFeed.parse('[{"title":"Myntra sale","merchant":"Myntra","url":"https://t.example/m","expiry":"4102444800"}]');
    expect(deals.single.category, 'Other');
    expect(deals.single.expiresAt!.year, 2100);
  });

  test('parses the Flipkart Affiliate offers response shape', () {
    const body = '''
    {"allOffersList": [
      {"startTime": 1700000000000, "endTime": 4102444800000, "title": "Min 50% Off on Headphones",
       "description": "boAt, JBL & more", "url": "https://dl.flipkart.com/dl/offer1",
       "category": "audio", "imageUrls": [{"url": "https://img.fk/low.jpg", "resolutionType": "low"},
                                           {"url": "https://img.fk/high.jpg", "resolutionType": "high"}],
       "availability": "LIVE"}
    ]}''';
    final d = DealFeed.parse(body, source: 'Flipkart').single;
    expect(d.title, 'Min 50% Off on Headphones');
    expect(d.url, 'https://dl.flipkart.com/dl/offer1');
    expect(d.imageUrl, 'https://img.fk/high.jpg');
    expect(d.expiresAt!.year, 2100);
    expect(d.category, 'Shopping');
  });
}
