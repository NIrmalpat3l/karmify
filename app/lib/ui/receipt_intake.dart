import 'package:flutter/material.dart';

import '../core/money.dart';
import '../core/receipt_parser.dart';
import '../data/models.dart';
import 'accounts_screen.dart';
import 'pay_sheet.dart';
import 'widgets.dart';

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
            t.reference == null &&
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
  final waiting = store.waiting
      .where((p) => r.matchesAmount(p.amount) && DateTime.now().difference(p.startedAt).inHours < 24)
      .firstOrNull;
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
