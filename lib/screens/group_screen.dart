import 'package:flutter/material.dart';
import '../models.dart';
import '../services/db_service.dart';
import '../theme.dart';
import '../widgets.dart';
import 'approval_screen.dart';
import 'discover_screen.dart';
import 'group_chat.dart';
import 'savings_screen.dart';
import 'sheets.dart';
import 'success_screen.dart';

class GroupScreen extends StatefulWidget {
  final String groupId;
  final int initialTab; // 0 = Chat, 1 = Wallet
  const GroupScreen({super.key, required this.groupId, this.initialTab = 0});
  @override
  State<GroupScreen> createState() => _GroupScreenState();
}

class _GroupScreenState extends State<GroupScreen> {
  bool _allMembers = false;

  @override
  Widget build(BuildContext context) => StreamBuilder<Group?>(
        stream: Db.group(widget.groupId),
        builder: (context, snap) {
          final g = snap.data;
          if (g == null) {
            return Scaffold(
              body: SafeArea(
                child: Column(children: [
                  const TopBar(title: 'Group'),
                  Expanded(child: Center(
                    child: snap.connectionState == ConnectionState.waiting
                        ? const CircularProgressIndicator(color: PV.navy)
                        : Text('This group no longer exists.', style: bs(14, c: PV.muted)),
                  )),
                ]),
              ),
            );
          }
          return DefaultTabController(
            length: 2,
            initialIndex: widget.initialTab,
            child: Scaffold(
              body: SafeArea(
                child: Column(children: [
                  _header(g),
                  TabBar(
                    labelColor: PV.navy,
                    unselectedLabelColor: PV.muted,
                    indicatorColor: PV.navy,
                    labelStyle: hs(14),
                    tabs: const [
                      Tab(icon: Icon(Icons.chat_bubble_outline, size: 20), text: 'Chat'),
                      Tab(icon: Icon(Icons.account_balance_wallet_outlined, size: 20), text: 'Wallet'),
                    ],
                  ),
                  Expanded(child: TabBarView(children: [GroupChat(group: g), _wallet(g)])),
                ]),
              ),
            ),
          );
        },
      );

