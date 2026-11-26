import 'package:flutter/material.dart';

/// Modèles utilisés par l'interface (équivalent de data/Models.kt de l'app Android).
class Product {
  final int id;
  final String name, detail, initials;
  final int price, stock;
  final Color color;
  const Product({
    required this.id, required this.name, required this.detail, required this.price,
    required this.stock, required this.color, required this.initials,
  });
}

enum UiRole {
  commercial('Commerciale', 'Ventes, scan et demandes de paiement'),
  cashier('Caissier', 'Validation des paiements'),
  manager('Gérant', 'Produits, équipes et rapports'),
  boss('Boss', 'Supervision générale de l’activité');

  final String label, description;
  const UiRole(this.label, this.description);
}

enum PaymentMethod { mobile, cash }

enum RequestStatus { pending, validated }

class PaymentLine {
  final int productId, quantity;
  const PaymentLine(this.productId, this.quantity);
}

class PaymentRequest {
  final String id, createdAt;
  final int amount;
  final PaymentMethod method;
  final RequestStatus status;
  final List<PaymentLine> items;
  const PaymentRequest({
    required this.id, required this.amount, required this.method, required this.status,
    required this.createdAt, required this.items,
  });

  PaymentRequest copyWith({int? amount, RequestStatus? status, List<PaymentLine>? items}) => PaymentRequest(
        id: id, amount: amount ?? this.amount, method: method, status: status ?? this.status,
        createdAt: createdAt, items: items ?? this.items,
      );
}

class DisbursementRequest {
  final String id, reason, createdAt;
  final int amount;
  final RequestStatus status;
  const DisbursementRequest({
    required this.id, required this.amount, required this.reason, required this.status, required this.createdAt,
  });
}

/// Produit vu depuis l'onglet Stock : quantité, seuil d'alerte et état.
class StockItem {
  final String uuid, name, code;
  final int price, stock, threshold;
  const StockItem({
    required this.uuid, required this.name, required this.code, required this.price,
    required this.stock, required this.threshold,
  });
  bool get outOfStock => stock <= 0;
  bool get low => stock <= threshold;
}

/// Produit ajouté par l'équipe, en attente de confirmation du gérant ou du boss.
class PendingProduct {
  final String uuid, name, code;
  final int price, stock, threshold;
  const PendingProduct({
    required this.uuid, required this.name, required this.code, required this.price,
    required this.stock, required this.threshold,
  });
}

/// 12500 -> "12 500 FCFA"
extension FcfaFormat on int {
  String toFcfa() {
    final neg = this < 0;
    final s = abs().toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write('\u00A0');
      b.write(s[i]);
    }
    return '${neg ? '-' : ''}$b FCFA';
  }
}
