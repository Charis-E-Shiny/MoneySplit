import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models.dart';
import '../services/contacts_service.dart';
import '../services/db_service.dart';
import '../theme.dart';
import '../widgets.dart';
import 'new_group_screen.dart';

String inviteText({Group? group}) => group == null
    ? 'Join me on Paisa Vasool, the app for pooling money with friends and paying the smart way.'
    : 'Join "${group.name}" on Paisa Vasool so we can pool money and pay together. '
        'Open the app, tap Join Group and enter the code: ${group.inviteCode}';

/// Opens WhatsApp to [phone] with an invite; falls back to SMS.
Future<void> inviteContact(BuildContext context, PvContact c, {Group? group}) async {
  final text = Uri.encodeComponent(inviteText(group: group));
  final digits = c.phone.replaceAll('+', '');
  final wa = Uri.parse('https://wa.me/$digits?text=$text');
  if (await launchUrl(wa, mode: LaunchMode.externalApplication)) return;
  final sms = Uri.parse('sms:${c.phone}?body=$text');
  if (!await launchUrl(sms) && context.mounted) toast(context, 'Could not open WhatsApp or SMS.');
}

/// WhatsApp-style contact picker. With [group] null it starts a new group;
/// otherwise it adds members to [group].
class ContactPickerScreen extends StatefulWidget {
  final Group? group;
  const ContactPickerScreen({super.key, this.group});
  @override
  State<ContactPickerScreen> createState() => _ContactPickerScreenState();
}

class _ContactPickerScreenState extends State<ContactPickerScreen> {
  // Opens instantly from the background-synced book when there is one.
  late Future<ContactBook> _contacts = ContactsService.sync();
  final _selected = <String, PvContact>{}; // uid -> contact
  final _search = TextEditingController();
  String _q = '';
  bool _busy = false;
  bool _connecting = false;

  bool get _creating => widget.group == null;

  @override
  void initState() {
    super.initState();
    ContactsService.book.addListener(_onBackgroundSync);
  }

  @override
  void dispose() {
    ContactsService.book.removeListener(_onBackgroundSync);
    _search.dispose();
    super.dispose();
  }

  /// A background re-sync finished (e.g. contacts changed): show it live.
  void _onBackgroundSync() {
    final b = ContactsService.book.value;
    if (b != null && mounted) setState(() => _contacts = Future.value(b));
  }

  Future<void> _refresh() async {
    final f = ContactsService.sync(refresh: true);
    setState(() => _contacts = f);
    try {
      await f;
    } catch (_) {}
  }