  Widget _header(Group g) {
    final names = g.members.map((m) => m.uid == Db.uid ? 'You' : m.name.split(' ').first).join(', ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 4),
      child: Row(children: [
        IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.of(context).maybePop()),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => showGroupSettingsSheet(context, g),
            child: Row(children: [
              IconBox(groupIcon(g.category), size: 42),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(g.name, style: hs(17), maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(names, style: bs(12, c: PV.muted), maxLines: 1, overflow: TextOverflow.ellipsis),
                ]),
              ),
            ]),
          ),
        ),
        IconButton(icon: const Icon(Icons.person_add_alt_1_outlined), tooltip: 'Add people', onPressed: () => showAddMembers(context, g)),
        IconButton(icon: const Icon(Icons.more_vert), tooltip: 'Group settings', onPressed: () => showGroupSettingsSheet(context, g)),
      ]),
    );
  }

  Widget _wallet(Group g) {
    final progress = g.budgetLimit > 0 ? g.spent / g.budgetLimit : 0.0;
    final members = _allMembers ? g.members : g.members.take(4).toList();
    return ListView(padding: const EdgeInsets.fromLTRB(18, 14, 18, 30), children: [
      GradientCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text('TOTAL GROUP BALANCE', style: bs(11, w: FontWeight.w700, c: Colors.white)),
            const Icon(Icons.account_balance_wallet_outlined, color: Colors.white, size: 18),
          ]),
          const SizedBox(height: 12),
          Text(inr(g.balance), style: hs(36, c: Colors.white)),
          const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Divider(color: Colors.white24, height: 1)),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            _mini('Contributed', inr(g.contributed), Colors.white),
            _mini('Spent', inr(g.spent), Colors.white),
            _mini('Saved', inr(g.saved), const Color(0xFF34D399)),
          ]),
        ]),
      ),
      const SizedBox(height: 14),
      PvCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text('Spending Progress', style: hs(14)),
            Text(g.budgetLimit > 0 ? '${inr(g.budgetLimit)} Limit' : 'No limit set', style: bs(12, c: PV.muted)),
          ]),
          const SizedBox(height: 10),
          Progress(progress, color: progress > 0.9 ? PV.red : PV.navy),
          const SizedBox(height: 8),
          Text(g.budgetLimit > 0 ? '${(progress * 100).round()}% of budget used' : 'Set a limit in group settings',
              style: bs(11, w: FontWeight.w500, c: PV.muted)),
        ]),
      ),
      const SizedBox(height: 20),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        _action(Icons.add, 'Add Money', () => showAddMoneySheet(context, g)),
        _action(Icons.payments_outlined, 'Pay', () => showCustomPaySheet(context, g)),
        _action(Icons.explore_outlined, 'Discover', () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => DiscoverScreen(group: g)))),
        _action(Icons.call_split, 'Split', () => showSplitSheet(context, g)),
      ]),
      const SizedBox(height: 14),
      OutlineBtn(
        label: 'Group Savings',
        leading: const Icon(Icons.show_chart, size: 18, color: PV.green),
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SavingsScreen(group: g))),
      ),

      // pending approvals
      StreamBuilder<List<PayRequest>>(
        stream: Db.openRequests(g.id),
        builder: (context, rs) {
          final reqs = rs.data ?? const <PayRequest>[];
          if (reqs.isEmpty) return const SizedBox.shrink();
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            sectionTitle('Needs approval'),
            for (final r in reqs)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: PvCard(
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => ApprovalScreen(groupId: g.id, requestId: r.id))),
                  child: Row(children: [
                    IconBox(catIcon(r.category), bg: catColor(r.category), size: 46),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(r.title, style: hs(14), maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text(r.status == 'approved' ? 'Approved, ready to pay' : '${r.approvals} of ${g.memberIds.length} approved',
                            style: bs(12, c: r.status == 'approved' ? PV.green : PV.muted)),
                      ]),
                    ),
                    Text(inr(r.optimized), style: hs(15)),
                  ]),
                ),
              ),
          ]);
        },
      ),

      sectionTitle('${g.members.length} Members', trailing: g.members.length > 4
          ? GestureDetector(
              onTap: () => setState(() => _allMembers = !_allMembers),
              child: Text(_allMembers ? 'Show less' : 'See All', style: hs(14)),
            )
          : null),
      PvCard(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(children: [
          InkWell(
            onTap: () => showAddMembers(context, g),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(children: [
                const CircleAvatar(radius: 22, backgroundColor: PV.green, foregroundColor: Colors.white, child: Icon(Icons.person_add_alt_1)),
                const SizedBox(width: 14),
                Text('Add people from contacts', style: hs(15, c: PV.green)),
              ]),
            ),
          ),
          for (var i = 0; i < members.length; i++) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(children: [
                Avatar(members[i].initial),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(members[i].uid == Db.uid ? '${members[i].name} (You)' : members[i].name, style: hs(15)),
                    Text(members[i].role, style: bs(11, c: members[i].role == 'Admin' ? PV.green : PV.muted)),
                  ]),
                ),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(inr(members[i].contributed), style: hs(15)),
                  Text('Contributed', style: bs(10, c: PV.muted)),
                ]),
              ]),
            ),
          ],
        ]),
      ),

      StreamBuilder<List<Txn>>(
        stream: Db.transactions(g.id),
        builder: (context, ts) {
          final list = (ts.data ?? const <Txn>[]).take(5).toList();
          if (list.isEmpty) return const SizedBox.shrink();
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            sectionTitle('Recent payments'),
            for (final t in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: PvCard(
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => SuccessScreen(groupId: g.id, txnDocId: t.id))),
                  child: Row(children: [
                    IconBox(catIcon(t.category), bg: catColor(t.category), size: 46),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(t.title, style: hs(14), maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text('${fmtDate(t.date)} • ${t.method}', style: bs(11, c: PV.muted)),
                      ]),
                    ),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(inr(t.paid), style: hs(15)),
                      if (t.saved > 0) Text('Saved ${inr(t.saved)}', style: bs(10, w: FontWeight.w600, c: PV.green)),
                    ]),
                  ]),
                ),
              ),
          ]);
        },
      ),
    ]);
  }

  Widget _mini(String label, String value, Color c) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: bs(11, w: FontWeight.w700, c: Colors.white)),
        const SizedBox(height: 4),
        Text(value, style: hs(16, c: c)),
      ]);

  Widget _action(IconData icon, String label, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: 76,
          child: Column(children: [
            Container(
              width: 62, height: 62,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: PV.border)),
              child: Icon(icon, color: PV.navy),
            ),
            const SizedBox(height: 8),
            Text(label, style: bs(12, w: FontWeight.w600, c: PV.muted)),
          ]),
        ),
      );
}
