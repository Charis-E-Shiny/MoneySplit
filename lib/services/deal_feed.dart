import 'dart:convert';
import 'package:http/http.dart' as http;
import '../data/deals.dart';
import '../env.dart';
import '../models.dart';

/// Reads real deals from an affiliate network's deal/coupon feed
/// (e.g. INRDeals, Cuelinks, or any network that exports JSON or CSV).
///
/// Configure in .env:
///   DEALS_FEED_URL    full feed URL (include your token if the network puts it in the URL)
///   DEALS_FEED_NAME   shown as the source, e.g. "INRDeals"
///   DEALS_FEED_HEADER optional auth header(s), e.g. "Authorization: Bearer abc123".
///                     Separate several with ";", e.g. for the Flipkart Affiliate API:
///                     "Fk-Affiliate-Id: yourid; Fk-Affiliate-Token: yourtoken"
///
/// Field names differ between networks, so common names are matched
/// automatically (see [_aliases]). No AI quota is used.
class DealFeed {
  static bool get configured => Env.dealsFeedUrl.startsWith('http');

  static const _aliases = {
    'title': ['title', 'name', 'offer_name', 'deal_title', 'offer_title', 'coupon_title', 'headline', 'description'],
    'merchant': ['store', 'merchant', 'store_name', 'merchant_name', 'brand', 'advertiser', 'campaign', 'campaign_name', 'shop'],
    'url': ['url', 'link', 'deeplink', 'deep_link', 'affiliate_url', 'affiliate_link', 'tracking_link', 'tracking_url', 'landing_url', 'offer_url', 'store_url'],
    'image': ['image', 'image_url', 'imageurl', 'imageurls', 'image_urls', 'images', 'img', 'banner', 'banner_url', 'thumbnail', 'logo', 'store_logo', 'merchant_logo'],
    'price': ['price', 'sale_price', 'offer_price', 'deal_price', 'amount', 'mrp'],
    'badge': ['discount', 'discount_text', 'offer', 'offer_value', 'offer_text', 'savings', 'badge', 'cashback'],
    'code': ['code', 'coupon_code', 'coupon', 'promo_code', 'voucher_code'],
    'category': ['category', 'categories', 'category_name', 'cat', 'vertical'],
    'expiry': ['endtime', 'end_date', 'expiry', 'expiry_date', 'expires_at', 'valid_till', 'valid_to', 'ends_at', 'end_time'],
    'why': ['terms', 'short_description', 'summary', 'details'],
  };

  static (DateTime, List<Deal>)? _cache;

  /// Fetches and parses the feed. Cached for 30 minutes unless [refresh].
  static Future<List<Deal>> fetch({bool refresh = false}) async {
    final c = _cache;
    if (!refresh && c != null && DateTime.now().difference(c.$1) < const Duration(minutes: 30)) return c.$2;

    final headers = <String, String>{'Accept': 'application/json, text/csv, */*'};
    for (final h in Env.dealsFeedHeader.split(RegExp(r'[;\n]'))) {
      final i = h.indexOf(':');
      if (i > 0) headers[h.substring(0, i).trim()] = h.substring(i + 1).trim();
    }

    final http.Response res;
    try {
      res = await http.get(Uri.parse(Env.dealsFeedUrl), headers: headers).timeout(const Duration(seconds: 25));
    } catch (e) {
      throw PvError('Could not reach the deals feed. Check your internet connection.');
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw PvError('The deals feed refused access (${res.statusCode}). Check the token in DEALS_FEED_URL / DEALS_FEED_HEADER, and that API access is activated for your account.');
    }
    if (res.statusCode != 200) throw PvError('The deals feed returned an error (${res.statusCode}).');

    final deals = parse(utf8.decode(res.bodyBytes, allowMalformed: true), source: Env.dealsFeedName);
    _cache = (DateTime.now(), deals);
    return deals;
  }

  /// Parses a JSON or CSV feed body into deals (expired and unusable rows dropped).
  static List<Deal> parse(String body, {String source = 'Deals feed'}) {
    final t = body.trimLeft();
    final rows = (t.startsWith('{') || t.startsWith('['))
        ? _rowsFromJson(jsonDecode(t))
        : _rowsFromCsv(t);
    final out = <Deal>[];
    final seen = <String>{};
    for (final r in rows) {
      final d = _toDeal(r, source);
      if (d != null && !d.expired && seen.add('${d.title}|${d.url}')) out.add(d);
    }
    return out;
  }

  // ---------- JSON ----------

  /// Finds the list of deals wherever the network put it ({data: [...]}, {offers: {data: [...]}}, ...).
  static List<Map<String, dynamic>> _rowsFromJson(dynamic j) {
    if (j is List) return [for (final e in j) if (e is Map) _flat(Map<String, dynamic>.from(e))];
    if (j is Map) {
      for (final k in ['data', 'deals', 'offers', 'coupons', 'items', 'results', 'records', 'response']) {
        final v = j[k];
        if (v is List || v is Map) {
          final rows = _rowsFromJson(v);
          if (rows.isNotEmpty) return rows;
        }
      }
      for (final v in j.values) {
        if (v is List && v.isNotEmpty && v.first is Map) return _rowsFromJson(v);
      }
    }
    return const [];
  }

