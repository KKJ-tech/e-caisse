import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/caisse_controller.dart';
import '../../app/ui_models.dart';
import '../app_icons.dart';
import '../components.dart';
import '../theme.dart';

class CartScreen extends StatelessWidget {
  final VoidCallback onBack, onPay;
  const CartScreen({super.key, required this.onBack, required this.onPay});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<CaisseController>();
    final items = vm.cartItems;
    return Scaffold(
      backgroundColor: paper,
      body: Column(children: [
        AppTopBar(title: 'Votre panier', onBack: onBack),
        if (items.isEmpty)
          Expanded(child: _EmptyCart(onBack))
        else ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 12, 0),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text('${vm.count} article${vm.count > 1 ? 's' : ''}', style: Txt.bodySmall.copyWith(color: muted)),
              TextButton.icon(
                onPressed: vm.clearCart,
                icon: const AppIcon(AppIcons.trash, size: 17, color: danger),
                label: Text('Vider', style: Txt.labelMedium.copyWith(color: danger)),
              ),
            ]),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              itemCount: items.length,
              separatorBuilder: (_, __) => const AppDivider(),
              itemBuilder: (context, i) {
                final p = items[i];
                final q = vm.cart[p.id] ?? 0;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  child: Row(children: [
                    ProductMark(p),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.name, style: Txt.titleSmall),
                        Padding(
                          padding: const EdgeInsets.only(top: 3, bottom: 6),
                          child: Text('${p.detail} • Stock : ${p.stock}', style: Txt.bodySmall.copyWith(color: muted)),
                        ),
                        Text((p.price * q).toFcfa(), style: Txt.labelMedium.copyWith(color: green)),
                      ]),
                    ),
                    const SizedBox(width: 12),
                    _Stepper(q, () => vm.updateQuantity(p.id, -1), () => vm.updateQuantity(p.id, 1)),
                  ]),
                );
              },
            ),
          ),
          _CheckoutPanel(total: vm.total, onPay: onPay),
        ],
      ]),
    );
  }
}

class _Stepper extends StatelessWidget {
  final int quantity;
  final VoidCallback onMinus, onPlus;
  const _Stepper(this.quantity, this.onMinus, this.onPlus);

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(color: const Color(0xFFF3F1EA), borderRadius: BorderRadius.circular(10)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(onPressed: onMinus, tooltip: 'Retirer un', icon: const AppIcon(AppIcons.minus, size: 18, color: green)),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 22),
            child: Text('$quantity', style: Txt.labelLarge, textAlign: TextAlign.center),
          ),
          IconButton(onPressed: onPlus, tooltip: 'Ajouter un', icon: const AppIcon(AppIcons.plus, size: 18, color: green)),
        ]),
      );
}

class _CheckoutPanel extends StatelessWidget {
  final int total;
  final VoidCallback onPay;
  const _CheckoutPanel({required this.total, required this.onPay});

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white, elevation: 12,
        borderRadius: const BorderRadius.only(topLeft: Radius.circular(27), topRight: Radius.circular(27)),
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottomInset(context)),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text('Total à payer', style: Txt.titleMedium),
                Text(total.toFcfa(), style: Txt.titleMedium.copyWith(color: green)),
              ]),
            ),
            PrimaryButton('Choisir le mode de paiement', onPay,
                trailingIcon: AppIcons.chevron, margin: const EdgeInsets.only(top: 14)),
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const AppIcon(AppIcons.shield, size: 15, color: Color(0xFF84908C)),
                Text('  Paiement sécurisé et vérifié par le caissier',
                    style: Txt.bodySmall.copyWith(color: const Color(0xFF84908C))),
              ]),
            ),
          ]),
        ),
      );
}

class _EmptyCart extends StatelessWidget {
  final VoidCallback onAdd;
  const _EmptyCart(this.onAdd);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          const SoftIconBox(AppIcons.bag, size: 74, iconSize: 36, radius: 24, bg: Color(0xFFEEF1E8)),
          const SizedBox(height: 17),
          Text('Votre panier est vide', style: Txt.headlineSmall.copyWith(fontSize: 24)),
          const SizedBox(height: 7),
          Text('Scannez ou recherchez un produit pour commencer.',
              style: Txt.bodyMedium.copyWith(color: muted), textAlign: TextAlign.center),
          const SizedBox(height: 20),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 24), child: PrimaryButton('Ajouter des produits', onAdd)),
        ]),
      );
}
