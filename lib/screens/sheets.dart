import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:share_plus/share_plus.dart';
import '../models.dart';
import '../services/auth_service.dart';
import '../services/contacts_service.dart';
import '../services/db_service.dart';
import '../services/payment_gateway.dart';
import '../theme.dart';
import '../widgets.dart';
import 'contact_picker_screen.dart';
import 'group_screen.dart';
import 'optimizer_screen.dart';

Future<T?> _sheet<T>(BuildContext context, Widget child) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      backgroundColor: PV.bg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (c) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(c).viewInsets.bottom),
        child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(22, 22, 22, 28), child: child),
      ),
    );

double _num(String s) => double.tryParse(s.replaceAll(',', '').trim()) ?? 0;

Widget _chips(List<String> items, String selected, ValueChanged<String> onTap) => Wrap(
      spacing: 8, runSpacing: 8,
      children: [
        for (final c in items)
          GestureDetector(
            onTap: () => onTap(c),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: c == selected ? PV.navy : Colors.white,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: c == selected ? PV.navy : PV.border),
              ),
              child: Text(c, style: bs(13, w: FontWeight.w600, c: c == selected ? Colors.white : PV.ink)),
            ),
          ),
      ],
    );

Widget _label(String t) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Text(t, style: bs(13, w: FontWeight.w600, c: PV.muted)),
    );

// ---------------- create group ----------------
/// Starts the WhatsApp-style flow: pick contacts, then name the group.
void showCreateGroupSheet(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ContactPickerScreen()));

/// Opens the contact picker to add people to [g].
void showAddMembers(BuildContext context, Group g) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => ContactPickerScreen(group: g)));

// ---------------- join group ----------------
void showJoinGroupSheet(BuildContext context) => _sheet(context, const _JoinGroup());

class _JoinGroup extends StatefulWidget {
  const _JoinGroup();
  @override
  State<_JoinGroup> createState() => _JoinGroupState();
}

class _JoinGroupState extends State<_JoinGroup> {
  final _code = TextEditingController();
  bool _busy = false;

  Future<void> _go() async {
    if (_code.text.trim().length < 4) return toast(context, 'Enter the invite code you were sent.');
    setState(() => _busy = true);
    try {
      final id = await Db.joinGroup(_code.text);
      if (!mounted) return;
      final nav = Navigator.of(context);
      nav.pop();
      nav.push(MaterialPageRoute(builder: (_) => GroupScreen(groupId: id)));
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        toast(context, e.toString());
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Join a group', style: hs(22)),
        const SizedBox(height: 6),
        Text('Ask the group admin for the 6-character invite code (Group settings).', style: bs(13, c: PV.muted)),
        _label('Invite code'),
        PvField(controller: _code, hint: 'e.g. K7P2QX', icon: Icons.vpn_key_outlined),
        const SizedBox(height: 22),
        PrimaryButton(label: 'Join group', loading: _busy, onPressed: _go),
      ]);
}

// ---------------- add money ----------------
void showAddMoneySheet(BuildContext context, Group g) => _sheet(context, _AddMoney(g));

class _AddMoney extends StatefulWidget {
  final Group g;
  const _AddMoney(this.g);
  @override
  State<_AddMoney> createState() => _AddMoneyState();
}

class _AddMoneyState extends State<_AddMoney> {
  final _amt = TextEditingController();
  bool _busy = false;

  Future<void> _go() async {
    final amount = _num(_amt.text);
    if (!amount.isFinite || amount <= 0) {
      toast(context, 'Enter an amount greater than zero.');
      return;
    }
    setState(() => _busy = true);
    var paymentId = '';
    try {
      paymentId = await PaymentGateway.collect(
        amount: amount,
        description: 'Contribution to ${widget.g.name}',
        email: Db.userEmail,
        name: Db.userName,
      );
      await Db.addMoney(widget.g.id, amount, paymentId: paymentId);
      if (!mounted) return;
      Navigator.of(context).pop();
      if (paymentId.isNotEmpty) toast(context, 'Payment successful (${inr(amount)}). Ref: $paymentId');
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        toast(context, paymentId.isEmpty
            ? e.toString()
            : 'Payment $paymentId went through but could not be added to the pool: $e. Share this reference with your group admin.');
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Add money to pool', style: hs(22)),
        _label('Amount'),
        PvField(controller: _amt, hint: '0', prefixText: '₹ ', keyboard: TextInputType.number),
        const SizedBox(height: 12),
        _chips(['500', '1000', '2000', '5000'], '', (v) => setState(() => _amt.text = v)),
        const SizedBox(height: 12),
        Text(
            PaymentGateway.usesRazorpay
                ? 'You\'ll pay securely with Razorpay (UPI, cards, netbanking). TEST MODE: no real money is charged.'
                : 'This records your contribution in the group ledger. Move the actual money to your group account/UPI separately.',
            style: bs(12, c: PV.muted)),
        const SizedBox(height: 18),
        PrimaryButton(label: PaymentGateway.usesRazorpay ? 'Pay with Razorpay' : 'Add to pool', loading: _busy, onPressed: _go),
      ]);
}

