import 'package:flutter/material.dart';

import '../data/models.dart';
import '../platform/upi.dart';
import 'pay_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

/// What another app's checkout sees after picking Karmify: the payment, ready
/// to split and hand to a real UPI app.
class PayRequestScreen extends StatefulWidget {
  const PayRequestScreen(this.request, {super.key});
  final PayRequest request;

  /// Closes the checkout window. The toast shows over the app that asked.
  static Future<void> finish({Txn? saved, UpiStatus? status}) => Upi.finishRequest(
      say: saved != null
          ? (saved.unsure ? 'Saved in Karmify, not confirmed' : 'Saved in Karmify')
          : switch (status) {
              UpiStatus.success || UpiStatus.failure || UpiStatus.cancelled => null,
              _ => 'Karmify will ask if it went through',
            });

  @override
  State<PayRequestScreen> createState() => _PayRequestScreenState();
}

class _PayRequestScreenState extends State<PayRequestScreen> {
  PayRequest get request => widget.request;

  bool _wrapping = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (request.restored && !_wrapping) _wrapUp();
  }

  /// Android closed this window after the payment was handed to a UPI app, so
  /// don't offer to pay it a second time.
  Future<void> _wrapUp() async {
    _wrapping = true;
    final store = StoreScope.read(context);
    await store.readLateReplies();
    final p = store.waiting.where((p) => p.link == request.link).firstOrNull;
    if (p == null) return Upi.finishRequest(); // Karmify already dealt with it
    // If that can't tell, Karmify looks again, or asks, when you open it.
    await PayRequestScreen.finish(saved: await store.settleByPin(p));
  }

  @override
  Widget build(BuildContext context) {
    if (request.restored) return const Scaffold();
    if (parseUpiQr(request.link) != null) return PaySheet.request(request);
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 48, 20, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Karmify can\'t read this payment', style: display(34, weight: FontWeight.w800)),
            const SizedBox(height: 10),
            Text('Nothing was paid. Go back and pick another UPI app.', style: body(17, color: K.muted, height: 1.4)),
            const Spacer(),
            KButton('Go back', look: Look.primary, big: true, wide: true, onTap: () => Upi.finishRequest()),
          ]),
        ),
      ),
    );
  }
}
