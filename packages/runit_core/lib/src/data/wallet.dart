import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

double _d(Object? v) => switch (v) {
      final num n => n.toDouble(),
      final String s => double.tryParse(s) ?? 0,
      _ => 0,
    };

enum LedgerKind {
  commission,
  payment,
  adjustment;

  static LedgerKind parse(Object? raw) =>
      LedgerKind.values.firstWhere((k) => k.name == raw, orElse: () => LedgerKind.adjustment);
}

/// One line in a runner's commission ledger. Positive adds to what they owe.
@immutable
class LedgerEntry {
  const LedgerEntry({
    required this.id,
    required this.kind,
    required this.amount,
    required this.createdAt,
    this.note,
    this.orderId,
  });

  factory LedgerEntry.fromJson(Map<String, dynamic> j) => LedgerEntry(
        id: (j['id'] as num).toInt(),
        kind: LedgerKind.parse(j['kind']),
        amount: _d(j['amount']),
        note: j['note'] as String?,
        orderId: j['order_id'] as String?,
        createdAt: DateTime.tryParse(j['created_at'] as String? ?? '')?.toLocal() ?? DateTime.now(),
      );

  final int id;
  final LedgerKind kind;
  final double amount;
  final String? note;
  final String? orderId;
  final DateTime createdAt;
}

@immutable
class Wallet {
  const Wallet({required this.owed, required this.limit});

  final double owed;
  final double limit;

  /// Over the limit: "Go online" is locked until a payment lands.
  bool get locked => owed > limit + 0.001;

  /// 0…1 of the limit used (can pass 1 when locked).
  double get used => limit <= 0 ? (owed > 0 ? 1 : 0) : owed / limit;

  bool get canPay => owed >= 1;
}

enum PaymentStatus {
  pending,
  success,
  failed,
  abandoned;

  static PaymentStatus parse(Object? raw) =>
      PaymentStatus.values.firstWhere((s) => s.name == raw, orElse: () => PaymentStatus.pending);
}

@immutable
class CommissionPayment {
  const CommissionPayment({required this.reference, required this.amount, required this.status});

  factory CommissionPayment.fromJson(Map<String, dynamic> j) => CommissionPayment(
        reference: j['reference'] as String,
        amount: _d(j['amount']),
        status: PaymentStatus.parse(j['status']),
      );

  final String reference;
  final double amount;
  final PaymentStatus status;
}

/// What the `paystack` Edge Function hands back when a payment starts.
@immutable
class PaymentCheckout {
  const PaymentCheckout({required this.reference, required this.amount, required this.url});

  final String reference;
  final double amount;
  final Uri url;
}

/// Commission ledger and MoMo payments (Paystack, through Edge Functions).
class WalletRepository {
  WalletRepository(this._db);

  final SupabaseClient _db;

  Stream<List<LedgerEntry>> watchLedger(String runnerId) => _db
      .from('runner_ledger')
      .stream(primaryKey: ['id'])
      .eq('runner_id', runnerId)
      .order('created_at')
      .limit(200)
      .map((rows) => rows.map(LedgerEntry.fromJson).toList());

  Stream<CommissionPayment?> watchPayment(String reference) => _db
      .from('commission_payments')
      .stream(primaryKey: ['id'])
      .eq('reference', reference)
      .map((rows) => rows.isEmpty ? null : CommissionPayment.fromJson(rows.first));

  Future<PaymentCheckout> startPayment({double? amount}) async {
    final res = await _db.functions.invoke('paystack', body: {'action': 'start', 'amount': ?amount});
    final data = Map<String, dynamic>.from(res.data as Map);
    return PaymentCheckout(
      reference: data['reference'] as String,
      amount: _d(data['amount']),
      url: Uri.parse(data['authorization_url'] as String),
    );
  }

  /// Asks Paystack directly (backs up the webhook). Returns the new status.
  Future<PaymentStatus> verify(String reference) async {
    final res = await _db.functions.invoke('paystack', body: {'action': 'verify', 'reference': reference});
    return PaymentStatus.parse((res.data as Map)['status']);
  }
}
