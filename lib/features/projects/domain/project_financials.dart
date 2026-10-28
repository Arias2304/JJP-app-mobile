import 'package:cloud_firestore/cloud_firestore.dart';

/// Financial information is deliberately stored outside `projects`.
///
/// A project document can be read by clients and operational roles, whereas a
/// financial document is only ever requested by administrators and the
/// project's manager.
class ProjectFinancials {
  const ProjectFinancials({
    required this.projectId,
    this.internalBudgetAmount,
    this.clientBudgetAmount,
    this.currency = 'COP',
    required this.createdBy,
    this.createdAt,
    required this.updatedBy,
    this.updatedAt,
  });

  final String projectId;
  final num? internalBudgetAmount;
  final num? clientBudgetAmount;
  final String currency;
  final String createdBy;
  final Timestamp? createdAt;
  final String updatedBy;
  final Timestamp? updatedAt;

  String? validate() {
    if (projectId.trim().isEmpty) return 'La obra es obligatoria.';
    if (currency != 'COP') return 'La moneda debe ser COP.';
    if (internalBudgetAmount != null && internalBudgetAmount! < 0) {
      return 'El presupuesto interno debe ser mayor o igual a cero.';
    }
    if (clientBudgetAmount != null && clientBudgetAmount! < 0) {
      return 'El presupuesto del cliente debe ser mayor o igual a cero.';
    }
    return null;
  }

  factory ProjectFinancials.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data()!;
    return ProjectFinancials(
      projectId: data['projectId'] as String? ?? doc.id,
      internalBudgetAmount: data['internalBudgetAmount'] as num?,
      clientBudgetAmount: data['clientBudgetAmount'] as num?,
      currency: data['currency'] as String? ?? 'COP',
      createdBy: data['createdBy'] as String? ?? '',
      createdAt: data['createdAt'] as Timestamp?,
      updatedBy: data['updatedBy'] as String? ?? '',
      updatedAt: data['updatedAt'] as Timestamp?,
    );
  }

  Map<String, dynamic> toFirestore() => {
        'projectId': projectId,
        'internalBudgetAmount': internalBudgetAmount,
        'clientBudgetAmount': clientBudgetAmount,
        'currency': currency,
        'createdBy': createdBy,
        'createdAt': createdAt,
        'updatedBy': updatedBy,
        'updatedAt': updatedAt,
      };
}

/// Converts an unformatted or Colombian-formatted input to a persisted value.
num? copAmountOrNull(String value) {
  final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
  return digits.isEmpty ? null : num.tryParse(digits);
}

String formatCop(num? amount, {String currency = 'COP'}) {
  if (amount == null) return 'Sin configurar';
  final whole = amount.round().toString();
  final reversed = whole.split('').reversed.toList();
  final groups = <String>[];
  for (var index = 0; index < reversed.length; index += 3) {
    groups.add(reversed.skip(index).take(3).toList().reversed.join());
  }
  return '\$ ${groups.reversed.join('.')}${currency == 'COP' ? '' : ' $currency'}';
}
