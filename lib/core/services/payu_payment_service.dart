import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:payu_checkoutpro_flutter/PayUConstantKeys.dart';
import 'package:payu_checkoutpro_flutter/payu_checkoutpro_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';

class PayuQrOrder {
  const PayuQrOrder({
    required this.txnid,
    required this.qrString,
    this.paymentUrl,
    this.providerMode = 'dbqr',
  });

  final String txnid;
  final String qrString;
  final String? paymentUrl;
  final String providerMode;
}

class PayuVerifyResult {
  const PayuVerifyResult({
    required this.status,
    required this.txnid,
    this.mihpayid,
    this.bankRefNum,
    this.mode,
  });

  /// 'success' | 'pending' | 'failed'
  final String status;
  final String txnid;
  final String? mihpayid;
  final String? bankRefNum;
  final String? mode;

  bool get isSuccess => status == 'success';
  bool get isFailed => status == 'failed';
}

class PayuPaymentService implements PayUCheckoutProProtocol {
  PayuPaymentService({
    String merchantKey = defaultTestMerchantKey,
    bool isProduction = false,
  })  : _merchantKey = merchantKey,
        _isProduction = isProduction;

  static const String defaultTestMerchantKey = 'wJ8D7q';

  String _merchantKey;
  bool _isProduction;

  String get merchantKey => _merchantKey;
  bool get isProduction => _isProduction;

  /// Syncs active PayU environment (test/prod) and merchant key from Supabase Secrets.
  Future<void> syncConfigFromBackend() async {
    final client = _client;
    if (client == null) return;
    try {
      final res = await client.functions.invoke('payu-config');
      final data = res.data;
      if (data is Map) {
        if (data['isProduction'] is bool) {
          _isProduction = data['isProduction'] as bool;
        }
        final key = data['merchantKey']?.toString().trim() ?? '';
        if (key.isNotEmpty) {
          _merchantKey = key;
        }
      }
    } catch (_) {}
  }

  PayUCheckoutProFlutter? _checkoutPro;
  void Function(PayuVerifyResult result)? _onCheckoutSuccess;
  void Function(String error)? _onCheckoutFailure;
  VoidCallback? _onCheckoutCancel;
  String? _activeTxnId;

