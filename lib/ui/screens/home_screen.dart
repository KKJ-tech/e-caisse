import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/caisse_controller.dart';
import '../../app/ui_models.dart';
import '../app_icons.dart';
import '../components.dart';
import '../theme.dart';

class HomeScreen extends StatelessWidget {
  final VoidCallback onScan, onSearch, onCart, onWaiting;
  const HomeScreen({super.key, required this.onScan, required this.onSearch, required this.onCart, required this.onWaiting});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<CaisseController>();
    final request = vm.currentRequest;
    return Scaffold(
      backgroundColor: paper,
      bottomNavigationBar: _HomeBottomBar(vm.count, onSearch, onCart),
      body: Stack(children: [
        SingleChildScrollView(
          child: Column(children: [
            const AppTopBar(),
            _SessionStrip(vm),
            _Hero(onScan, onSearch),
            if (request != null)
              _RequestAlert(
                validated: request.status == RequestStatus.validated,
                subtitle: '${request.id} • ${request.amount.toFcfa()}',
                onTap: onWaiting,
              ),
            const _HowItWorks(),
            const SizedBox(height: 96),
          ]),
        ),
        Positioned(left: 0, right: 0, bottom: 90, child: Center(child: ToastPill(vm.toast))),
        if (vm.count > 0)
          Positioned(
            left: 16, right: 16, bottom: 8,
            child: CartDock(count: vm.count, total: vm.total, onTap: onCart),
          ),
        // « Ajouter un produit » : ouvert par n'importe quel rôle
        Positioned(
          right: 16, bottom: 104,
          child: Material(
            color: green, borderRadius: BorderRadius.circular(99),
            child: InkWell(
              borderRadius: BorderRadius.circular(99), onTap: vm.openAddProduct,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const AppIcon(AppIcons.plus, size: 18, color: Colors.white),
                  Text('  Produit', style: Txt.labelMedium.copyWith(color: Colors.white)),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

class _SessionStrip extends StatelessWidget {
  final CaisseController vm;
  const _SessionStrip(this.vm);

  @override
  Widget build(BuildContext context) {
    final auth = vm.authenticatedRole;
    final self = auth == UiRole.commercial || auth == null;
    return Container(
      width: double.infinity, constraints: const BoxConstraints(minHeight: 40),
      color: const Color(0xFFE9EEE6), padding: const EdgeInsets.only(left: 20, right: 8),
      child: Row(children: [
        Text('Connecté : ', style: Txt.bodySmall.copyWith(color: muted)),
        Text('Commerciale', style: Txt.labelMedium.copyWith(color: green)),
        const Spacer(),
        GreenTextButton(self ? 'Déconnexion' : 'Retour ${auth!.label}', () => self ? vm.logout() : vm.openWorkspace(auth!)),
      ]),
    );
  }
}

class _Hero extends StatelessWidget {
  final VoidCallback onScan, onSearch;
  const _Hero(this.onScan, this.onSearch);

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
        decoration: const BoxDecoration(
          color: cream,
          borderRadius: BorderRadius.only(bottomLeft: Radius.circular(34), bottomRight: Radius.circular(34)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SectionLabel('Caisse en libre-service', color: green),
          const SizedBox(height: 8),
          Text('Scannez.', style: Txt.displayLarge),
          Text('Vérifiez. Payez.', style: Txt.displayLarge.copyWith(fontStyle: FontStyle.italic, color: green)),
          const SizedBox(height: 9),
          Text('Scannez chaque produit et consultez votre total en temps réel.', style: Txt.bodyMedium.copyWith(color: muted)),
          const SizedBox(height: 24),
          Material(
            color: green, elevation: 8, shadowColor: green, borderRadius: BorderRadius.circular(20),
            child: InkWell(
              borderRadius: BorderRadius.circular(20), onTap: onScan,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 77),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
                  child: Row(children: [
                    const SoftIconBox(AppIcons.camera, size: 48, iconSize: 30, radius: 14, bg: lime),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Scanner un produit', style: Txt.titleMedium.copyWith(color: Colors.white)),
                        Text('Code-barres ou QR code', style: Txt.bodySmall.copyWith(color: const Color(0xFFA9C9BF))),
                      ]),
                    ),
                    const AppIcon(AppIcons.chevron, size: 22, color: Colors.white),
                  ]),
                ),
              ),
            ),
          ),
          InkWell(
            onTap: onSearch,
            child: Container(
              width: double.infinity, constraints: const BoxConstraints(minHeight: 48),
              margin: const EdgeInsets.only(top: 8), alignment: Alignment.center,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const AppIcon(AppIcons.search, size: 19, color: green),
                Text('  Rechercher manuellement', style: Txt.labelLarge.copyWith(fontSize: 13, color: green)),
              ]),
            ),
          ),
        ]),
      );
}

