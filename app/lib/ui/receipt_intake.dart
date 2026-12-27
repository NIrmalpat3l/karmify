import 'package:flutter/material.dart';

import '../core/money.dart';
import '../core/receipt_parser.dart';
import '../data/models.dart';
import 'accounts_screen.dart';
import 'pay_sheet.dart';
import 'theme.dart';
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

/// The saved payment [r] is the receipt of, if you already have it.
Txn? savedFor(Receipt r, List<Txn> txns, DateTime now) {
  bool same(String? a, String? b) => a != null && b != null && a.trim().toLowerCase() == b.trim().toLowerCase();
  if (r.reference != null) {
    final exact = txns.where((t) => t.reference == r.reference).firstOrNull;
    if (exact != null) return exact;
  }
  // Without a reference to compare, go by amount, time and who was paid. Some
  // apps' replies give their own reference, not the UPI one.
  final open = [
    for (final t in txns)
      if (t.isPayment && t.via != null && (r.reference == null || !_utr.hasMatch(t.reference ?? '')) && r.matchesAmount(t.amount)) t,
  ];
  if (r.at case final at?) {
    final named = open
        .where((t) => t.at.difference(at).inMinutes.abs() <= 30 && (same(t.vpa, r.vpa) || same(t.counterparty, r.payee)))
        .firstOrNull;
    if (named != null) return named;
  }
  // Saved from your PIN, so its receipt is still to come: match it like a
  // payment that's waiting, even if the shop's name differs from its QR.
  final byPin = [for (final t in open) if (t.byPin) t];
  final p = waitingFor(r, [for (final t in byPin) PendingPayment(t.amount, t.note ?? '', t.counterparty ?? '', t.vpa ?? '', t.at)], now);
  return p == null ? null : byPin.firstWhere((t) => t.at == p.startedAt);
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

  final saved = savedFor(r, store.txns, DateTime.now());
  if (saved != null) {
    if (r.status == ReceiptStatus.failed) {
      if (await _removeFailed(context, saved)) {
        await store.deleteTxn(saved);
        if (context.mounted) toast(context, 'Removed. No one owes you for it.', ms: 5000);
      }
      return;
    }
    if (r.status == ReceiptStatus.paid) await store.confirm(saved, source: 'receipt', reference: r.reference);
    if (!context.mounted) return;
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
