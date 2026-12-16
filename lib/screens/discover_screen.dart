import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../data/deals.dart';
import '../env.dart';
import '../models.dart';
import '../services/deal_feed.dart';
import '../services/gemini.dart';
import '../services/live_data.dart';
import '../theme.dart';
import '../widgets.dart';
import 'optimizer_screen.dart';

Future<void> openLink(BuildContext context, String url) async {
  final uri = Uri.tryParse(url);
  final ok = uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) toast(context, 'Could not open the link.');
}

class DiscoverScreen extends StatefulWidget {
  final Group group;
  const DiscoverScreen({super.key, required this.group});
  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen> {
  String _tab = 'All';
  String _q = '';
  bool _searching = false;
  final _search = TextEditingController();
  Future<DiscoverFeed>? _feed;

  static const _tabs = [('All', Icons.grid_view_rounded), ('Travel', Icons.flight), ('Food', Icons.restaurant), ('Stay', Icons.hotel_outlined)];

  @override
  void initState() {
    super.initState();
    if (DealFeed.configured || Gemini.available) _feed = LiveData.discover(widget.group);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final f = LiveData.discover(widget.group, refresh: true);
    setState(() => _feed = f);
    try {
      await f;
    } catch (_) {}
  }

  List<Color> _grad(String c) {
    switch (c) {
      case 'Travel':
        return const [Color(0xFF0E7490), Color(0xFF67E8F9)];
      case 'Food':
        return const [Color(0xFF7C2D12), Color(0xFFFBBF24)];
      default:
        return const [Color(0xFF4C1D95), Color(0xFFC4B5FD)];
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
              child: Row(children: [
                IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.of(context).maybePop()),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('DISCOVER', style: bs(11, w: FontWeight.w800, c: PV.green)),
                    Text('Live Deals for Your Group', style: hs(22)),
                  ]),
                ),
                IconButton(
                  style: IconButton.styleFrom(backgroundColor: PV.chip),
                  icon: Icon(_searching ? Icons.close : Icons.search),
                  onPressed: () => setState(() {
                    _searching = !_searching;
                    if (!_searching) {
                      _q = '';
                      _search.clear();
                    }
                  }),
                ),
              ]),
            ),
            if (_searching)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: PvField(controller: _search, hint: 'Filter deals', icon: Icons.search, onChanged: (v) => setState(() => _q = v)),
              ),
            Row(children: [
              for (final t in _tabs)
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _tab = t.$1),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: _tab == t.$1 ? PV.navy : PV.border, width: 2))),
                      child: Icon(t.$2, color: _tab == t.$1 ? PV.navy : PV.muted),
                    ),
                  ),
                ),
            ]),
            Expanded(child: _feed == null ? _message(Icons.key_outlined, 'Add DEALS_FEED_URL (your affiliate deal feed) or a Gemini API key in .env to see live deals.') : _body()),
          ]),
        ),
      );

  Widget _body() => FutureBuilder<DiscoverFeed>(
        future: _feed,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const CircularProgressIndicator(color: PV.navy),
                const SizedBox(height: 14),
                Text(DealFeed.configured ? 'Loading live deals…' : 'Searching the web for live deals…', style: bs(13, c: PV.muted)),
              ]),
            );
          }
          if (snap.hasError) {
            return RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(padding: const EdgeInsets.all(28), children: [
                const SizedBox(height: 40),
                const Icon(Icons.cloud_off, size: 44, color: PV.muted),
                const SizedBox(height: 12),
                Text('Could not load live deals', style: hs(17), textAlign: TextAlign.center),
                const SizedBox(height: 6),
                Text('${snap.error}', style: bs(13, c: PV.muted), textAlign: TextAlign.center),
                const SizedBox(height: 18),
                Center(child: TextButton.icon(onPressed: _refresh, icon: const Icon(Icons.refresh), label: const Text('Try again'))),
                const SizedBox(height: 18),
                _browseSites(),
              ]),
            );
          }
          final feed = snap.data!;
          final q = _q.trim().toLowerCase();
          final deals = feed.deals.where((d) {
            final okTab = _tab == 'All' || d.category == _tab;
            final okQ = q.isEmpty || d.title.toLowerCase().contains(q) || d.merchant.toLowerCase().contains(q);
            return okTab && okQ;
          }).toList();
          final t = feed.fetchedAt;
          final time = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(padding: const EdgeInsets.all(20), children: [
              if (feed.tip.isNotEmpty) ...[
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(color: PV.slate, borderRadius: BorderRadius.circular(20)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      const Icon(Icons.auto_awesome, size: 15, color: PV.amber),
                      const SizedBox(width: 6),
                      Text('AI Suggestion', style: bs(12, w: FontWeight.w700, c: Colors.white)),
                    ]),
                    const SizedBox(height: 6),
                    Text(feed.tip, style: bs(14, c: Colors.white).copyWith(height: 1.35)),
                  ]),
                ),
                const SizedBox(height: 16),
              ],
              if (deals.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(30),
                  child: Center(
                    child: Text(feed.deals.isEmpty ? 'No live deals found right now. Pull down to search again.' : 'No deals match this filter.',
                        style: bs(14, c: PV.muted), textAlign: TextAlign.center),
                  ),
                ),
              for (final d in deals) _dealCard(context, d),
              Text(
                  DealFeed.configured
                      ? 'Live deals from ${feed.deals.isEmpty ? 'your deals feed' : feed.deals.first.source}, updated $time. Offers can end early; confirm on the merchant\'s site. Pull down to refresh.'
                      : '${feed.stale ? 'Showing the last update from $time (live search is busy, retrying soon). ' : 'Live offers updated at $time, '}'
                          'from ${Env.discoverSites.join(', ')}. Shared with everyone and refreshed about hourly. '
                          'Offers can change; confirm on the site before paying.',
                  style: bs(11, c: PV.muted)),
            ]),
          );
        },
      );

  /// Opens the optimizer; asks for the amount when the deal has no fixed price.
  Future<void> _payAsGroup(Deal d) async {
    var amount = d.price;
    if (amount <= 0) {
      final ctrl = TextEditingController();
      final v = await showDialog<double>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('How much will the group pay?'),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(prefixText: '₹ ', hintText: 'Amount'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.of(c).pop(double.tryParse(ctrl.text.replaceAll(',', '').trim())), child: const Text('Continue')),
          ],
        ),
      );
      ctrl.dispose();
      if (v == null || v <= 0 || !mounted) return;
      amount = v;
    }
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => OptimizerScreen(group: widget.group, title: d.title, merchant: d.merchant, category: d.category, amount: amount),
    ));
  }

  /// Opens the chosen sites in the browser (nothing copied), for when live search is unavailable.
  Widget _browseSites() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Browse offers directly', style: hs(15)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final s in Env.discoverSites)
            ActionChip(
              avatar: const Icon(Icons.open_in_new, size: 16, color: PV.navy),
              label: Text(s.replaceFirst(RegExp(r'\.(com|in)$'), '')),
              labelStyle: bs(12, w: FontWeight.w600),
              backgroundColor: Colors.white,
              side: const BorderSide(color: PV.border),
              onPressed: () => openLink(context, 'https://www.$s'),
            ),
        ]),
      ]);

  Widget _message(IconData icon, String text) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 44, color: PV.muted),
            const SizedBox(height: 12),
            Text(text, style: bs(14, c: PV.muted), textAlign: TextAlign.center),
          ]),
        ),
      );

  Widget _photo(Deal d) {
    final fallback = Container(
      decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: _grad(d.category))),
      child: Center(child: Icon(catIcon(d.category), size: 76, color: Colors.white.withOpacity(0.35))),
    );
    Widget net(String url) => Image.network(url, fit: BoxFit.cover, width: double.infinity, height: 150,
        errorBuilder: (_, __, ___) => fallback, loadingBuilder: (_, child, p) => p == null ? child : fallback);
    if (d.imageUrl.isNotEmpty) return net(d.imageUrl);
    return FutureBuilder<String?>(
      future: LiveData.previewImage(d.url),
      builder: (_, s) => s.data == null
          ? fallback
          : Image.network(s.data!, fit: BoxFit.cover, width: double.infinity, height: 150,
              errorBuilder: (_, __, ___) => fallback,
              loadingBuilder: (_, child, p) => p == null ? child : fallback),
    );
  }

  Widget _dealCard(BuildContext context, Deal d) => Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: PvCard(
          padding: EdgeInsets.zero,
          radius: 24,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              child: SizedBox(
                height: 150,
                width: double.infinity,
                child: Stack(fit: StackFit.expand, children: [
                  _photo(d),
                  if (d.badge.isNotEmpty) Positioned(top: 14, right: 14, child: Pill(d.badge, bg: PV.green)),
                  if (d.merchant.isNotEmpty)
                    Positioned(
                      left: 14, bottom: 14,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(color: Colors.black.withOpacity(0.55), borderRadius: BorderRadius.circular(12)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.storefront, size: 14, color: Colors.white),
                          const SizedBox(width: 6),
                          Text(d.merchant, style: bs(12, w: FontWeight.w700, c: Colors.white)),
                        ]),
                      ),
                    ),
                ]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(d.title, style: hs(17)),
                      if (d.why.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(d.why, style: bs(12, c: PV.muted), maxLines: 3, overflow: TextOverflow.ellipsis),
                      ],
                      if (d.expiresAt != null) ...[
                        const SizedBox(height: 4),
                        Row(children: [
                          const Icon(Icons.schedule, size: 13, color: PV.muted),
                          const SizedBox(width: 4),
                          Text('Ends ${d.expiresAt!.day} ${monthName(d.expiresAt!.month)}', style: bs(11, w: FontWeight.w600, c: PV.muted)),
                        ]),
                      ],
                      if (d.code.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () {
                            Clipboard.setData(ClipboardData(text: d.code));
                            toast(context, 'Coupon code ${d.code} copied');
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: PV.mint,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: PV.green.withValues(alpha: 0.5)),
                            ),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Text(d.code, style: hs(13, c: PV.green)),
                              const SizedBox(width: 6),
                              const Icon(Icons.copy, size: 14, color: PV.green),
                            ]),
                          ),
                        ),
                      ],
                    ]),
                  ),
                  const SizedBox(width: 10),
                  if (d.price > 0)
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(inr(d.price), style: hs(21)),
                      Text(d.source == 'Gemini' ? 'for the group' : 'price', style: bs(11, c: PV.muted)),
                    ]),
                ]),
                const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Divider(height: 1)),
                Row(children: [
                  TextButton.icon(
                    onPressed: () => openLink(context, d.url),
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: Text('Open site', style: bs(12, w: FontWeight.w600)),
                  ),
                  const Spacer(),
                  ElevatedButton(
                    onPressed: () => _payAsGroup(d),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: PV.navy, foregroundColor: Colors.white, elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: Text('Pay as Group', style: bs(13, w: FontWeight.w700, c: Colors.white)),
                  ),
                ]),
              ]),
            ),
          ]),
        ),
      );
}
