import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import '../data/deals.dart';
import '../env.dart';
import '../models.dart';
import '../theme.dart';
import 'deal_feed.dart';
import 'gemini.dart';
import 'optimizer.dart';

class DiscoverFeed {
  final String tip;
  final List<Deal> deals;
  final List<GeminiSource> sources;
  final DateTime fetchedAt;
  final bool stale; // true when Gemini was unavailable and an older shared result is shown
  const DiscoverFeed(this.tip, this.deals, this.sources, this.fetchedAt, {this.stale = false});
}

class OffersFeed {
  final List<Rule> offers;
  final List<GeminiSource> sources;
  const OffersFeed(this.offers, this.sources);
}

/// Live, web-grounded data from Gemini + Google Search. Results are cached in
/// memory for [_ttl] so moving between screens doesn't burn quota; pull to
/// refresh forces a new search.
class LiveData {
  static const _ttl = Duration(minutes: 30);
  static final _discover = <String, DiscoverFeed>{};
  static final _offers = <String, (DateTime, OffersFeed)>{};
  static final _images = <String, Future<String?>>{};

  static String get _today {
    final n = DateTime.now();
    return '${n.day} ${monthName(n.month)} ${n.year}';
  }

  static const _jsonOnly = 'Reply with ONLY the JSON, no markdown, no commentary.';

  /// How long a shared search result is reused by everyone before refreshing.
  static const _sharedTtl = Duration(minutes: 60);
  static const _minRefresh = Duration(minutes: 10); // matches firestore.rules

  static String _bucket(String groupCategory) => groupCategory == 'Travel' ? 'travel' : 'everyday';

  /// Live deals from the chosen sites (Env.discoverSites). One Gemini search
  /// per hour per bucket is shared by every user through /liveCache, so usage
  /// doesn't grow with users. If Gemini is out of quota, the last shared
  /// result is shown instead of an error.
  static Future<DiscoverFeed> discover(Group g, {bool refresh = false}) async {
    final cached = _discover[g.id];
    if (!refresh && cached != null && DateTime.now().difference(cached.fetchedAt) < _ttl) return cached;
    if (DealFeed.configured) return _fromFeed(g, refresh: refresh);

    final bucket = _bucket(g.category);
    final ref = FirebaseFirestore.instance.collection('liveCache').doc('discover_$bucket');
    DiscoverFeed? shared;
    try {
      final d = await ref.get();
      if (d.exists) shared = _feedFromDoc(d.data()!);
    } catch (_) {}

    final age = shared == null ? null : DateTime.now().difference(shared.fetchedAt);
    final useShared = age != null && (refresh ? age < _minRefresh : age < _sharedTtl);
    if (useShared) {
      _discover[g.id] = shared!;
      return shared;
    }

    try {
      final feed = await _searchSites(bucket);
      try {
        await ref.set({
          'tip': feed.tip,
          'deals': [for (final d in feed.deals) d.toMap()],
          'sites': Env.discoverSites,
          'fetchedAt': FieldValue.serverTimestamp(),
        });
      } catch (_) {
        // Another user refreshed it at the same moment; our result is still fine to show.
      }
      _discover[g.id] = feed;
      return feed;
    } catch (e) {
      if (shared != null) {
        final stale = DiscoverFeed(shared.tip, shared.deals, const [], shared.fetchedAt, stale: true);
        _discover[g.id] = stale;
        return stale;
      }
      rethrow;
    }
  }

  static DiscoverFeed _feedFromDoc(Map<String, dynamic> m) {
    final at = m['fetchedAt'];
    return DiscoverFeed(
      (m['tip'] ?? '').toString(),
      [
        for (final d in (m['deals'] as List? ?? const []))
          if (d is Map) Deal.fromMap(Map<String, dynamic>.from(d)),
      ].whereType<Deal>().toList(),
      const [],
      at is Timestamp ? at.toDate() : DateTime(2000),
    );
  }

  static Future<DiscoverFeed> _searchSites(String bucket) async {
    final sites = Env.discoverSites;
    final focus = bucket == 'travel'
        ? 'flights, hotels, buses, trains, holidays and group travel, plus food deals'
        : 'food delivery and dining, movies and events, and shopping';
    final system = 'You find real, currently valid offers in India for a group-wallet app. Today is $_today. '
        'Use Google Search, ONLY on these sites: ${sites.join(', ')} (e.g. search "site:${sites.first} offers"). '
        'Only include offers you actually found on one of those sites in the search results, with that page\'s URL. '
        'Never invent offers, prices or discounts. If you find fewer, return fewer. $_jsonOnly';
    final prompt = 'Find up to 8 current offers a group of friends could use together, focused on $focus.\n'
        'Return: {"tip": string (one sentence of practical advice for groups based on these offers, max 30 words), '
        '"deals": [{"title": string, "merchant": string (the site\'s brand, e.g. "MakeMyTrip"), '
        '"category": "Travel"|"Food"|"Stay"|"Shopping"|"Other", "price": number (INR if the page states one, else 0), '
        '"badge": string (max 2 words, e.g. "20% OFF"), "why": string (key terms, max 15 words), '
        '"url": string (the page on that site where you found it)}]}';

    final r = await Gemini.generate(
      task: GeminiTask.discover,
      system: system,
      contents: [
        {'role': 'user', 'parts': [{'text': prompt}]}
      ],
    );
    final j = Gemini.extractJson(r.text);
    final rawDeals = (j is Map ? j['deals'] : j) as List? ?? const [];
    final deals = <Deal>[];
    for (final d in rawDeals) {
      if (d is! Map) continue;
      final m = Map<String, dynamic>.from(d);
      // Offers often have no fixed price; keep them as long as the link is from a chosen site.
      final deal = Deal.fromMap({...m, 'source': 'Gemini'});
      if (deal != null && Deal.fromSites(deal, sites)) deals.add(deal);
    }
    final tip = j is Map ? (j['tip'] ?? '').toString().trim() : '';
    return DiscoverFeed(tip, deals.take(8).toList(), r.sources, DateTime.now());
  }

