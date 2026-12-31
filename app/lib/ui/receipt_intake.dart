import 'package:flutter/material.dart';

import '../core/money.dart';
import '../core/receipt_parser.dart';
import '../data/models.dart';
import 'accounts_screen.dart';
import 'pay_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

final _utr = RegExp(r'^\d{12}$');

/// The payment a receipt belongs to: one you have saved, or one still waiting.
class ReceiptMatch {
  const ReceiptMatch({this.txn, this.waiting, required this.sure});
  final Txn? txn;
  final PendingPayment? waiting;

  /// False when only the amount and time fit. Shops often have another name at
  /// the bank than on their QR, but it could also be another payment.
  final bool sure;

  Paise get amount => txn?.amount ?? waiting!.amount;
  DateTime get at => txn?.at ?? waiting!.startedAt;
  String get party => txn?.party ?? waiting!.payee;
}

/// Finds the payment [r] is the receipt of. The UPI reference settles it. After
/// that the amount has to match, the time has to be close if the receipt shows
/// one, and who was paid decides between several.
ReceiptMatch? findFor(Receipt r, List<Txn> txns, List<PendingPayment> waiting, DateTime now) {
  if (r.reference != null) {
    final exact = txns.where((t) => t.reference == r.reference).firstOrNull;
    if (exact != null) return ReceiptMatch(txn: exact, sure: true);
  }
  bool same(String? a, String? b) => a != null && b != null && a.trim().toLowerCase() == b.trim().toLowerCase();
  final at = r.at;
  final timed = at != null && r.timed;
  bool near(DateTime start, int minutes) => timed && start.difference(at).inMinutes.abs() <= minutes;
  bool possible(DateTime start) {
    if (now.difference(start).inHours >= 24) return false;
    if (timed) return near(start, 30);
    return at == null || DateUtils.isSameDay(start, at);
  }

  final nameless = r.payee == null && r.vpa == null;
  final all = <ReceiptMatch>[
    for (final t in txns)
      // Some apps' replies give a reference of their own, not the 12-digit one.
      if (t.isPayment && t.via != null && r.matchesAmount(t.amount) && possible(t.at) && (r.reference == null || !_utr.hasMatch(t.reference ?? '')))
        if (same(t.vpa, r.vpa) || same(t.counterparty, r.payee))
          ReceiptMatch(txn: t, sure: true)
        else if (t.byPin || near(t.at, 10))
          ReceiptMatch(txn: t, sure: nameless),
    for (final p in waiting)
      if (r.matchesAmount(p.amount) && possible(p.startedAt))
        if (same(p.vpa, r.vpa) || same(p.payee, r.payee))
          ReceiptMatch(waiting: p, sure: true)
        // A different UPI ID is probably another payment of the same amount,
        // unless the time fits: a receipt can show your own ID too.
        else if (r.vpa == null || near(p.startedAt, 10))
          ReceiptMatch(waiting: p, sure: nameless),
  ];
  final named = [for (final m in all) if (m.sure && !nameless) m];
  final fit = (named.isNotEmpty ? named : all)..sort((a, b) => b.at.compareTo(a.at)); // newest first
  if (!timed) return fit.firstOrNull;
  // You start a payment before its receipt's time, so the last one before it.
  // Receipts leave out the seconds, so it can have started within that minute.
  return fit.where((m) => m.at.isBefore(at.add(const Duration(minutes: 1)))).firstOrNull ?? fit.lastOrNull;
}

/// Handles a receipt, and holds back saving from the PIN until it's done.
Future<void> takeReceipt(BuildContext context, List<ReceiptLine> lines) async {
  final store = StoreScope.read(context);
  store.receiptComing = true;
  try {
    await store.refresh(); // another window may have saved the payment
    if (context.mounted) await handleSharedReceipt(context, lines);
  } finally {
    store.receiptComing = false;
  }
}

/// Decides what to do with a receipt shared to Karmify: open it ready to
/// split, or say why there's nothing to save.
Future<void> handleSharedReceipt(BuildContext context, List<ReceiptLine> lines) async {
  final store = StoreScope.read(context);
  final r = parseReceipt(lines, now: DateTime.now());
  if (r.isEmpty) {
    toast(context, 'No payment found there. Share the receipt screen that shows the amount.', ms: 5000);
    return;
  }

  if (r.status == ReceiptStatus.received) {
    toast(context, 'That\'s money you received. Add it from People or Accounts.', ms: 5000);
    return;
  }
  final failed = r.status == ReceiptStatus.failed;
  var match = findFor(r, store.txns, store.waiting, DateTime.now());
  // The next screen shows the details anyway, except for these.
  final silent = match?.txn == null ? failed || !r.timed || r.at == null : !failed;
  if (match != null && !match.sure && silent && !await _isIt(context, match, r)) match = null;
  if (!context.mounted) return;

  if (match?.txn case final saved?) {
    if (failed) {
      if (await _removeFailed(context, saved)) {
        await store.deleteTxn(saved);
        if (context.mounted) toast(context, 'Removed. No one owes you for it.', ms: 5000);
      }
      return;
    }
    final now = r.status == ReceiptStatus.paid ? await store.confirm(saved, source: 'receipt', reference: r.reference) : saved;
    if (!context.mounted) return;
    toast(context, 'You already saved this payment', ms: 5000);
    openTxn(context, now);
    return;
  }

  // The payment you started from Karmify, if this is its receipt.
  final waiting = match?.waiting;
  final what = r.amount == null ? 'This payment' : 'This ${inr(waiting?.amount ?? r.amount!)} payment';
  switch (r.status) {
    case ReceiptStatus.failed:
      if (waiting != null) await store.dropPending(waiting);
      if (context.mounted) toast(context, '$what failed, so nothing was saved', ms: 5000);
    case ReceiptStatus.processing:
      toast(context, '$what is still processing. Share it again once it\'s done.', ms: 5000);
    case ReceiptStatus.received:
    case ReceiptStatus.paid:
    case ReceiptStatus.unknown:
      await PaySheet.open(context, PaySheet.receipt(r, pending: waiting));
  }
}

Future<bool> _removeFailed(BuildContext context, Txn t) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('This payment failed', style: display(20, weight: FontWeight.w700)),
        content: Text('You have ${inr(t.amount)} to ${t.party} saved, from ${clock(t.at)}. Remove it, so no one owes you for it?',
            style: body(14, color: K.muted, height: 1.4)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text('Keep it', style: body(14, color: K.muted))),
          TextButton(onPressed: () => Navigator.pop(c, true), child: Text('Remove', style: body(14, weight: FontWeight.w700, color: K.coral))),
        ],
      ),
    ) ??
    false;

Future<bool> _isIt(BuildContext context, ReceiptMatch m, Receipt r) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Is it this payment?', style: display(20, weight: FontWeight.w700)),
        content: Text(
            '${inr(m.amount)} to ${m.party}, ${clock(m.at)}.\n\n'
            'The receipt says ${r.payee ?? r.vpa}. A shop can have another name at the bank than on its QR.',
            style: body(14, color: K.muted, height: 1.4)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text('No, another one', style: body(14, color: K.muted))),
          TextButton(onPressed: () => Navigator.pop(c, true), child: Text('Yes', style: body(14, weight: FontWeight.w700, color: K.lime))),
        ],
      ),
    ) ??
    false;
