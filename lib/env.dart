import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Reads API keys from the bundled `.env` file.
class Env {
  static String _g(String k) => (dotenv.maybeGet(k) ?? '').trim();

  static String get firebaseApiKey => _g('FIREBASE_API_KEY');
  static String get firebaseAppId => _g('FIREBASE_APP_ID');
  static String get firebaseSenderId => _g('FIREBASE_MESSAGING_SENDER_ID');
  static String get firebaseProjectId => _g('FIREBASE_PROJECT_ID');
  static String get firebaseStorageBucket => _g('FIREBASE_STORAGE_BUCKET');
  static String get googleWebClientId => _g('GOOGLE_WEB_CLIENT_ID');
  static String get geminiApiKey => _g('GEMINI_API_KEY');
  static String get geminiModel {
    final m = _g('GEMINI_MODEL');
    // 'gemini-flash-latest' always points at Google's current Flash model, so it
    // doesn't break when a numbered model is retired.
    return m.isEmpty ? 'gemini-flash-latest' : m;
  }

  static bool _validKey(String k) => k.isNotEmpty && !k.startsWith('YOUR_');

  /// Keys to try for a task ('chat', 'discover', 'offers'), in order: the
  /// task's own key, then GEMINI_API_KEY, then the other tasks' keys as backup.
  static List<String> geminiKeysFor(String task) {
    const tasks = ['chat', 'discover', 'offers'];
    final names = [
      'GEMINI_API_KEY_${task.toUpperCase()}',
      'GEMINI_API_KEY',
      for (final t in tasks)
        if (t != task) 'GEMINI_API_KEY_${t.toUpperCase()}',
    ];
    final out = <String>[];
    for (final n in names) {
      final k = _g(n);
      if (_validKey(k) && !out.contains(k)) out.add(k);
    }
    return out;
  }
  /// 'demo', 'test' (Razorpay test key) or 'live'.
  static String get paymentMode {
    final m = _g('PAYMENT_MODE').toLowerCase();
    return m.isEmpty ? 'demo' : m;
  }

  static String get razorpayKeyId => _g('RAZORPAY_KEY_ID');

  /// Sites Discover looks for live offers on (via Gemini + Google Search).
  static List<String> get discoverSites {
    final raw = _g('DISCOVER_SITES');
    final list = (raw.isEmpty
            ? 'makemytrip.com, goibibo.com, cleartrip.com, swiggy.com, zomato.com, amazon.in, flipkart.com, bookmyshow.com'
            : raw)
        .split(',')
        .map((s) => s.trim().toLowerCase().replaceFirst(RegExp(r'^https?://'), '').replaceFirst('www.', '').split('/').first)
        .where((s) => s.contains('.'))
        .toList();
    return list;
  }

  /// Affiliate deal feed (JSON or CSV) for Discover. See lib/services/deal_feed.dart.
  static String get dealsFeedUrl => _g('DEALS_FEED_URL');
  static String get dealsFeedHeader => _g('DEALS_FEED_HEADER');
  static String get dealsFeedName {
    final n = _g('DEALS_FEED_NAME');
    return n.isEmpty ? 'Deals feed' : n;
  }

  static const requiredKeys = [
    'FIREBASE_API_KEY',
    'FIREBASE_APP_ID',
    'FIREBASE_MESSAGING_SENDER_ID',
    'FIREBASE_PROJECT_ID',
  ];

  /// Required keys that are empty or still contain the placeholder text.
  static List<String> get missing =>
      requiredKeys.where((k) => _g(k).isEmpty || _g(k).startsWith('YOUR_')).toList();

  static bool get hasGemini => geminiKeysFor('chat').isNotEmpty;
  static bool get hasGoogleClientId =>
      googleWebClientId.isNotEmpty && !googleWebClientId.startsWith('YOUR_');
}
