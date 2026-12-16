import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_contacts/flutter_contacts.dart' show FlutterContacts, PermissionType, PermissionStatus, ContactProperty;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import '../env.dart';
import '../models.dart';

/// One address-book entry, matched (or not) to a Paisa Vasool account.
class PvContact {
  final String name, phone; // phone in E.164, e.g. +919876543210
  final String? uid; // set when this number belongs to a Paisa Vasool user
  final String? appName; // the name they use in the app
  final Set<String> sources; // 'phone', 'google'
  const PvContact({required this.name, required this.phone, this.uid, this.appName, this.sources = const {'phone'}});
  bool get onApp => uid != null;
  String get initial => name.isEmpty ? '?' : name[0].toUpperCase();
}

class PermissionDenied implements Exception {
  @override
  String toString() => 'Allow contacts access, or connect Google Contacts, to find friends on Paisa Vasool.';
}

/// Thrown when someone else has already verified a phone number.
class PhoneTaken extends PvError {
  PhoneTaken() : super('That number is already linked to another Paisa Vasool account.');
}

/// The result of a sync, with where the contacts came from.
class ContactBook {
  final List<PvContact> contacts;
  final bool phoneAllowed, googleConnected;
  final DateTime syncedAt;
  const ContactBook(this.contacts, {required this.phoneAllowed, required this.googleConnected, required this.syncedAt});
}

/// Contact sync from the phone's address book and (optionally) Google Contacts.
/// Phone numbers are never uploaded in plain text: each is normalised,
/// SHA-256 hashed and looked up as /phones/{hash}.
///
/// Sync runs quietly in the background ([startAutoSync]) and re-runs when the
/// phone's contacts change, so the picker opens instantly.
class ContactsService {
  static const _googleScope = 'https://www.googleapis.com/auth/contacts.readonly';

  /// Latest synced contacts; widgets can listen to this.
  static final book = ValueNotifier<ContactBook?>(null);
  static Future<ContactBook>? _running;
  static StreamSubscription<void>? _changes;
  static Timer? _debounce;

  // ---------- numbers ----------

  /// Normalises an Indian-style number to E.164. Returns null if unusable.
  static String? normalize(String raw, {String defaultCountry = '91'}) {
    final plus = raw.trim().startsWith('+');
    var d = raw.replaceAll(RegExp(r'\D'), '');
    if (d.isEmpty) return null;
    if (plus) return d.length >= 8 && d.length <= 15 ? '+$d' : null;
    if (d.startsWith('00')) d = d.substring(2);
    if (d.length == 11 && d.startsWith('0')) d = d.substring(1);
    if (d.length == 10) return '+$defaultCountry$d';
    if (d.length == 12 && d.startsWith(defaultCountry)) return '+$d';
    return d.length >= 8 && d.length <= 15 ? '+$d' : null;
  }

  static String hash(String e164) => sha256.convert(utf8.encode(e164)).toString();

  /// Drops the cached book so the next sync re-excludes the user's own number.
  static void forgetMyPhone() => book.value = null;

  // ---------- background sync ----------

  static final _empty = ContactBook(const [], phoneAllowed: false, googleConnected: false, syncedAt: DateTime(2000));

  /// Call once after sign-in. Syncs silently if access was granted before
  /// (never shows a permission prompt), and re-syncs when contacts change.
  static Future<void> startAutoSync() async {
    try {
      final allowed = await FlutterContacts.permissions.has(PermissionType.read);
      final google = await _googleAccount(silent: true) != null;
      if (!allowed && !google) return;
      unawaited(sync(refresh: true, askPermission: false).catchError((_) => _empty));
      if (allowed) {
        _changes ??= FlutterContacts.onDatabaseChange.listen((_) {
          _debounce?.cancel();
          _debounce = Timer(const Duration(seconds: 3), () => sync(refresh: true, askPermission: false).catchError((_) => _empty));
        });
      }
    } catch (_) {
      // Background sync is best-effort.
    }
  }

  static void stopAutoSync() {
    _changes?.cancel();
    _changes = null;
    _debounce?.cancel();
    book.value = null;
  }

  /// Reads contacts from every available source and marks who is on
  /// Paisa Vasool. Cached for 10 minutes unless [refresh].
  static Future<ContactBook> sync({bool refresh = false, bool askPermission = true}) {
    final cached = book.value;
    if (!refresh && cached != null && DateTime.now().difference(cached.syncedAt) < const Duration(minutes: 10)) {
      return Future.value(cached);
    }
    return _running ??= _sync(askPermission).whenComplete(() => _running = null);
  }