  /// Deals from the affiliate feed (no AI quota), with an optional AI tip.
  static Future<DiscoverFeed> _fromFeed(Group g, {required bool refresh}) async {
    final all = await DealFeed.fetch(refresh: refresh);
    // Group's own category first, then the rest; deals with photos first within each.
    final want = switch (g.category) { 'Travel' => {'Travel', 'Stay'}, 'Event' || 'Daily' || 'Flatmates' => {'Food', 'Shopping'}, _ => <String>{} };
    final deals = [...all]..sort((a, b) {
        final ca = want.contains(a.category) ? 0 : 1, cb = want.contains(b.category) ? 0 : 1;
        if (ca != cb) return ca - cb;
        return (a.imageUrl.isEmpty ? 1 : 0) - (b.imageUrl.isEmpty ? 1 : 0);
      });
    final feed = DiscoverFeed(await _tip(g, deals), deals, const [], DateTime.now());
    _discover[g.id] = feed;
    return feed;
  }

  /// One short AI tip about the feed's deals. No web search (cheap); returns ''
  /// if Gemini is unavailable or out of quota, so Discover never breaks.
  static Future<String> _tip(Group g, List<Deal> deals) async {
    if (!Gemini.available || deals.isEmpty) return '';
    try {
      final list = deals.take(15).map((d) =>
          '- ${d.title}${d.merchant.isEmpty ? '' : ' (${d.merchant})'}${d.badge.isEmpty ? '' : ' [${d.badge}]'}${d.price > 0 ? ' ${inr(d.price)}' : ''}').join('\n');
      final r = await Gemini.generate(
        task: GeminiTask.discover,
        search: false,
        system: 'You give one short, practical money tip to a group in a group-wallet app in India. '
            'Only mention deals from the list given. Max 30 words. No markdown.',
        contents: [
          {'role': 'user', 'parts': [{'text': 'Group "${g.name}" (${g.category}), ${g.memberIds.length} members, pool balance ${inr(g.balance)}.\nToday\'s deals:\n$list'}]}
        ],
      );
      return r.text.trim();
    } catch (_) {
      return '';
    }
  }

  /// Current card / UPI / wallet offers for paying [amount] at [merchant].
  static Future<OffersFeed> offers({required String merchant, required String category, required double amount}) async {
    final key = '${merchant.toLowerCase()}|$category|${amount.round()}';
    final cached = _offers[key];
    if (cached != null && DateTime.now().difference(cached.$1) < _ttl) return cached.$2;

    final system = 'You find real, currently valid payment offers in India (bank credit/debit card discounts, '
        'UPI cashback, wallet offers, gift card discounts). Today is $_today. Use Google Search. '
        'Only include offers you found on a web page in the search results that are valid today. '
        'Never invent offers. If none apply, return an empty list. $_jsonOnly';
    final prompt = 'Payment: ${inr(amount)} at "${merchant.isEmpty ? category : merchant}" (category: $category).\n'
        'Return: {"offers": [{"name": string (e.g. "HDFC Credit Card"), "subtitle": string (short terms), '
        '"pct": number (percent off; for a flat discount use flat / amount * 100), "cap": number (max discount INR, 0 if none), '
        '"min": number (minimum spend INR, 0 if none), "url": string (page where you found it)}]}. Max 4 offers.';

    final r = await Gemini.generate(
      task: GeminiTask.offers,
      system: system,
      contents: [
        {'role': 'user', 'parts': [{'text': prompt}]}
      ],
    );
    final j = Gemini.extractJson(r.text);
    final raw = (j is Map ? j['offers'] : j) as List? ?? const [];
    final list = <Rule>[];
    for (var i = 0; i < raw.length; i++) {
      if (raw[i] is Map) {
        final rule = Rule.fromJson(Map<String, dynamic>.from(raw[i] as Map), i);
        if (rule != null) list.add(rule);
      }
    }
    final feed = OffersFeed(list, r.sources);
    _offers[key] = (DateTime.now(), feed);
    return feed;
  }

  /// The page's preview image (og:image / twitter:image), used as the deal photo.
  static Future<String?> previewImage(String pageUrl) => _images.putIfAbsent(pageUrl, () async {
        try {
          final res = await http
              .get(Uri.parse(pageUrl), headers: {'User-Agent': 'Mozilla/5.0 (Linux; Android 14) PaisaVasool/1.0'})
              .timeout(const Duration(seconds: 12));
          if (res.statusCode != 200) return null;
          final html = res.body.length > 400000 ? res.body.substring(0, 400000) : res.body;
          for (final prop in ['og:image', 'twitter:image']) {
            final m = RegExp('<meta[^>]+(?:property|name)=["\']$prop["\'][^>]*>', caseSensitive: false).firstMatch(html);
            final c = m == null ? null : RegExp('content=["\']([^"\']+)["\']', caseSensitive: false).firstMatch(m.group(0)!);
            var img = c?.group(1)?.replaceAll('&amp;', '&');
            if (img == null || img.isEmpty) continue;
            if (img.startsWith('//')) img = 'https:$img';
            if (img.startsWith('/')) img = Uri.parse(pageUrl).resolve(img).toString();
            if (img.startsWith('http')) return img;
          }
        } catch (_) {}
        return null;
      });
}
