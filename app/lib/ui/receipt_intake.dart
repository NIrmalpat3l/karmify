import 'package:flutter/material.dart';

import '../core/money.dart';
import '../core/receipt_parser.dart';
import '../data/models.dart';
import 'accounts_screen.dart';
import 'pay_sheet.dart';
import 'widgets.dart';

final _utr = RegExp(r'^\d{12}$');

/// Which waiting payment [r] is the receipt of. The amount has to match; who
/// was paid decides between several, then whichever started closest to it.
/// With a different UPI ID it's probably another payment of the same amount,
/// unless the time fits: a receipt can show your own ID too.
PendingPayment? waitingFor(Receipt r, List<PendingPayment> waiting, DateTime now) {
  bool same(String? a, String? b) => a != null && b != null && a.trim().toLowerCase() == b.trim().toLowerCase();
  final all = [for (final p in waiting) if (r.matchesAmount(p.amount) && now.difference(p.startedAt).inHours < 24) p];
  final named = [for (final p in all) if (same(p.vpa, r.vpa) || same(p.payee, r.payee)) p];
  final at = r.at;
  bool fits(PendingPayment p) => r.vpa == null || (at != null && p.startedAt.difference(at).inMinutes.abs() <= 10);
  final fit = named.isNotEmpty ? named : all.where(fits).toList();
  if (at != null) {
    fit.sort((a, b) => a.startedAt.difference(at).abs().compareTo(b.startedAt.difference(at).abs()));
  }
  return fit.firstOrNull;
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

  Txn? saved;
  if (r.reference != null) {
    for (final t in store.txns) {
      if (t.reference == r.reference) saved = t;
    }
  }
  // One you already confirmed on Home has no reference to compare, so go by
  // amount, time and who was paid.
  if (saved == null && r.at != null) {
    bool same(String? a, String? b) => a != null && b != null && a.toLowerCase() == b.toLowerCase();
    saved = store.txns
        .where((t) =>
            t.isPayment &&
            t.via != null &&
            // Some apps' replies give their own reference, not the UPI one.
            (r.reference == null || !_utr.hasMatch(t.reference ?? '')) &&
            r.matchesAmount(t.amount) &&
            t.at.difference(r.at!).inMinutes.abs() <= 30 &&
            (same(t.vpa, r.vpa) || same(t.counterparty, r.payee)))
        .firstOrNull;
  }
  if (saved != null) {
    toast(context, 'You already saved this payment', ms: 5000);
    openTxn(context, saved);
    return;
  }

  // The payment you started from Karmify, if this is its receipt.
  final waiting = waitingFor(r, store.waiting, DateTime.now());
  final what = r.amount == null ? 'This payment' : 'This ${inr(waiting?.amount ?? r.amount!)} payment';
  switch (r.status) {
    case ReceiptStatus.failed:
      if (waiting != null) await store.dropPending(waiting);
      if (context.mounted) toast(context, '$what failed, so nothing was saved', ms: 5000);
    case ReceiptStatus.processing:
      toast(context, '$what is still processing. Share it again once it\'s done.', ms: 5000);
    case ReceiptStatus.received:
      toast(context, 'That\'s money you received. Add it from People or Accounts.', ms: 5000);
    case ReceiptStatus.paid:
    case ReceiptStatus.unknown:
      await PaySheet.open(context, PaySheet.receipt(r, pending: waiting));
  }
}