// ---------------- split calculator ----------------
void showSplitSheet(BuildContext context, Group g) => _sheet(context, _Split(g));

class _Split extends StatefulWidget {
  final Group g;
  const _Split(this.g);
  @override
  State<_Split> createState() => _SplitState();
}

class _SplitState extends State<_Split> {
  final _amt = TextEditingController();
  @override
  Widget build(BuildContext context) {
    final a = _num(_amt.text);
    final n = widget.g.members.length;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Split a bill', style: hs(22)),
      _label('Total amount'),
      PvField(controller: _amt, hint: '0', prefixText: '₹ ', keyboard: TextInputType.number, onChanged: (_) => setState(() {})),
      const SizedBox(height: 16),
      PvCard(
        child: Column(children: [
          Text('Each of $n members pays', style: bs(13, c: PV.muted)),
          const SizedBox(height: 6),
          Text(inr(n == 0 ? 0 : a / n, decimals: true), style: hs(30)),
        ]),
      ),
      const SizedBox(height: 14),
      Text('Bills paid from the pool are split automatically after approval (see Pay).', style: bs(12, c: PV.muted)),
    ]);
  }
}

// ---------------- custom pay ----------------
void showCustomPaySheet(BuildContext context, Group g) => _sheet(context, _CustomPay(g));

class _CustomPay extends StatefulWidget {
  final Group g;
  const _CustomPay(this.g);
  @override
  State<_CustomPay> createState() => _CustomPayState();
}

class _CustomPayState extends State<_CustomPay> {
  final _title = TextEditingController();
  final _merchant = TextEditingController();
  final _amt = TextEditingController();
  String _cat = 'Food';

  void _go() {
    final a = _num(_amt.text);
    if (_title.text.trim().isEmpty || a <= 0) return toast(context, 'Enter what you are paying for and the amount.');
    final nav = Navigator.of(context);
    nav.pop();
    nav.push(MaterialPageRoute(
      builder: (_) => OptimizerScreen(
        group: widget.g,
        title: _title.text.trim(),
        merchant: _merchant.text.trim().isEmpty ? 'Merchant' : _merchant.text.trim(),
        category: _cat,
        amount: a,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('New payment', style: hs(22)),
        _label('What are you paying for?'),
        PvField(controller: _title, hint: 'Hotel booking, Dinner bill'),
        _label('Merchant (optional)'),
        PvField(controller: _merchant, hint: 'MakeMyTrip, Dineout'),
        _label('Amount'),
        PvField(controller: _amt, hint: '0', prefixText: '₹ ', keyboard: TextInputType.number),
        _label('Category'),
        _chips(['Travel', 'Food', 'Shopping', 'Stay', 'Bills', 'Other'], _cat, (c) => setState(() => _cat = c)),
        const SizedBox(height: 22),
        PrimaryButton(label: 'Find cheapest way to pay', onPressed: _go),
      ]);
}

// ---------------- group settings ----------------
void showGroupSettingsSheet(BuildContext context, Group g) => _sheet(context, _Settings(g));

class _Settings extends StatefulWidget {
  final Group g;
  const _Settings(this.g);
  @override
  State<_Settings> createState() => _SettingsState();
}

class _SettingsState extends State<_Settings> {
  late final _budget = TextEditingController(text: widget.g.budgetLimit.round().toString());
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final admin = widget.g.adminId == Db.uid;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Group settings', style: hs(22)),
      _label('Invite code'),
      PvCard(
        child: Row(children: [
          Expanded(child: Text(widget.g.inviteCode, style: hs(24))),
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: widget.g.inviteCode));
              toast(context, 'Invite code copied. Share it with your friends.');
            },
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('Copy'),
          ),
        ]),
      ),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: OutlineBtn(
            label: 'Share',
            leading: const Icon(Icons.share, size: 18),
            onPressed: () => SharePlus.instance.share(ShareParams(text: inviteText(group: widget.g))),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: OutlineBtn(
            label: 'Add people',
            leading: const Icon(Icons.person_add_alt, size: 18),
            onPressed: () {
              Navigator.of(context).pop();
              showAddMembers(context, widget.g);
            },
          ),
        ),
      ]),
      if (admin) ...[
        _label('Spending limit'),
        PvField(controller: _budget, hint: '0', prefixText: '₹ ', keyboard: TextInputType.number),
        const SizedBox(height: 18),
        PrimaryButton(
          label: 'Save limit',
          loading: _busy,
          onPressed: () async {
            setState(() => _busy = true);
            try {
              await Db.setBudget(widget.g.id, _num(_budget.text));
              if (mounted) Navigator.of(context).pop();
            } catch (e) {
              if (mounted) {
                setState(() => _busy = false);
                toast(context, e.toString());
              }
            }
          },
        ),
      ] else
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Text('Only the group admin can change the spending limit.', style: bs(12, c: PV.muted)),
        ),
    ]);
  }
}

