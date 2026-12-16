/// A deal shown on the Discover tab: from an affiliate deal feed
/// (DEALS_FEED_URL) or found by Gemini + Google Search.
class Deal {
  final String title, merchant, category, badge, why, url;
  final double price; // 0 = price not given by the source
  final String imageUrl, code; // optional: deal photo, coupon code
  final DateTime? expiresAt;
  final String source; // feed name, or 'Gemini'
  const Deal({
    required this.title, required this.merchant, required this.category, required this.price,
    this.badge = '', this.why = '', this.url = '', this.imageUrl = '', this.code = '', this.expiresAt, this.source = '',
  });

  static const categories = ['Travel', 'Food', 'Stay', 'Shopping', 'Other'];

  bool get expired => expiresAt != null && expiresAt!.isBefore(DateTime.now());

  Map<String, dynamic> toMap() => {
        'title': title, 'merchant': merchant, 'category': category, 'price': price,
        'badge': badge, 'why': why, 'url': url, 'source': source,
      };

  static Deal? fromMap(Map<String, dynamic> m) {
    final title = (m['title'] ?? '').toString();
    final url = (m['url'] ?? '').toString();
    if (title.isEmpty || !url.startsWith('http')) return null;
    return Deal(
      title: title, merchant: (m['merchant'] ?? '').toString(), category: mapCategory((m['category'] ?? '').toString()),
      price: parsePrice(m['price']), badge: (m['badge'] ?? '').toString(), why: (m['why'] ?? '').toString(),
      url: url, source: (m['source'] ?? '').toString(),
    );
  }

  /// True if [url] (or, for Google redirect links, the merchant name) belongs to one of [sites].
  static bool fromSites(Deal d, List<String> sites) {
    final host = (Uri.tryParse(d.url)?.host ?? '').toLowerCase().replaceFirst('www.', '');
    for (final s in sites) {
      if (host == s || host.endsWith('.$s')) return true;
    }
    if (host.contains('vertexaisearch') || host.contains('google.')) {
      final m = d.merchant.toLowerCase().replaceAll(' ', '');
      return sites.any((s) => m.isNotEmpty && (m.contains(s.split('.').first) || s.split('.').first.contains(m)));
    }
    return false;
  }

  /// Maps a free-text category ("Flights", "Restaurants & Dining") to ours.
  static String mapCategory(String raw) {
    final c = raw.toLowerCase();
    if (categories.contains(raw)) return raw;
    if (RegExp(r'hotel|stay|resort|homestay|accommodation').hasMatch(c)) return 'Stay';
    if (RegExp(r'travel|flight|bus|train|cab|holiday|trip|tour').hasMatch(c)) return 'Travel';
    if (RegExp(r'food|dining|restaurant|grocery|meal|pizza|cafe').hasMatch(c)) return 'Food';
    if (c.isEmpty) return 'Other';
    return 'Shopping';
  }

  static double parsePrice(dynamic p) =>
      p is num ? p.toDouble() : double.tryParse('${p ?? ''}'.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0;

  /// Builds a deal from Gemini's JSON. Returns null for anything unusable
  /// (no title, no price, or no link to where it was found).
  static Deal? fromJson(Map<String, dynamic> j) {
    final title = (j['title'] ?? '').toString().trim();
    final url = (j['url'] ?? '').toString().trim();
    final price = parsePrice(j['price']);
    if (title.isEmpty || price <= 0 || !url.startsWith('http')) return null;
    return Deal(
      title: title,
      merchant: (j['merchant'] ?? '').toString().trim(),
      category: mapCategory((j['category'] ?? 'Other').toString()),
      price: price,
      badge: (j['badge'] ?? '').toString().trim().toUpperCase(),
      why: (j['why'] ?? '').toString().trim(),
      url: url,
      source: 'Gemini',
    );
  }
}
