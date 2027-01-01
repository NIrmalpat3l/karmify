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
      showKSheet<UpiApp>(context, UpiPicker(amount: amount, payee: payee, lastUsed: lastUsed, toPerson: toPerson, backTo: backTo));

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Pay ${inr(amount)} with', style: display(28)),
        Text('to $payee', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(16, color: K.muted)),
        const SizedBox(height: 18),
        FutureBuilder<List<UpiApp>>(
          future: Upi.apps(),
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const SizedBox(height: 120, child: Center(child: CircularProgressIndicator(strokeWidth: 3)));
            }
            if (snap.hasError) {
              return Text('Karmify couldn\'t list your UPI apps. Close this and try again.', style: body(16, color: K.bad, height: 1.4));
            }
            final apps = [...?snap.data];
            if (apps.isEmpty) {
              return Text('There are no UPI apps on this phone. Install GPay, PhonePe or any other, then come back.', style: body(16, color: K.muted, height: 1.4));
            }
            final i = apps.indexWhere((a) => a.package == lastUsed);
            if (i > 0) apps.insert(0, apps.removeAt(i));
            // A Wrap of fixed-width tiles sizes each row to its content,
            // so a longer label can never overflow its cell.
            return LayoutBuilder(builder: (context, c) {
              final across = MediaQuery.textScalerOf(context).scale(16) > 21 ? 3 : 4;
              final w = (c.maxWidth - (across - 1) * 8) / across;
              return Wrap(spacing: 8, runSpacing: 16, children: [
                for (final a in apps) SizedBox(width: w, child: _AppTile(app: a, last: a.package == lastUsed)),
              ]);
            });
          },
        ),
        const SizedBox(height: 18),
        Text(
          toPerson
              ? 'GPay opens with a QR, up to ₹2,000. Other apps open with the UPI ID copied, so you can paste it there.'
              : 'You confirm with your UPI PIN in that app, then come back $backTo.',
          style: body(15, color: K.muted, height: 1.35),
        ),
      ]);
}

/// A UPI app's own icon.
class AppIcon extends StatelessWidget {
  const AppIcon(this.app, {super.key, this.size = 56});
  final UpiApp app;
  final double size;
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(size * .25),
        child: app.icon == null
            ? Container(
                width: size,
                height: size,
                color: K.chip,
                alignment: Alignment.center,
                child: Text(app.label.isEmpty ? '?' : app.label[0].toUpperCase(), textScaler: TextScaler.noScaling, style: display(size * .45, color: K.text)),
              )
            : Image.memory(app.icon!, width: size, height: size, gaplessPlayback: true),
      );
}

class _AppTile extends StatelessWidget {
  const _AppTile({required this.app, required this.last});
  final UpiApp app;
  final bool last;
  @override
  Widget build(BuildContext context) => Pressable(
        onTap: () => Navigator.pop(context, app),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(19),
              border: Border.all(color: last ? K.accent : Colors.transparent, width: 2.5),
            ),
            child: AppIcon(app),
          ),
          const SizedBox(height: 4),
          // One long word, like "super.money", shrinks a little rather than break.
          if (app.label.contains(' '))
            Text(app.label, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: body(14, weight: FontWeight.w500, height: 1.15))
          else
            FittedBox(fit: BoxFit.scaleDown, child: Text(app.label, maxLines: 1, style: body(14, weight: FontWeight.w500, height: 1.15))),
          if (last) Text('Last used', style: body(13, weight: FontWeight.w600, color: K.accent, height: 1.2)),
        ]),
      );
}
