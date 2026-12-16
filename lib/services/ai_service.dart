import '../env.dart';
import '../models.dart';
import '../theme.dart';
import 'gemini.dart';

class ChatMsg {
  final bool fromUser;
  final String text;
  final DateTime time;
  ChatMsg(this.fromUser, this.text) : time = DateTime.now();
}

/// "Ask Paisa Vasool". Uses Gemini with live Google Search when a key is set
/// (GEMINI_API_KEY_CHAT or GEMINI_API_KEY); otherwise answers basic pool
/// questions offline.
class AiService {
  static String _system(Group g) {
    final members = g.members.map((m) => '${m.name} (${inr(m.contributed)})').join(', ');
    final n = DateTime.now();
    return 'You are "Paisa Vasool", a concise finance assistant inside a group-wallet app for Indian users. '
        'Today is ${n.day} ${monthName(n.month)} ${n.year}. '
        'Always use the rupee symbol and Indian number formatting. Be brief (under 120 words). '
        'For deals, prices or payment offers (bank cards, UPI cashback, wallets), use Google Search for current information '
        'and name where you found it. Never invent offers or prices; if you cannot find one, say so.\n\n'
        'Group: ${g.name} (${g.category}), ${g.memberIds.length} members: $members.\n'
        'Pool balance: ${inr(g.balance)}. Contributed: ${inr(g.contributed)}. Spent: ${inr(g.spent)}. '
        'Total saved via optimized payments: ${inr(g.saved)}. Budget limit: ${inr(g.budgetLimit)}.';
  }

  static Future<String> ask(Group g, List<ChatMsg> history, String prompt) async {
    if (!Env.hasGemini) return _local(g, prompt);
    try {
      final r = await Gemini.generate(
        task: GeminiTask.chat,
        system: _system(g),
        contents: [
          for (final m in history)
            {'role': m.fromUser ? 'user' : 'model', 'parts': [{'text': m.text}]},
          {'role': 'user', 'parts': [{'text': prompt}]},
        ],
        fallbackWithoutSearch: true,
      );
      if (!r.searched) {
        return '${r.text}\n\n(Live web search is unavailable right now, so this answer could not check current offers or prices.)';
      }
      if (r.sources.isEmpty) return r.text;
      final seen = <String>{};
      final names = [for (final s in r.sources) if (seen.add(s.title)) s.title].take(3).join(', ');
      return '${r.text}\n\nSources: $names';
    } catch (e) {
      return 'I could not reach the AI service: $e\n\nHere is what I can tell you offline:\n\n${_local(g, prompt)}';
    }
  }

  // ---------- offline assistant (no live data) ----------
  static String _local(Group g, String prompt) {
    final p = prompt.toLowerCase();
    if (p.contains('save') || p.contains('saving')) {
      return 'Your "${g.name}" group has saved ${inr(g.saved)} so far by paying through optimized methods. '
          'Open Group Savings for the monthly trend.';
    }
    if (p.contains('balance') || p.contains('pool') || p.contains('budget')) {
      return 'Pool balance: ${inr(g.balance)}. Spent ${inr(g.spent)} of your ${inr(g.budgetLimit)} budget. '
          'Pending approvals: ${inr(g.pendingAmount)}.';
    }
    final m = RegExp(r'(\d[\d,]*(?:\.\d+)?)').firstMatch(p.replaceAll('₹', ''));
    final amount = m == null ? null : double.tryParse(m.group(1)!.replaceAll(',', ''));
    if (amount != null && amount > 0) {
      return g.balance >= amount
          ? 'Your pool has ${inr(g.balance)}, enough to cover ${inr(amount)}.'
          : 'Your pool has ${inr(g.balance)}, so add ${inr(amount - g.balance)} before paying ${inr(amount)}.';
    }
    return 'Offline I can show your pool balance and savings. '
        '${Env.hasGemini ? '' : 'Add a GEMINI_API_KEY in .env for live deals and offers.'}';
  }
}
