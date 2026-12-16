import 'package:flutter/material.dart';
import '../services/contacts_service.dart';
import '../services/db_service.dart';
import '../theme.dart';
import '../widgets.dart';
import 'group_screen.dart';

/// Step 2 of creating a group: name, type and limit, with the picked members.
class NewGroupScreen extends StatefulWidget {
  final List<PvContact> members;
  const NewGroupScreen({super.key, required this.members});
  @override
  State<NewGroupScreen> createState() => _NewGroupScreenState();
}

class _NewGroupScreenState extends State<NewGroupScreen> {
  final _name = TextEditingController();
  final _budget = TextEditingController();
  String _cat = 'Travel';
  bool _busy = false;

  static const _types = [
    ('Travel', Icons.flight_takeoff),
    ('Flatmates', Icons.home_outlined),
    ('Event', Icons.celebration_outlined),
    ('Daily', Icons.today_outlined),
  ];

  @override
  void dispose() {
    _name.dispose();
    _budget.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_name.text.trim().isEmpty) return toast(context, 'Give your group a name.');
    setState(() => _busy = true);
    try {
      final budget = double.tryParse(_budget.text.replaceAll(',', '').trim()) ?? 0;
      final id = await Db.createGroup(_name.text, _cat, budget, members: widget.members);
      if (!mounted) return;
      Navigator.of(context).popUntil((r) => r.isFirst);
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => GroupScreen(groupId: id)));
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        toast(context, e.toString());
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Column(children: [
            const TopBar(title: 'New group', subtitle: 'Add a name and type'),
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 24), children: [
                Row(children: [
                  IconBox(groupIcon(_cat), size: 62),
                  const SizedBox(width: 14),
                  Expanded(child: PvField(controller: _name, hint: 'Group name (e.g. Goa Trip)')),
                ]),
                const SizedBox(height: 22),
                Text('Type', style: bs(13, w: FontWeight.w600, c: PV.muted)),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final t in _types)
                    ChoiceChip(
                      avatar: Icon(t.$2, size: 18, color: _cat == t.$1 ? Colors.white : PV.navy),
                      label: Text(t.$1),
                      selected: _cat == t.$1,
                      showCheckmark: false,
                      selectedColor: PV.navy,
                      labelStyle: bs(13, w: FontWeight.w600, c: _cat == t.$1 ? Colors.white : PV.ink),
                      onSelected: (_) => setState(() => _cat = t.$1),
                    ),
                ]),
                const SizedBox(height: 22),
                Text('Spending limit (optional)', style: bs(13, w: FontWeight.w600, c: PV.muted)),
                const SizedBox(height: 8),
                PvField(controller: _budget, hint: '20000', prefixText: '₹ ', keyboard: TextInputType.number),
                const SizedBox(height: 24),
                Text('Members: ${widget.members.length + 1}', style: bs(13, w: FontWeight.w600, c: PV.muted)),
                const SizedBox(height: 10),
                Wrap(spacing: 14, runSpacing: 12, children: [
                  _person('You', 'Y'),
                  for (final m in widget.members) _person(m.name.split(' ').first, m.initial),
                ]),
                if (widget.members.isEmpty) ...[
                  const SizedBox(height: 10),
                  Text('You can add members or share an invite code after creating the group.', style: bs(12, c: PV.muted)),
                ],
              ]),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: PrimaryButton(label: 'Create group', loading: _busy, onPressed: _create),
              ),
            ),
          ]),
        ),
      );

  Widget _person(String name, String initial) => SizedBox(
        width: 60,
        child: Column(children: [
          Avatar(initial, size: 48),
          const SizedBox(height: 4),
          Text(name, style: bs(11), maxLines: 1, overflow: TextOverflow.ellipsis),
        ]),
      );
}