class _RequestAlert extends StatelessWidget {
  final bool validated;
  final String subtitle;
  final VoidCallback onTap;
  const _RequestAlert({required this.validated, required this.subtitle, required this.onTap});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
        child: Material(
          color: validated ? const Color(0xFFF0F8EF) : const Color(0xFFFFF8E9),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
            side: BorderSide(color: validated ? const Color(0xFFBCD7C2) : const Color(0xFFEAD4A9)),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(15), onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(children: [
                SoftIconBox(validated ? AppIcons.check : AppIcons.wallet, bg: Colors.white, radius: 11,
                    fg: validated ? green : const Color(0xFF9B6C20)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(validated ? 'Paiement validé' : 'Validation du paiement en attente',
                        style: Txt.labelMedium.copyWith(fontWeight: FontWeight.w800)),
                    Text(subtitle, style: Txt.bodySmall.copyWith(color: muted)),
                  ]),
                ),
                const AppIcon(AppIcons.chevron, size: 20, color: muted),
              ]),
            ),
          ),
        ),
      );
}

class _HowItWorks extends StatelessWidget {
  const _HowItWorks();

  @override
  Widget build(BuildContext context) {
    const steps = [
      ('1', 'Scannez vos produits', 'Présentez chaque code-barres ou QR à la caméra.'),
      ('2', 'Vérifiez votre panier', 'Modifiez les quantités ou retirez un article.'),
      ('3', 'Effectuez le paiement', 'Choisissez votre mode de paiement puis le caissier valide la vente.'),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 27, 20, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SectionLabel('Comment ça marche ?'),
        const SizedBox(height: 8),
        for (var i = 0; i < steps.length; i++) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 13),
            child: Row(children: [
              Container(
                width: 36, height: 36, alignment: Alignment.center,
                decoration: BoxDecoration(color: const Color(0xFFE7F0DD), borderRadius: BorderRadius.circular(11)),
                child: Text(steps[i].$1, style: Txt.labelMedium.copyWith(color: green)),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(steps[i].$2, style: Txt.titleSmall),
                  const SizedBox(height: 2),
                  Text(steps[i].$3, style: Txt.bodySmall.copyWith(color: muted)),
                ]),
              ),
            ]),
          ),
          if (i < steps.length - 1) const AppDivider(),
        ],
      ]),
    );
  }
}

class _HomeBottomBar extends StatelessWidget {
  final int cartCount;
  final VoidCallback onSearch, onCart;
  const _HomeBottomBar(this.cartCount, this.onSearch, this.onCart);

  @override
  Widget build(BuildContext context) {
    Widget item(List<String> icon, String label, bool selected, VoidCallback onTap, {int badge = 0}) {
      final c = selected ? green : const Color(0xFF9AA29F);
      return Expanded(
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 64, height: 32, alignment: Alignment.center,
                decoration: BoxDecoration(
                    color: selected ? const Color(0xFFE7F0DD) : Colors.transparent, borderRadius: BorderRadius.circular(16)),
                child: Badge(
                  isLabelVisible: badge > 0, label: Text('$badge'), backgroundColor: orange, textColor: Colors.white,
                  child: AppIcon(icon, size: 24, color: c),
                ),
              ),
              const SizedBox(height: 4),
              Text(label, style: Txt.labelMedium.copyWith(color: c)),
            ]),
          ),
        ),
      );
    }

    return Container(
      color: paper, padding: EdgeInsets.only(bottom: bottomInset(context)),
      child: Row(children: [
        item(AppIcons.scan, 'Scanner', true, () {}),
        item(AppIcons.search, 'Rechercher', false, onSearch),
        item(AppIcons.bag, 'Panier', false, onCart, badge: cartCount),
      ]),
    );
  }
}
