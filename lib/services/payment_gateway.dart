import 'dart:async';
import 'package:razorpay_flutter/razorpay_flutter.dart';
import '../env.dart';
import '../models.dart';

/// Payment gateway.
///
/// PAYMENT_MODE=demo -> nothing is charged; contributions are only recorded.
/// PAYMENT_MODE=test -> "Add money" opens Razorpay Checkout with a TEST key
///                      (rzp_test_...). No real money moves.
/// PAYMENT_MODE=live -> refused until a server exists. Live payments need the
///                      Razorpay Key Secret on YOUR server (e.g. a Firebase Cloud
///                      Function) to create orders and verify payment signatures.
///                      Never put the Key Secret in the app or in .env.
class PaymentGateway {
  static String get mode => Env.paymentMode;

  /// True when contributions go through Razorpay Checkout.
  static bool get usesRazorpay => mode == 'test';

  static void _checkConfig() {
    if (mode == 'live') {
      throw PvError('Live payments need a server to verify them. See README, "Going live".');
    }
    if (mode == 'test') {
      final k = Env.razorpayKeyId;
      if (k.isEmpty) throw PvError('Set RAZORPAY_KEY_ID in .env to use test payments.');
      if (!k.startsWith('rzp_test_')) {
        throw PvError('PAYMENT_MODE=test needs a Razorpay TEST key (rzp_test_...). Live keys need server verification first.');
      }
    }
  }

  /// Collects [amount] from the current user into the pool.
  /// Returns the Razorpay payment id, or '' in demo mode.
  static Future<String> collect({
    required double amount,
    required String description,
    String email = '',
    String name = '',
  }) async {
    _checkConfig();
    if (!usesRazorpay) return '';

    final rp = Razorpay();
    final done = Completer<String>();
    rp.on(Razorpay.EVENT_PAYMENT_SUCCESS, (PaymentSuccessResponse r) {
      if (!done.isCompleted) done.complete(r.paymentId ?? '');
    });
    rp.on(Razorpay.EVENT_PAYMENT_ERROR, (PaymentFailureResponse r) {
      if (done.isCompleted) return;
      done.completeError(PvError(r.code == Razorpay.PAYMENT_CANCELLED
          ? 'Payment cancelled.'
          : 'Payment failed${r.message == null || r.message!.isEmpty ? '' : ': ${r.message}'}'));
    });
    rp.on(Razorpay.EVENT_EXTERNAL_WALLET, (ExternalWalletResponse r) {
      if (!done.isCompleted) done.completeError(PvError('${r.walletName ?? 'That wallet'} is not supported yet. Choose UPI or a card.'));
    });
    try {
      rp.open({
        'key': Env.razorpayKeyId,
        'amount': (amount * 100).round(), // paise
        'currency': 'INR',
        'name': 'Paisa Vasool',
        'description': description,
        'prefill': {'email': email, 'name': name},
        'theme': {'color': '#0B2542'},
      });
      return await done.future;
    } finally {
      rp.clear();
    }
  }

  /// Pays a merchant out of the pool. Paying out needs RazorpayX Payouts from a
  /// server, so this stays simulated in demo and test modes.
  static Future<String> charge({required double amount, required String description}) async {
    _checkConfig();
    await Future.delayed(const Duration(milliseconds: 900));
    return 'simulated';
  }
}