  SupabaseClient? get _client {
    if (!SupabaseConfig.isConfigured) return null;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  /// Generates a PayU-compliant transaction ID (<= 25 alphanumeric chars).
  static String generateTxnId() {
    final ms = DateTime.now().millisecondsSinceEpoch.toString();
    return 'POS$ms';
  }

  /// Creates a Dynamic UPI QR (or Payment Link QR fallback) via Supabase Edge Function.
  Future<PayuQrOrder> createDynamicQr({
    required String txnid,
    required double amount,
    required String productInfo,
    required String customerName,
    required String customerPhone,
    String customerEmail = 'customer@darvigroup.in',
    String mode = 'dbqr',
  }) async {
    await syncConfigFromBackend();
    final client = _client;
    if (client == null) {
      throw Exception('Supabase is not configured. Cannot reach PayU backend.');
    }

    final res = await client.functions.invoke(
      'payu-create-qr',
      body: {
        'txnid': txnid,
        'amount': amount.toStringAsFixed(2),
        'productinfo': productInfo,
        'firstname': customerName,
        'phone': customerPhone,
        'email': customerEmail,
        'mode': mode,
      },
    );

    final data = res.data;
    if (res.status >= 400 || data is! Map || data['qrString'] == null) {
      final errMsg = (data is Map ? data['error'] : null)?.toString() ??
          'Failed to generate PayU Dynamic QR (HTTP ${res.status})';
      throw Exception(errMsg);
    }

    return PayuQrOrder(
      txnid: data['txnid']?.toString() ?? txnid,
      qrString: data['qrString'].toString(),
      paymentUrl: data['paymentUrl']?.toString(),
      providerMode: data['providerMode']?.toString() ?? mode,
    );
  }

  /// Polls PayU verify_payment (and Supabase payment_transactions) for status.
  Future<PayuVerifyResult> verifyPayment(String txnid) async {
    final client = _client;
    if (client == null) {
      return PayuVerifyResult(status: 'pending', txnid: txnid);
    }

    final res = await client.functions.invoke(
      'payu-verify-payment',
      body: {'txnid': txnid},
    );

    final data = res.data;
    if (data is Map) {
      return PayuVerifyResult(
        status: (data['status'] ?? 'pending').toString(),
        txnid: (data['txnid'] ?? txnid).toString(),
        mihpayid: data['mihpayid']?.toString(),
        bankRefNum: data['bankRefNum']?.toString(),
        mode: data['mode']?.toString(),
      );
    }
    return PayuVerifyResult(status: 'pending', txnid: txnid);
  }

  /// Subscribes to Supabase Realtime updates on `payment_transactions` for instant webhook push.
  RealtimeChannel? subscribeToPayment(
    String txnid,
    void Function(PayuVerifyResult result) onUpdate,
  ) {
    final client = _client;
    if (client == null) return null;

    return client
        .channel('payu_txn_$txnid')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'payment_transactions',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'txnid',
            value: txnid,
          ),
          callback: (payload) {
            final row = payload.newRecord;
            if (row.isEmpty) return;
            final status = (row['status'] ?? 'pending').toString();
            onUpdate(
              PayuVerifyResult(
                status: status,
                txnid: txnid,
                mihpayid: row['mihpayid']?.toString(),
                bankRefNum: row['bank_ref_num']?.toString(),
                mode: row['payment_method']?.toString(),
              ),
            );
          },
        )
        .subscribe();
  }

  Future<void> unsubscribe(RealtimeChannel? channel) async {
    if (channel != null) {
      await _client?.removeChannel(channel);
    }
  }

  /// Launches PayU CheckoutPro Flutter SDK (Cards, UPI Intent/Collect, NetBanking, Wallets).
  Future<void> openCheckoutPro({
    required String txnid,
    required double amount,
    required String productInfo,
    required String customerName,
    required String customerPhone,
    String customerEmail = 'customer@darvigroup.in',
    required void Function(PayuVerifyResult result) onSuccess,
    required void Function(String error) onFailure,
    required VoidCallback onCancel,
  }) async {
    await syncConfigFromBackend();
    _activeTxnId = txnid;
    _onCheckoutSuccess = onSuccess;
    _onCheckoutFailure = onFailure;
    _onCheckoutCancel = onCancel;

    _checkoutPro ??= PayUCheckoutProFlutter(this);

    final webhookUrl = '${SupabaseConfig.url}/functions/v1/payu-webhook';
    final payUPaymentParams = {
      PayUPaymentParamKey.key: merchantKey,
      PayUPaymentParamKey.amount: amount.toStringAsFixed(2),
      PayUPaymentParamKey.productInfo: productInfo,
      PayUPaymentParamKey.firstName: customerName,
      PayUPaymentParamKey.email: customerEmail,
      PayUPaymentParamKey.phone: customerPhone,
      PayUPaymentParamKey.ios_surl: webhookUrl,
      PayUPaymentParamKey.ios_furl: webhookUrl,
      PayUPaymentParamKey.android_surl: webhookUrl,
      PayUPaymentParamKey.android_furl: webhookUrl,
      PayUPaymentParamKey.environment: isProduction ? '0' : '1',
      PayUPaymentParamKey.userCredential: '$merchantKey:$customerEmail',
      PayUPaymentParamKey.transactionId: txnid,
    };

    final payUCheckoutProConfig = {
      PayUCheckoutProConfigKeys.primaryColor: '#135D44',
      PayUCheckoutProConfigKeys.secondaryColor: '#FFFFFF',
      PayUCheckoutProConfigKeys.merchantName: 'DARVI GROUP AGRI TECH',
      PayUCheckoutProConfigKeys.showExitConfirmationOnCheckoutScreen: true,
      PayUCheckoutProConfigKeys.showExitConfirmationOnPaymentScreen: true,
    };

    await _checkoutPro!.openCheckoutScreen(
      payUPaymentParams: payUPaymentParams,
      payUCheckoutProConfig: payUCheckoutProConfig,
    );
  }

  @override
  Future<void> generateHash(Map response) async {
    try {
      final client = _client;
      if (client == null) {
        _onCheckoutFailure?.call('Supabase not configured for hash generation');
        return;
      }
      final hashName = response[PayUHashConstantsKeys.hashName]?.toString() ?? '';
      final hashString = response[PayUHashConstantsKeys.hashString]?.toString() ?? '';
      final hashType = response[PayUHashConstantsKeys.hashType]?.toString();
      final postSalt = response[PayUHashConstantsKeys.postSalt]?.toString();

      final res = await client.functions.invoke(
        'payu-generate-hash',
        body: {
          'hashName': hashName,
          'hashString': hashString,
          if (hashType != null) 'hashType': hashType,
          if (postSalt != null) 'postSalt': postSalt,
        },
      );

      final data = res.data;
      if (data is Map && data[hashName] != null) {
        _checkoutPro?.hashGenerated(hash: {hashName: data[hashName].toString()});
      } else {
        _onCheckoutFailure?.call(
          (data is Map ? data['error'] : null)?.toString() ??
              'Failed to generate PayU hash',
        );
      }
    } catch (e) {
      _onCheckoutFailure?.call('Hash generation error: $e');
    }
  }

  @override
  void onPaymentSuccess(dynamic response) {
    final txnid = _activeTxnId ?? generateTxnId();
    String? mihpayid;
    String? bankRef;
    String? mode;
    if (response is Map) {
      mihpayid = response['mihpayid']?.toString() ?? response['payuResponse']?['mihpayid']?.toString();
      bankRef = response['bank_ref_num']?.toString();
      mode = response['mode']?.toString();
    }
    _onCheckoutSuccess?.call(
      PayuVerifyResult(
        status: 'success',
        txnid: txnid,
        mihpayid: mihpayid,
        bankRefNum: bankRef,
        mode: mode ?? 'PayU',
      ),
    );
  }

  @override
  void onPaymentFailure(dynamic response) {
    final txnid = _activeTxnId;
    if (response == null && txnid != null) {
      // PayU Android docs: on null failure response, verify via verify_payment API
      verifyPayment(txnid).then((res) {
        if (res.isSuccess) {
          _onCheckoutSuccess?.call(res);
        } else {
          _onCheckoutFailure?.call('Payment failed. Please retry or use Cash.');
        }
      });
      return;
    }
    _onCheckoutFailure?.call('Payment failed: ${response?.toString() ?? "Unknown error"}');
  }

  @override
  void onPaymentCancel(Map? response) {
    _onCheckoutCancel?.call();
  }

  @override
  void onError(Map? response) {
    _onCheckoutFailure?.call(
      response?['errorMsg']?.toString() ??
          response?.toString() ??
          'PayU Checkout error',
    );
  }
}