  /// Lower-cases keys and lifts nested objects (store: {name: ...} -> store_name).
  static Map<String, dynamic> _flat(Map<String, dynamic> m, [String prefix = '']) {
    final out = <String, dynamic>{};
    m.forEach((k, v) {
      final key = '$prefix${k.toLowerCase().replaceAll(RegExp(r'[\s-]'), '_')}';
      if (v is Map) {
        out.addAll(_flat(Map<String, dynamic>.from(v), '${key}_'));
        if (v['name'] != null) out.putIfAbsent(key, () => v['name']);
      } else if (v is List && v.isNotEmpty && v.first is Map) {
        // e.g. Flipkart imageUrls: [{url, resolutionType}, ...] -> use the largest/first url
        final maps = v.whereType<Map>().toList();
        final best = maps.firstWhere((m) => '${m['resolutionType'] ?? m['resolution'] ?? ''}'.toLowerCase().contains('high'),
            orElse: () => maps.first);
        final u = best['url'] ?? best['src'] ?? best['href'];
        if (u != null) out[key] = u;
      } else if (v is List && v.isNotEmpty) {
        out[key] = v.join(', ');
      } else {
        out[key] = v;
      }
    });
    return out;
  }

  // ---------- CSV ----------

  static List<Map<String, dynamic>> _rowsFromCsv(String text) {
    final lines = _csvRecords(text);
    if (lines.length < 2) return const [];
    final head = lines.first.map((h) => h.trim().toLowerCase().replaceAll(RegExp(r'[\s-]'), '_')).toList();
    return [
      for (final l in lines.skip(1))
        if (l.any((c) => c.trim().isNotEmpty))
          {for (var i = 0; i < head.length && i < l.length; i++) head[i]: l[i]},
    ];
  }

  /// Minimal RFC 4180 CSV reader (quoted fields, escaped quotes, newlines in quotes).
  static List<List<String>> _csvRecords(String s) {
    final rows = <List<String>>[];
    var row = <String>[];
    final f = StringBuffer();
    var q = false;
    for (var i = 0; i < s.length; i++) {
      final ch = s[i];
      if (q) {
        if (ch == '"') {
          if (i + 1 < s.length && s[i + 1] == '"') {
            f.write('"');
            i++;
          } else {
            q = false;
          }
        } else {
          f.write(ch);
        }
      } else if (ch == '"') {
        q = true;
      } else if (ch == ',') {
        row.add(f.toString());
        f.clear();
      } else if (ch == '\n' || ch == '\r') {
        if (ch == '\r' && i + 1 < s.length && s[i + 1] == '\n') i++;
        row.add(f.toString());
        f.clear();
        rows.add(row);
        row = <String>[];
      } else {
        f.write(ch);
      }
    }
    if (f.isNotEmpty || row.isNotEmpty) {
      row.add(f.toString());
      rows.add(row);
    }
    return rows;
  }

  // ---------- mapping ----------

  static String _pick(Map<String, dynamic> r, String field) {
    for (final k in _aliases[field]!) {
      final v = r[k];
      if (v != null && '$v'.trim().isNotEmpty && '$v'.trim().toLowerCase() != 'null') return '$v'.trim();
    }
    return '';
  }

  static DateTime? _date(String s) {
    if (s.isEmpty) return null;
    final n = int.tryParse(s);
    if (n != null) return DateTime.fromMillisecondsSinceEpoch(n > 100000000000 ? n : n * 1000);
    final iso = DateTime.tryParse(s.replaceFirst(' ', 'T'));
    if (iso != null) return iso;
    final m = RegExp(r'^(\d{1,2})[/-](\d{1,2})[/-](\d{4})').firstMatch(s); // dd/mm/yyyy (Indian feeds)
    return m == null ? null : DateTime(int.parse(m.group(3)!), int.parse(m.group(2)!), int.parse(m.group(1)!), 23, 59);
  }

  static Deal? _toDeal(Map<String, dynamic> r, String source) {
    final title = _pick(r, 'title');
    final url = _pick(r, 'url');
    if (title.isEmpty || !url.startsWith('http')) return null;
    var badge = _pick(r, 'badge');
    if (badge.length > 18) badge = '';
    var why = _pick(r, 'why');
    if (why == title) why = '';
    if (why.length > 140) why = '${why.substring(0, 137)}…';
    final image = _pick(r, 'image');
    return Deal(
      title: title.length > 90 ? '${title.substring(0, 87)}…' : title,
      merchant: _pick(r, 'merchant'),
      category: Deal.mapCategory(_pick(r, 'category')),
      price: Deal.parsePrice(_pick(r, 'price')),
      badge: badge.toUpperCase(),
      why: why,
      url: url,
      imageUrl: image.startsWith('http') ? image : '',
      code: _pick(r, 'code'),
      expiresAt: _date(_pick(r, 'expiry')),
      source: source,
    );
  }
}