  static Future<ContactBook> _sync(bool askPermission) async {
    final byPhone = <String, (String, Set<String>)>{}; // e164 -> (name, sources)
    void add(String raw, String name, String source) {
      final e = normalize(raw);
      if (e == null) return;
      final cur = byPhone[e];
      if (cur == null) {
        byPhone[e] = (name.trim(), {source});
      } else {
        cur.$2.add(source);
        if (cur.$1.isEmpty && name.trim().isNotEmpty) byPhone[e] = (name.trim(), cur.$2);
      }
    }

    // 1) Phone address book (includes Google contacts synced to the device).
    var phoneAllowed = await FlutterContacts.permissions.has(PermissionType.read);
    if (!phoneAllowed && askPermission) {
      final st = await FlutterContacts.permissions.request(PermissionType.read);
      phoneAllowed = st == PermissionStatus.granted || st == PermissionStatus.limited;
    }
    if (phoneAllowed) {
      for (final c in await FlutterContacts.getAll(properties: {ContactProperty.phone})) {
        for (final p in c.phones) {
          add(p.normalizedNumber ?? p.number, c.displayName ?? '', 'phone');
        }
      }
    }

    // 2) Google Contacts, if the user connected them.
    var googleConnected = false;
    final acc = await _googleAccount(silent: true);
    if (acc != null) {
      try {
        for (final (name, number) in await _fetchGoogle(acc)) {
          add(number, name, 'google');
        }
        googleConnected = true;
      } catch (_) {
        // Scope not granted or API unavailable: treat as not connected.
      }
    }

    if (!phoneAllowed && !googleConnected) throw PermissionDenied();

    final me = FirebaseAuth.instance.currentUser?.phoneNumber;
    final phones = byPhone.keys.where((p) => p != me).toList();
    final found = await _match(phones);

    final seenUids = <String>{};
    final list = <PvContact>[];
    for (final p in phones) {
      final (name, sources) = byPhone[p]!;
      final m = found[p];
      if (m != null && !seenUids.add(m.$1)) continue; // same person, another number
      list.add(PvContact(name: name.isEmpty ? (m?.$2 ?? p) : name, phone: p, uid: m?.$1, appName: m?.$2, sources: sources));
    }
    list.sort((a, b) {
      if (a.onApp != b.onApp) return a.onApp ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    final result = ContactBook(list, phoneAllowed: phoneAllowed, googleConnected: googleConnected, syncedAt: DateTime.now());
    book.value = result;
    return result;
  }

  /// Looks numbers up in /phones by hash. Returns phone -> (uid, appName).
  static Future<Map<String, (String, String)>> _match(List<String> phones) async {
    final found = <String, (String, String)>{};
    final fs = FirebaseFirestore.instance.collection('phones');
    for (var i = 0; i < phones.length; i += 40) {
      final chunk = phones.sublist(i, i + 40 > phones.length ? phones.length : i + 40);
      final docs = await Future.wait(chunk.map((p) async {
        try {
          return await fs.doc(hash(p)).get();
        } catch (_) {
          return null; // unreadable entry: treat as not on the app
        }
      }));
      for (var j = 0; j < chunk.length; j++) {
        final d = docs[j];
        if (d != null && d.exists) {
          final m = d.data()!;
          found[chunk[j]] = ((m['uid'] ?? '').toString(), (m['name'] ?? '').toString());
        }
      }
    }
    return found;
  }

  // ---------- Google Contacts (People API) ----------

  static GoogleSignIn get _google => GoogleSignIn(
        scopes: const ['email', _googleScope],
        serverClientId: Env.hasGoogleClientId ? Env.googleWebClientId : null,
      );

  static Future<GoogleSignInAccount?> _googleAccount({required bool silent}) async {
    try {
      return silent ? await _google.signInSilently(suppressErrors: true) : await _google.signIn();
    } catch (_) {
      return null;
    }
  }

  /// Asks the user to pick a Google account and allow read-only contacts access.
  static Future<ContactBook> connectGoogle() async {
    final acc = await _googleAccount(silent: false);
    if (acc == null) throw PvError('Google Contacts was not connected.');
    final granted = await _google.requestScopes(const [_googleScope]);
    if (!granted) throw PvError('Allow contacts access on the Google screen to sync Google Contacts.');
    return sync(refresh: true, askPermission: false);
  }

  static Future<void> disconnectGoogle() async {
    try {
      await _google.disconnect();
    } catch (_) {}
    await sync(refresh: true, askPermission: false).catchError((_) => _empty);
  }

  /// Every contact with a phone number from the user's Google account.
  static Future<List<(String, String)>> _fetchGoogle(GoogleSignInAccount acc) async {
    final headers = await acc.authHeaders;
    final out = <(String, String)>[];
    String? page;
    do {
      final uri = Uri.https('people.googleapis.com', '/v1/people/me/connections', {
        'personFields': 'names,phoneNumbers',
        'pageSize': '1000',
        if (page != null) 'pageToken': page,
      });
      final res = await http.get(uri, headers: headers).timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) throw PvError('Google Contacts error ${res.statusCode}');
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      for (final p in (j['connections'] as List? ?? const [])) {
        final name = ((p['names'] as List?)?.firstOrNull?['displayName'] ?? '').toString();
        for (final n in (p['phoneNumbers'] as List? ?? const [])) {
          final v = (n['canonicalForm'] ?? n['value'] ?? '').toString();
          if (v.isNotEmpty) out.add((name, v));
        }
      }
      page = j['nextPageToken'] as String?;
    } while (page != null && out.length < 20000);
    return out;
  }
}
