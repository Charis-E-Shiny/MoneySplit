import 'package:flutter/material.dart';
import '../models.dart';
import '../services/db_service.dart';
import '../theme.dart';
import '../widgets.dart';
import 'approval_screen.dart';
import 'sheets.dart';
import 'success_screen.dart';

/// Real-time group chat. Money events (contributions, payment requests,
/// payments) are posted into the chat as cards.
class GroupChat extends StatefulWidget {
  final Group group;
  const GroupChat({super.key, required this.group});
  @override
  State<GroupChat> createState() => _GroupChatState();
}

class _GroupChatState extends State<GroupChat> {
  final _ctrl = TextEditingController();
  late final Stream<List<ChatMessage>> _stream = Db.messages(widget.group.id);
  String _lastSeenId = '';
  bool _sending = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final t = _ctrl.text.trim();
    if (t.isEmpty || _sending) return;
    setState(() => _sending = true);
    _ctrl.clear();
    try {
      await Db.sendMessage(widget.group.id, t);
    } catch (e) {
      if (mounted) {
        _ctrl.text = t;
        toast(context, 'Message not sent: $e');
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _markRead(List<ChatMessage> msgs) {
    if (msgs.isEmpty || msgs.first.id == _lastSeenId) return;
    _lastSeenId = msgs.first.id;
    Db.markRead(widget.group.id).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        Expanded(
          child: StreamBuilder<List<ChatMessage>>(
            stream: _stream,
            builder: (context, snap) {
              if (snap.hasError) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text('Could not load messages.\n${snap.error}', style: bs(13, c: PV.red), textAlign: TextAlign.center),
                  ),
                );
              }
              if (!snap.hasData) return const Center(child: CircularProgressIndicator(color: PV.navy));
              final msgs = snap.data!; // newest first
              _markRead(msgs);
              if (msgs.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text('Say hi to your group 👋\nPayments and contributions will show up here too.',
                        style: bs(14, c: PV.muted), textAlign: TextAlign.center),
                  ),
                );
              }
              return ListView.builder(
                reverse: true,
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                itemCount: msgs.length,
                itemBuilder: (context, i) {
                  final m = msgs[i];
                  final older = i + 1 < msgs.length ? msgs[i + 1] : null;
                  final newDay = older == null || !_sameDay(older.createdAt, m.createdAt);
                  final grouped = older != null && !newDay && older.senderId == m.senderId && older.type == 'text';
                  return Column(children: [
                    if (newDay) _dayChip(m.createdAt),
                    _message(m, showName: !grouped),
                  ]);
                },
              );
            },
          ),
        ),
        _composer(),
      ]);

  bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  Widget _dayChip(DateTime d) {
    final now = DateTime.now();
    final y = now.subtract(const Duration(days: 1));
    final label = _sameDay(d, now) ? 'Today' : _sameDay(d, y) ? 'Yesterday' : '${d.day} ${monthName(d.month)} ${d.year}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Pill(label, fg: PV.muted, bg: PV.chip),
    );
  }

  String _time(DateTime d) {
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour >= 12 ? 'pm' : 'am'}';
  }

  Widget _message(ChatMessage m, {required bool showName}) {
    switch (m.type) {
      case 'system':
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(color: const Color(0xFFFFF4D6), borderRadius: BorderRadius.circular(10)),
              child: Text(m.text, style: bs(12, c: const Color(0xFF6B5300)), textAlign: TextAlign.center),
            ),
          ),
        );
      case 'money':
      case 'request':
      case 'payment':
        return _eventCard(m);
      default:
        return _bubble(m, showName: showName);
    }
  }

  Widget _bubble(ChatMessage m, {required bool showName}) {
    final mine = m.senderId == Db.uid;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
        margin: EdgeInsets.only(top: showName ? 6 : 2, bottom: 2),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
        decoration: BoxDecoration(
          color: mine ? PV.navy : Colors.white,
          border: mine ? null : Border.all(color: PV.border),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16), topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(mine ? 16 : 4), bottomRight: Radius.circular(mine ? 4 : 16),
          ),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (!mine && showName)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(m.senderName, style: bs(12, w: FontWeight.w700, c: _nameColor(m.senderId))),
            ),
          Text(m.text, style: bs(15, c: mine ? Colors.white : PV.ink).copyWith(height: 1.3)),
          const SizedBox(height: 2),
          Align(
            alignment: Alignment.bottomRight,
            child: Text(_time(m.createdAt), style: bs(10, c: mine ? Colors.white60 : PV.muted)),
          ),
        ]),
      ),
    );
  }

  Color _nameColor(String uid) {
    const colors = [Color(0xFF0E7490), Color(0xFF7C3AED), Color(0xFFB45309), Color(0xFF059669), Color(0xFFBE185D), Color(0xFF1D4ED8)];
    return colors[uid.hashCode.abs() % colors.length];
  }

  Widget _eventCard(ChatMessage m) {
    final amount = (m.data['amount'] as num?)?.toDouble() ?? 0;
    final (IconData icon, Color bg, String label) = switch (m.type) {
      'money' => (Icons.add_card, PV.mint, 'Added to pool'),
      'request' => (Icons.how_to_vote_outlined, const Color(0xFFE0F0FF), 'Payment request'),
      _ => (Icons.check_circle_outline, PV.mint, 'Paid from pool'),
    };
    VoidCallback? onTap;
    final rid = (m.data['requestId'] ?? '').toString();
    final tid = (m.data['txnId'] ?? '').toString();
    if (m.type == 'request' && rid.isNotEmpty) {
      onTap = () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ApprovalScreen(groupId: widget.group.id, requestId: rid)));
    } else if (m.type == 'payment' && tid.isNotEmpty) {
      onTap = () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SuccessScreen(groupId: widget.group.id, txnDocId: tid)));
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 24),
      child: PvCard(
        onTap: onTap,
        radius: 18,
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          IconBox(icon, bg: bg, size: 44),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label.toUpperCase(), style: bs(10, w: FontWeight.w800, c: PV.muted)),
              Text(m.text, style: hs(14), maxLines: 2, overflow: TextOverflow.ellipsis),
              Text('${m.senderName} · ${_time(m.createdAt)}', style: bs(11, c: PV.muted)),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(inr(amount), style: hs(16)),
            if (onTap != null) Text(m.type == 'request' ? 'Vote ›' : 'Receipt ›', style: bs(11, w: FontWeight.w700, c: PV.green)),
          ]),
        ]),
      ),
    );
  }

  Widget _composer() => SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
          decoration: const BoxDecoration(color: PV.bg, border: Border(top: BorderSide(color: PV.border))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            IconButton(
              icon: const Icon(Icons.add_circle_outline, color: PV.navy),
              tooltip: 'Money actions',
              onPressed: () => showModalBottomSheet(
                context: context,
                showDragHandle: true,
                builder: (c) => SafeArea(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    ListTile(
                      leading: const Icon(Icons.add_card, color: PV.green),
                      title: const Text('Add money to pool'),
                      onTap: () {
                        Navigator.of(c).pop();
                        showAddMoneySheet(context, widget.group);
                      },
                    ),
                    ListTile(
                      leading: const Icon(Icons.payments_outlined, color: PV.navy),
                      title: const Text('Request a payment'),
                      onTap: () {
                        Navigator.of(c).pop();
                        showCustomPaySheet(context, widget.group);
                      },
                    ),
                    ListTile(
                      leading: const Icon(Icons.call_split, color: PV.navy),
                      title: const Text('Split a bill'),
                      onTap: () {
                        Navigator.of(c).pop();
                        showSplitSheet(context, widget.group);
                      },
                    ),
                  ]),
                ),
              ),
            ),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24), border: Border.all(color: PV.border)),
                child: TextField(
                  controller: _ctrl,
                  minLines: 1,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(hintText: 'Message', border: InputBorder.none),
                  onSubmitted: (_) => _send(),
                ),
              ),
            ),
            const SizedBox(width: 6),
            FloatingActionButton.small(
              elevation: 0,
              backgroundColor: PV.green,
              foregroundColor: Colors.white,
              onPressed: _send,
              child: const Icon(Icons.send),
            ),
          ]),
        ),
      );
}
