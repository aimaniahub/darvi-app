import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/supabase_client_provider.dart';
import '../../domain/entities/vikshha_entities.dart';
import '../../domain/repositories/repositories.dart';

class SupabaseBookingRepository implements BookingRepository {
  SupabaseClient get _sb => SupabaseClientProvider.client;

  String _newUuidV4() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    final h = bytes.map(hex).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  @override
  Future<List<PlotBooking>> getBookings({
    int workspaceId = 1,
    String? status,
    String? query,
  }) async {
    var q = _sb.from('plot_bookings').select().eq('workspace_id', workspaceId);
    if (status != null && status.isNotEmpty && status != 'all') {
      q = q.eq('status', status);
    }
    if (query != null && query.trim().isNotEmpty) {
      q = q.ilike('booking_number', '%${query.trim()}%');
    }
    final rows = await q.order('booking_date', ascending: false);
    return rows.map<PlotBooking>((r) => PlotBooking.fromJson(Map<String, dynamic>.from(r))).toList();
  }

  @override
  Future<PlotBooking?> getBookingById(int bookingId) async {
    final r = await _sb.from('plot_bookings').select().eq('id', bookingId).maybeSingle();
    return r == null ? null : PlotBooking.fromJson(r);
  }

  @override
  Future<List<BookingInstallment>> getInstallments(int bookingId) async {
    final rows = await _sb
        .from('booking_installments')
        .select()
        .eq('booking_id', bookingId)
        .order('installment_number');
    return rows
        .map<BookingInstallment>((r) => BookingInstallment.fromJson(Map<String, dynamic>.from(r)))
        .toList();
  }

  @override
  Future<int> reservePlot({
    int workspaceId = 1,
    required int plotId,
    required int customerId,
    int? leadId,
    int? employeeId,
    required double totalPlotValue,
    required double reservationAmount,
    required int paymentAccountId,
    String paymentMode = 'upi',
    int expiryDays = 7,
    String? notes,
  }) async {
    final bookingNo = 'RES-${DateTime.now().millisecondsSinceEpoch}';
    final row = await _sb.from('plot_bookings').insert({
      'workspace_id': workspaceId,
      'booking_number': bookingNo,
      'plot_id': plotId,
      'customer_id': customerId,
      'lead_id': leadId,
      'employee_id': employeeId,
      'total_plot_value': totalPlotValue,
      'booking_amount': reservationAmount,
      'total_paid': reservationAmount,
      'balance_amount': totalPlotValue - reservationAmount,
      'status': 'reserved',
      'reservation_expires_at': DateTime.now().add(Duration(days: expiryDays)).toIso8601String(),
      'notes': notes,
    }).select('id').single();

    await _sb.from('plots').update({'status': 'reserved'}).eq('id', plotId);

    if (reservationAmount > 0) {
      await _sb.rpc('record_party_payment', params: {
        'p_idempotency_key': _newUuidV4(),
        'p_party_type': 'customer',
        'p_party_id': customerId,
        'p_account_id': paymentAccountId,
        'p_amount': reservationAmount,
      'p_direction': 'in',
      'p_payment_method': paymentMode,
        'p_notes': 'Plot reservation $bookingNo',
      });
    }

    return (row['id'] as num).toInt();
  }

  @override
  Future<int> createBooking({
    int workspaceId = 1,
    required String bookingNumber,
    required int plotId,
    required int customerId,
    int? leadId,
    int? employeeId,
    required double totalPlotValue,
    required double bookingAmount,
    double discount = 0.0,
    required int paymentAccountId,
    String paymentMode = 'upi',
    String? referenceNo,
    String? notes,
    required List<Map<String, dynamic>> installments,
  }) async {
    final netTotal = totalPlotValue - discount;
    final row = await _sb.from('plot_bookings').insert({
      'workspace_id': workspaceId,
      'booking_number': bookingNumber,
      'plot_id': plotId,
      'customer_id': customerId,
      'lead_id': leadId,
      'employee_id': employeeId,
      'total_plot_value': netTotal,
      'booking_amount': bookingAmount,
      'discount': discount,
      'total_paid': bookingAmount,
      'balance_amount': netTotal - bookingAmount,
      'status': 'booked',
      'notes': notes,
    }).select('id').single();

    final bookingId = (row['id'] as num).toInt();
    await _sb.from('plots').update({'status': 'booked'}).eq('id', plotId);

    if (installments.isNotEmpty) {
      int idx = 1;
      final instRows = installments.map((inst) {
        return {
          'booking_id': bookingId,
          'installment_number': inst['installmentNumber'] ?? idx++,
          'due_date': (inst['dueDate'] is DateTime)
              ? (inst['dueDate'] as DateTime).toIso8601String()
              : inst['dueDate'].toString(),
          'amount': inst['amount'] ?? 0.0,
          'paid_amount': inst['paidAmount'] ?? 0.0,
          'status': inst['status'] ?? 'pending',
        };
      }).toList();
      await _sb.from('booking_installments').insert(instRows);
    }

    if (bookingAmount > 0) {
      await _sb.rpc('record_party_payment', params: {
        'p_idempotency_key': _newUuidV4(),
        'p_party_type': 'customer',
        'p_party_id': customerId,
        'p_account_id': paymentAccountId,
        'p_amount': bookingAmount,
        'p_direction': 'in',
        'p_payment_method': paymentMode,
        'p_reference_no': referenceNo,
        'p_notes': 'Plot booking $bookingNumber',
      });
    }

    return bookingId;
  }