  Future<void> _connectGoogle() async {
    setState(() => _connecting = true);
    try {
      final f = ContactsService.connectGoogle();
      setState(() => _contacts = f);
      final b = await f;
      if (mounted) toast(context, 'Google Contacts connected. ${b.contacts.where((c) => c.sources.contains('google')).length} contacts synced.');
    } catch (e) {
      if (mounted) {
        toast(context, e.toString());
        setState(() => _contacts = ContactsService.sync(askPermission: false));
      }
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  void _toggle(PvContact c) => setState(() {
        if (_selected.remove(c.uid) == null) _selected[c.uid!] = c;
      });

  Future<void> _next() async {
    if (_creating) {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => NewGroupScreen(members: _selected.values.toList())));
      return;
    }
    if (_selected.isEmpty) return toast(context, 'Select at least one contact.');
    setState(() => _busy = true);
    try {
      await Db.addMembers(widget.group!, _selected.values.toList());
      if (!mounted) return;
      Navigator.of(context).pop();
      toast(context, 'Added ${_selected.length} member${_selected.length == 1 ? '' : 's'}.');
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        toast(context, e.toString());
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        floatingActionButton: FloatingActionButton(
          backgroundColor: PV.green,
          foregroundColor: Colors.white,
          onPressed: _busy ? null : _next,
          child: _busy
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
              : Icon(_creating ? Icons.arrow_forward : Icons.check),
        ),
        body: SafeArea(
          child: Column(children: [
            TopBar(
              title: _creating ? 'New group' : 'Add members',
              subtitle: _selected.isEmpty
                  ? (_creating ? 'Add participants' : widget.group!.name)
                  : '${_selected.length} selected',
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: PvField(controller: _search, hint: 'Search name or number', icon: Icons.search, onChanged: (v) => setState(() => _q = v)),
            ),
            if (_selected.isNotEmpty)
              SizedBox(
                height: 86,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
                  for (final c in _selected.values)
                    GestureDetector(
                      onTap: () => _toggle(c),
                      child: SizedBox(
                        width: 70,
                        child: Column(children: [
                          Stack(clipBehavior: Clip.none, children: [
                            Avatar(c.initial, size: 50),
                            Positioned(
                              right: -2, bottom: -2,
                              child: Container(
                                decoration: BoxDecoration(color: PV.muted, shape: BoxShape.circle, border: Border.all(color: PV.bg, width: 2)),
                                child: const Icon(Icons.close, size: 14, color: Colors.white),
                              ),
                            ),
                          ]),
                          const SizedBox(height: 4),
                          Text(c.name.split(' ').first, style: bs(11), maxLines: 1, overflow: TextOverflow.ellipsis),
                        ]),
                      ),
                    ),
                ]),
              ),
            const Divider(height: 1),
            Expanded(child: _list()),
          ]),
        ),
      );

  Widget _list() => FutureBuilder<ContactBook>(
        future: _contacts,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const CircularProgressIndicator(color: PV.navy),
                const SizedBox(height: 14),
                Text('Syncing your contacts…', style: bs(13, c: PV.muted)),
              ]),
            );
          }
          if (snap.hasError) {
            return ListView(padding: const EdgeInsets.all(28), children: [
              const SizedBox(height: 30),
              const Icon(Icons.contacts_outlined, size: 48, color: PV.muted),
              const SizedBox(height: 12),
              Text(snap.error is PermissionDenied ? 'Contacts access needed' : 'Could not sync contacts',
                  style: hs(17), textAlign: TextAlign.center),
              const SizedBox(height: 6),
              Text('${snap.error}', style: bs(13, c: PV.muted), textAlign: TextAlign.center),
              const SizedBox(height: 18),
              Center(child: TextButton.icon(onPressed: _refresh, icon: const Icon(Icons.contacts), label: const Text('Allow phone contacts'))),
              Center(
                child: TextButton.icon(
                  onPressed: _connecting ? null : _connectGoogle,
                  icon: const Icon(Icons.account_circle_outlined),
                  label: const Text('Connect Google Contacts'),
                ),
              ),
              if (widget.group != null) Center(child: _shareLinkButton()),
            ]);
          }
          final q = _q.trim().toLowerCase();
          final book = snap.data!;
          final all = book.contacts.where((c) => q.isEmpty || c.name.toLowerCase().contains(q) || c.phone.contains(q.replaceAll(' ', ''))).toList();
          final onApp = all.where((c) => c.onApp).toList();
          final invite = all.where((c) => !c.onApp).toList();
          final existing = widget.group?.memberIds.toSet() ?? const <String>{};

          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(padding: const EdgeInsets.only(bottom: 90), children: [
              _sources(book),
              if (widget.group != null)
                ListTile(
                  leading: const CircleAvatar(backgroundColor: PV.green, foregroundColor: Colors.white, child: Icon(Icons.link)),
                  title: Text('Invite via link', style: hs(15)),
                  subtitle: Text('Share the group code on any app', style: bs(12, c: PV.muted)),
                  onTap: () => SharePlus.instance.share(ShareParams(text: inviteText(group: widget.group))),
                ),
              _header('On Paisa Vasool', onApp.length),
              if (onApp.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Text('None of your contacts are on Paisa Vasool yet. Invite them below. They need to add their phone number in the app to show up here.',
                      style: bs(13, c: PV.muted)),
                ),
              for (final c in onApp)
                Builder(builder: (context) {
                  final already = existing.contains(c.uid);
                  final on = _selected.containsKey(c.uid);
                  return ListTile(
                    enabled: !already,
                    leading: Stack(clipBehavior: Clip.none, children: [
                      Avatar(c.initial, size: 44),
                      if (on)
                        const Positioned(right: -2, bottom: -2, child: CircleAvatar(radius: 10, backgroundColor: PV.green, child: Icon(Icons.check, size: 14, color: Colors.white))),
                    ]),
                    title: Text(c.name, style: hs(15)),
                    subtitle: Text(already ? 'Already in this group' : (c.appName?.isNotEmpty == true && c.appName != c.name ? '~${c.appName}' : c.phone),
                        style: bs(12, c: PV.muted)),
                    onTap: already ? null : () => _toggle(c),
                  );
                }),
              _header('Invite to Paisa Vasool', invite.length),
              for (final c in invite)
                ListTile(
                  leading: Avatar(c.initial, size: 44),
                  title: Text(c.name, style: bs(15, w: FontWeight.w600)),
                  subtitle: Text(c.sources.length == 1 && c.sources.contains('google') ? '${c.phone} · Google' : c.phone,
                      style: bs(12, c: PV.muted)),
                  trailing: TextButton(onPressed: () => inviteContact(context, c, group: widget.group), child: const Text('Invite')),
                ),
            ]),
          );
        },
      );

  /// Where contacts come from, with a one-tap Google Contacts connect.
  Widget _sources(ContactBook b) {
    final t = b.syncedAt;
    final time = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    Widget chip(IconData icon, String label, bool on, VoidCallback? onTap) => ActionChip(
          avatar: Icon(on ? Icons.check_circle : icon, size: 18, color: on ? PV.green : PV.navy),
          label: Text(label),
          labelStyle: bs(12, w: FontWeight.w600),
          backgroundColor: on ? PV.mint : Colors.white,
          side: BorderSide(color: on ? Colors.transparent : PV.border),
          onPressed: onTap,
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 6, children: [
          chip(Icons.phone_android, b.phoneAllowed ? 'Phone contacts' : 'Allow phone contacts', b.phoneAllowed, b.phoneAllowed ? null : _refresh),
          chip(Icons.account_circle_outlined, b.googleConnected ? 'Google Contacts' : (_connecting ? 'Connecting…' : 'Connect Google Contacts'),
              b.googleConnected, b.googleConnected || _connecting ? null : _connectGoogle),
        ]),
        const SizedBox(height: 4),
        Text('${b.contacts.length} contacts · synced $time · updates automatically', style: bs(11, c: PV.muted)),
      ]),
    );
  }

  Widget _shareLinkButton() => TextButton.icon(
        onPressed: () => SharePlus.instance.share(ShareParams(text: inviteText(group: widget.group))),
        icon: const Icon(Icons.share),
        label: const Text('Share invite code instead'),
      );

  Widget _header(String t, int n) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
        child: Text('${t.toUpperCase()}  ·  $n', style: bs(12, w: FontWeight.w700, c: PV.green)),
      );
}
