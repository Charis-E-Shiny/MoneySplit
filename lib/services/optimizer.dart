import 'package:flutter/material.dart';
import '../theme.dart';

/// A payment-method offer. Live offers come from Gemini + Google Search
/// (see LiveData.offers); only the no-discount Direct UPI baseline is built in.
class Rule {
  final String id, name, subtitle;
  final IconData icon;
  final double pct, cap, min;
  final List<String> categories; // empty = all categories
  final String sourceUrl; // where the offer was found ('' for the baseline)
  const Rule({
    required this.id, required this.name, required this.subtitle, required this.icon,
    required this.pct, required this.cap, required this.min, this.categories = const [], this.sourceUrl = '',
  });

  static double _num(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}'.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0;

  /// Builds an offer from Gemini's JSON. Returns null for anything unusable.
  static Rule? fromJson(Map<String, dynamic> j, int i) {
    final name = (j['name'] ?? '').toString().trim();
    final pct = _num(j['pct']);
    if (name.isEmpty || pct <= 0 || pct > 50) return null;
    final lower = name.toLowerCase();
    final icon = lower.contains('gift')
        ? Icons.card_giftcard
        : lower.contains('wallet')
            ? Icons.account_balance_wallet_outlined
            : lower.contains('upi')
                ? Icons.payments_outlined
                : Icons.credit_card;
    return Rule(
      id: 'live$i', name: name, subtitle: (j['subtitle'] ?? 'Live offer').toString(), icon: icon,
      pct: pct, cap: _num(j['cap']), min: _num(j['min']), sourceUrl: (j['url'] ?? '').toString(),
    );
  }
}

const directUpi = Rule(id: 'upi', name: 'Direct UPI', subtitle: 'Standard transfer, no discount', icon: Icons.payments_outlined, pct: 0, cap: 0, min: 0);

class PayOption {
  final String id, name, subtitle;
  final IconData icon;
  final double original, effective, savings;
  final bool isBest;
  final String sourceUrl;
  const PayOption({
    required this.id, required this.name, required this.subtitle, required this.icon,
    required this.original, required this.effective, required this.savings, required this.isBest,
    this.sourceUrl = '',
  });
}

class Optimizer {
  /// Compares every rule for this amount and returns options, cheapest first.
  /// [offers] are the live offers for this purchase; Direct UPI is always included.
  static List<PayOption> compare({required double amount, required String category, List<Rule> offers = const []}) {
    final list = <PayOption>[];
    for (final r in [directUpi, ...offers]) { // baseline first so it wins ties
      final eligible = amount >= r.min && (r.categories.isEmpty || r.categories.contains(category));
      var saving = 0.0;
      if (eligible && r.pct > 0) {
        saving = amount * r.pct / 100;
        if (r.cap > 0 && saving > r.cap) saving = r.cap;
      }
      saving = r2(saving);
      list.add(PayOption(
        id: r.id, name: r.name, subtitle: r.subtitle, icon: r.icon,
        original: amount, effective: r2(amount - saving), savings: saving, isBest: false, sourceUrl: r.sourceUrl,
      ));
    }
    final order = {for (var i = 0; i < list.length; i++) list[i].id: i};
    list.sort((a, b) {
      final c = a.effective.compareTo(b.effective);
      return c != 0 ? c : order[a.id]!.compareTo(order[b.id]!);
    });
    return [
      for (var i = 0; i < list.length; i++)
        PayOption(
          id: list[i].id, name: list[i].name, subtitle: list[i].subtitle, icon: list[i].icon,
          original: list[i].original, effective: list[i].effective, savings: list[i].savings, isBest: i == 0,
          sourceUrl: list[i].sourceUrl,
        )
    ];
  }
}