  @override
  Future<void> payInstallment({
    required int installmentId,
    required double amount,
    required int paymentAccountId,
    String paymentMode = 'upi',
    String? referenceNo,
  }) async {
    await _sb.rpc('pay_booking_installment', params: {
      'p_idempotency_key': _newUuidV4(),
      'p_installment_id': installmentId,
      'p_amount': amount,
      'p_payment_account_id': paymentAccountId,
      'p_payment_mode': paymentMode,
      'p_reference_no': referenceNo,
    });
  }

  @override
  Future<void> cancelBooking({
    required int bookingId,
    required String reason,
    required double refundAmount,
    required int refundAccountId,
  }) async {
    final booking = await _sb.from('plot_bookings').select().eq('id', bookingId).single();
    final plotId = (booking['plot_id'] as num).toInt();

    await _sb.from('plot_bookings').update({
      'status': 'cancelled',
      'notes': reason,
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', bookingId);

    await _sb.from('plots').update({'status': 'available'}).eq('id', plotId);

    if (refundAmount > 0) {
      await _sb.rpc('record_expense', params: {
        'p_idempotency_key': _newUuidV4(),
        'p_category': 'Booking Refund',
        'p_amount': refundAmount,
        'p_account_id': refundAccountId,
        'p_payment_method': 'bank_transfer',
        'p_description': 'Refund for ${booking['booking_number']}: $reason',
      });
    }
  }

  @override
  Future<void> releaseExpiredReservations({int workspaceId = 1}) async {
    final expired = await _sb
        .from('plot_bookings')
        .select('id, plot_id')
        .eq('workspace_id', workspaceId)
        .eq('status', 'reserved')
        .lt('reservation_expires_at', DateTime.now().toIso8601String());

    for (final r in expired) {
      await _sb.from('plot_bookings').update({'status': 'expired'}).eq('id', r['id']);
      await _sb.from('plots').update({'status': 'available'}).eq('id', r['plot_id']);
    }
  }

  @override
  Future<Map<String, dynamic>> getBookingStatement(int bookingId) async {
    final booking = await getBookingById(bookingId);
    final installments = await getInstallments(bookingId);
    return {
      'booking': booking,
      'installments': installments,
    };
  }

  @override
  Future<void> updateAgreementStatus(int bookingId, String agreementStatus) async {
    await _sb.from('plot_bookings').update({
      'agreement_status': agreementStatus,
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', bookingId);
  }

  @override
  Future<int> claimSalesCommission({
    int workspaceId = 1,
    required int bookingId,
    required int employeeId,
    required double commissionRate,
    String? remarks,
  }) async {
    final booking = await _sb
        .from('plot_bookings')
        .select('total_plot_value, booking_number')
        .eq('id', bookingId)
        .single();
    final total = (booking['total_plot_value'] as num?)?.toDouble() ?? 0.0;
    final commAmt = (total * commissionRate) / 100.0;

    final row = await _sb.from('incentive_claims').insert({
      'workspace_id': workspaceId,
      'employee_id': employeeId,
      'amount': commAmt,
      'status': 'pending',
      'notes': remarks ?? 'Commission ($commissionRate%) for ${booking['booking_number']}',
    }).select('id').single();
    return (row['id'] as num).toInt();
  }
}
