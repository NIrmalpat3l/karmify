import 'package:flutter/material.dart';

import '../core/money.dart';
import '../platform/upi.dart';
import 'theme.dart';
import 'widgets.dart';

/// Bottom sheet listing every UPI app installed on the phone, like a
/// checkout page. Returns the app picked, or null.
class UpiPicker extends StatelessWidget {
  const UpiPicker({super.key, required this.amount, required this.payee, this.lastUsed, this.toPerson = false, this.backTo = 'here'});
  final Paise amount;
  final String payee;
  final String? lastUsed;

  /// Only Google Pay opens a payment to a person filled in; say so.
  final bool toPerson;

  /// Where you go after paying, as in "come back here".
  final String backTo;

  static Future<UpiApp?> show(BuildContext context, {required Paise amount, required String payee, String? lastUsed, bool toPerson = false, String backTo = 'here'}) =>
      showModalBottomSheet<UpiApp>(
        context: context,
        backgroundColor: K.surface,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        builder: (_) => UpiPicker(amount: amount, payee: payee, lastUsed: lastUsed, toPerson: toPerson, backTo: backTo),
      );

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Center(
            child: Container(width: 40, height: 4, decoration: BoxDecoration(color: K.line2, borderRadius: BorderRadius.circular(2))),
          ),
          const SizedBox(height: 18),
          Text('Pay ${inr(amount)} with', style: display(24, weight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text('to $payee', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(13, color: K.muted)),
          const SizedBox(height: 18),
          FutureBuilder<List<UpiApp>>(
            future: Upi.apps(),
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const SizedBox(height: 120, child: Center(child: CircularProgressIndicator(color: K.lime, strokeWidth: 2)));
              }
              if (snap.hasError) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text('Could not list UPI apps: ${snap.error}', style: body(13, color: K.coral, height: 1.5)),
                );
              }
              final apps = [...?snap.data];
              if (apps.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text('No UPI apps found on this phone. Install GPay, PhonePe or any UPI app.',
                      style: body(14, color: K.muted, height: 1.5)),
                );
              }
              final i = apps.indexWhere((a) => a.package == lastUsed);
              if (i > 0) apps.insert(0, apps.removeAt(i));
              // A Wrap of fixed-width tiles sizes each row to its content,
              // so a longer label can never overflow its cell.
              return LayoutBuilder(builder: (context, c) {
                final w = (c.maxWidth - 3 * 8) / 4;
                return Wrap(spacing: 8, runSpacing: 14, children: [
                  for (final (n, a) in apps.indexed)
                    SizedBox(
                      width: w,
                      child: Rise(delay: stagger(n, stepMs: 35), child: _AppTile(app: a, last: a.package == lastUsed)),
                    ),
                ]);
              });
            },
          ),
          const SizedBox(height: 8),
          Text(
            toPerson
                ? 'GPay opens filled in, up to ₹2,000. In other apps, scan the QR again or paste the UPI ID, which Karmify copies for you.'
                : 'You confirm with your UPI PIN in that app, then come back $backTo.',
            style: body(12, color: K.muted, height: 1.4),
          ),
        ]),
      ),
    );
  }
}

class _AppTile extends StatelessWidget {
  const _AppTile({required this.app, required this.last});
  final UpiApp app;
  final bool last;
  @override
  Widget build(BuildContext context) => Pressable(
        semanticLabel: 'Pay with ${app.label}',
        onTap: () => Navigator.pop(context, app),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
            Container(
              width: 64,
              height: 64,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: K.chip,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: last ? K.lime : K.line, width: last ? 2 : 1),
              ),
              child: app.icon == null
                  ? Center(child: Text(app.label.isEmpty ? '?' : app.label[0].toUpperCase(), style: display(24)))
                  : ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(app.icon!, gaplessPlayback: true)),
            ),
            if (last)
              Positioned(
                top: -9,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: K.lime, borderRadius: BorderRadius.circular(6)),
                  child: Text('Last used', style: body(9, weight: FontWeight.w700, color: K.bg)),
                ),
              ),
          ]),
          const SizedBox(height: 6),
          Text(
            app.label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: body(12, weight: FontWeight.w500, height: 1.2),
          ),
        ]),
      );
}