// ---------------- profile ----------------
void showProfileSheet(BuildContext context) {
  final u = FirebaseAuth.instance.currentUser;
  _sheet(
    context,
    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Avatar((u?.displayName ?? u?.email ?? '?').trim().isEmpty ? '?' : (u?.displayName ?? u?.email ?? '?').trim()[0].toUpperCase(), size: 54),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(u?.displayName ?? 'Member', style: hs(18)),
            Text(u?.email ?? '', style: bs(13, c: PV.muted)),
          ]),
        ),
      ]),
      const SizedBox(height: 18),
      StreamBuilder<String>(
        stream: Db.myPhone(),
        builder: (context, snap) {
          final phone = snap.data ?? '';
          return PvCard(
            onTap: () {
              Navigator.of(context).pop();
              showPhoneSheet(context, current: phone);
            },
            child: Row(children: [
              const Icon(Icons.phone_iphone, color: PV.navy),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(phone.isEmpty ? 'Verify your mobile number' : phone, style: hs(15)),
                  Text(phone.isEmpty ? 'Lets friends find you from their contacts' : 'Verified · friends can find you', style: bs(12, c: phone.isEmpty ? PV.muted : PV.green)),
                ]),
              ),
              const Icon(Icons.edit_outlined, size: 18, color: PV.muted),
            ]),
          );
        },
      ),
      const SizedBox(height: 14),
      OutlineBtn(
        label: 'Sign out',
        leading: const Icon(Icons.logout, size: 18),
        onPressed: () async {
          Navigator.of(context).pop();
          await AuthService.signOut();
        },
      ),
    ]),
  );
}

// ---------------- phone number (SMS verification) ----------------
void showPhoneSheet(BuildContext context, {String current = ''}) => _sheet(context, _Phone(current));

class _Phone extends StatefulWidget {
  final String current;
  const _Phone(this.current);
  @override
  State<_Phone> createState() => _PhoneState();
}

class _PhoneState extends State<_Phone> {
  late final _num = TextEditingController(text: widget.current.startsWith('+91') ? widget.current.substring(3) : widget.current);
  final _code = TextEditingController();
  String? _verificationId, _e164;
  int? _resendToken;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _num.dispose();
    _code.dispose();
    super.dispose();
  }

  void _fail(String msg) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = msg;
    });
  }

  Future<void> _send({bool resend = false}) async {
    final e164 = ContactsService.normalize(_num.text);
    if (e164 == null) return _fail('Enter a valid mobile number.');
    setState(() {
      _busy = true;
      _error = null;
      _e164 = e164;
    });
    try {
      await AuthService.sendPhoneCode(
        e164,
        resendToken: resend ? _resendToken : null,
        codeSent: (id, token) {
          if (!mounted) return;
          setState(() {
            _verificationId = id;
            _resendToken = token;
            _busy = false;
          });
        },
        autoVerified: (cred) => _finish(cred), // Android read the SMS for us
        failed: _fail,
      );
    } catch (e) {
      _fail(AuthService.friendly(e));
    }
  }

  Future<void> _verify() async {
    if (_verificationId == null) return;
    if (_code.text.trim().length < 6) return _fail('Enter the 6-digit code from the SMS.');
    await _finish(AuthService.credential(_verificationId!, _code.text));
  }

  Future<void> _finish(PhoneAuthCredential cred) async {
    if (mounted) {
      setState(() {
        _busy = true;
        _error = null;
      });
    }
    try {
      final saved = await AuthService.linkPhone(cred);
      unawaited(ContactsService.sync(refresh: true, askPermission: false).then((_) {}, onError: (_) {}));
      if (!mounted) return;
      Navigator.of(context).pop();
      toast(context, 'Verified $saved. Friends with your number can now add you to groups.');
    } catch (e) {
      _fail(e is PvError ? e.message : AuthService.friendly(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final codeStep = _verificationId != null;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(codeStep ? 'Enter the code' : 'Verify your mobile number', style: hs(22)),
      const SizedBox(height: 6),
      Text(
          codeStep
              ? 'We sent a 6-digit code by SMS to $_e164.'
              : 'We\'ll send a one-time code by SMS. Friends who have your number can then find you and add you to groups. '
                  'Your number is never shown to other users; contact matching uses a one-way hash.',
          style: bs(13, c: PV.muted)),
      if (!codeStep) ...[
        _label('Mobile number'),
        PvField(controller: _num, hint: '98765 43210', prefixText: '+91 ', icon: Icons.phone_iphone, keyboard: TextInputType.phone),
      ] else ...[
        _label('Code'),
        PvField(controller: _code, hint: '6-digit code', icon: Icons.sms_outlined, keyboard: TextInputType.number),
        Row(children: [
          TextButton(onPressed: _busy ? null : () => setState(() => _verificationId = null), child: const Text('Change number')),
          const Spacer(),
          TextButton(onPressed: _busy ? null : () => _send(resend: true), child: const Text('Resend code')),
        ]),
      ],
      if (_error != null)
        Container(
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: const Color(0xFFFDE8E8), borderRadius: BorderRadius.circular(12)),
          child: Text(_error!, style: bs(13, c: PV.red)),
        ),
      const SizedBox(height: 18),
      PrimaryButton(label: codeStep ? 'Verify' : 'Send code', loading: _busy, onPressed: codeStep ? _verify : _send),
    ]);
  }
}
