import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../app/caisse_controller.dart';
import '../../app/ui_models.dart';
import '../../data/local/entities.dart' show seuilAlerteDefaut;
import '../app_icons.dart';
import '../components.dart';
import '../theme.dart';
import 'database_tab.dart';
import 'workspace_common.dart';

enum _AdminTab {
  overview('Aperçu'), products('Produits'), stock('Stock'), reports('Rapports'),
  database('Base'); // visible uniquement pour le Boss (superadmin)

  final String label;
  const _AdminTab(this.label);
}

class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key});
  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  _AdminTab _tab = _AdminTab.overview;

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<CaisseController>();
    final role = vm.workspaceRole;
    final isBoss = role == UiRole.boss;
    final auth = vm.authenticatedRole ?? role;
    final tabs = isBoss
        ? [_AdminTab.overview, _AdminTab.stock, _AdminTab.reports, _AdminTab.database]
        : [_AdminTab.overview, _AdminTab.products, _AdminTab.stock, _AdminTab.reports];
    final alertCount = vm.lowStock.length + vm.pendingProducts.length;
    final current = tabs.contains(_tab) ? _tab : _AdminTab.overview;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: workspace,
        body: Column(children: [
          WorkspaceHeader(
            title: role.label,
            exitLabel: auth == role ? 'Déconnexion' : 'Retour ${auth.label}',
            onExit: () => auth == role ? vm.logout() : vm.openWorkspace(auth),
          ),
          Container(
            color: Colors.white,
            child: Row(children: [
              for (final t in tabs)
                Expanded(
                  child: InkWell(
                    onTap: () => setState(() => _tab = t),
                    child: Container(
                      height: 48, alignment: Alignment.center,
                      decoration: BoxDecoration(
                        border: Border(bottom: BorderSide(color: t == current ? green : Colors.transparent, width: 3)),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          t == _AdminTab.stock && alertCount > 0 ? '${t.label} ($alertCount)' : t.label,
                          style: Txt.labelLarge.copyWith(color: t == current ? green : muted),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottomInset(context)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                switch (current) {
                  _AdminTab.overview => _OverviewTab(vm, isBoss, () => setState(() => _tab = _AdminTab.stock)),
                  _AdminTab.products => _ProductsTab(vm),
                  _AdminTab.stock => _StockTab(vm),
                  _AdminTab.reports => _ReportsTab(vm),
                  _AdminTab.database => const DatabaseTab(),
                },
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Greeting extends StatelessWidget {
  final String eyebrow, title;
  final String? subtitle;
  const _Greeting(this.eyebrow, this.title, [this.subtitle]);

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(eyebrow.toUpperCase(), style: Txt.labelSmall.copyWith(fontSize: 10, color: green)),
        Padding(padding: const EdgeInsets.only(top: 2), child: Text(title, style: Txt.headlineSmall)),
        if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 5), child: Text(subtitle!, style: Txt.bodySmall.copyWith(color: muted))),
      ]);
}

// ---------- Onglet Aperçu ----------

class _OverviewTab extends StatelessWidget {
  final CaisseController vm;
  final bool isBoss;
  final VoidCallback onOpenStock;
  const _OverviewTab(this.vm, this.isBoss, this.onOpenStock);

  @override
  Widget build(BuildContext context) {
    final validated = vm.paymentRequests.where((r) => r.status == RequestStatus.validated).toList();
    final pending = vm.paymentRequests.where((r) => r.status == RequestStatus.pending).length;
    final somme = validated.fold(0, (a, r) => a + r.amount);

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const _Greeting('Tableau de bord', 'Suivi de l’activité'),
      Padding(
        padding: const EdgeInsets.only(top: 15),
        child: Column(children: [
          SummaryCard('Ventes validées', '${validated.length}', somme.toFcfa()),
          const SizedBox(height: 9),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: _MetricCard('Produits', '${vm.products.length}', 'Dans le catalogue')),
            const SizedBox(width: 9),
            Expanded(child: _MetricCard('En attente', '$pending', 'Paiements à valider')),
          ]),
        ]),
      ),
      _StockAlerts(vm, onOpenStock),
      if (!isBoss && vm.disbursements.isNotEmpty) ...[
        const SectionTitle('Décaissements', 'Demandes du Caissier'),
        for (final r in vm.disbursements) ...[
          DisbursementCard(
            r,
            r.status == RequestStatus.pending ? ValidateButton(() => vm.validateDisbursement(r.id)) : const ValidatedLabel(),
          ),
          const SizedBox(height: 8),
        ],
      ],
      const SectionTitle('Accès autorisés', 'Changer d’espace'),
      _AccessRow(AppIcons.scan, 'Compte Commerciale', 'Accéder aux ventes et au scan', () => vm.openWorkspace(UiRole.commercial)),
      const SizedBox(height: 8),
      _AccessRow(AppIcons.wallet, 'Compte Caissier', 'Consulter les validations', () => vm.openWorkspace(UiRole.cashier)),
      if (isBoss) ...[
        const SizedBox(height: 8),
        _AccessRow(AppIcons.chart, 'Compte Gérant', 'Gérer les produits et l’activité', () => vm.openWorkspace(UiRole.manager)),
      ],
    ]);
  }
}

class _MetricCard extends StatelessWidget {
  final String label, value, caption;
  const _MetricCard(this.label, this.value, this.caption);

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minHeight: 104), padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(15)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: Txt.bodySmall.copyWith(color: muted)),
          Padding(padding: const EdgeInsets.only(top: 5, bottom: 4), child: Text(value, style: Txt.headlineLarge)),
          Text(caption, style: Txt.bodySmall.copyWith(color: green)),
        ]),
      );
}

class _AccessRow extends StatelessWidget {
  final List<String> icon;
  final String title, subtitle;
  final VoidCallback onTap;
  const _AccessRow(this.icon, this.title, this.subtitle, this.onTap);

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15), side: const BorderSide(color: line)),
        child: InkWell(
          borderRadius: BorderRadius.circular(15), onTap: onTap,
          child: Container(
            width: double.infinity, constraints: const BoxConstraints(minHeight: 66), padding: const EdgeInsets.all(10),
            child: Row(children: [
              SoftIconBox(icon),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: Txt.titleSmall),
                  Padding(padding: const EdgeInsets.only(top: 2), child: Text(subtitle, style: Txt.bodySmall.copyWith(color: muted))),
                ]),
              ),
              const AppIcon(AppIcons.chevron, size: 22, color: Color(0xFF99A29E)),
            ]),
          ),
        ),
      );
}

// ---------- Onglet Produits ----------

class _ProductsTab extends StatefulWidget {
  final CaisseController vm;
  const _ProductsTab(this.vm);
  @override
  State<_ProductsTab> createState() => _ProductsTabState();
}

class _ProductsTabState extends State<_ProductsTab> {
  final Map<int, int> _bulk = {};
  final Map<int, TextEditingController> _ctl = {};

  @override
  void dispose() {
    for (final c in _ctl.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const _Greeting('Catalogue', 'Produits', 'Les nouveaux produits s’ajoutent en scannant leur code-barres.'),
      PrimaryButton('Scanner un nouveau produit', vm.openAddProduct, leadingIcon: AppIcons.scan, margin: const EdgeInsets.only(top: 15)),
      const SectionTitle('Réapprovisionnement', 'Entrée de stock en masse'),
      Container(
        width: double.infinity, padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(17)),
        child: Column(children: [
          for (final p in vm.products) ...[
            Container(
              constraints: const BoxConstraints(minHeight: 62),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p.name, style: Txt.titleSmall),
                    Text('Stock actuel : ${p.stock}', style: Txt.bodySmall.copyWith(color: muted)),
                  ]),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 92,
                  child: TextField(
                    controller: _ctl.putIfAbsent(p.id, () => TextEditingController()),
                    textAlign: TextAlign.center, style: Txt.bodyMedium, keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onChanged: (t) => setState(() => _bulk[p.id] = int.tryParse(t) ?? 0),
                    decoration: InputDecoration(
                      hintText: '+ 0', filled: true, fillColor: const Color(0xFFF7F5EF), isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 14),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: line)),
                      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: green, width: 1.5)),
                    ),
                  ),
                ),
              ]),
            ),
            const AppDivider(),
          ],
          PrimaryButton(
            'Enregistrer toutes les entrées',
            () {
              vm.addBulkStock(Map.of(_bulk));
              setState(() {
                _bulk.clear();
                for (final c in _ctl.values) {
                  c.clear();
                }
              });
            },
            enabled: _bulk.values.any((v) => v > 0), leadingIcon: AppIcons.box, margin: const EdgeInsets.only(top: 13),
          ),
        ]),
      ),
      SectionTitle('${vm.products.length} produits', 'Catalogue actuel'),
      for (final p in vm.products) ...[
        Container(
          constraints: const BoxConstraints(minHeight: 72), padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(children: [
            ProductMark(p),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.name, style: Txt.titleSmall),
                Padding(padding: const EdgeInsets.only(top: 2), child: Text('${p.detail} • Stock : ${p.stock}', style: Txt.bodySmall.copyWith(color: muted))),
              ]),
            ),
            Text(p.price.toFcfa(), style: Txt.labelMedium.copyWith(color: green)),
          ]),
        ),
        const AppDivider(),
      ],
    ]);
  }
}

// ---------- Stock : alertes, confirmation en masse, seuils ----------

class _StockBadge extends StatelessWidget {
  final StockItem item;
  const _StockBadge(this.item);

  @override
  Widget build(BuildContext context) {
    final rupture = item.outOfStock;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(color: rupture ? danger.withOpacity(0.12) : Colors.white.withOpacity(0.75), borderRadius: BorderRadius.circular(99)),
      child: Text(rupture ? 'Rupture' : '${item.stock} restant${item.stock > 1 ? 's' : ''}',
          style: Txt.labelMedium.copyWith(fontSize: 11, color: rupture ? danger : const Color(0xFF8E651E))),
    );
  }
}

/// Dashboard Gérant / Boss : produits à confirmer et produits qui vont bientôt manquer.
class _StockAlerts extends StatelessWidget {
  final CaisseController vm;
  final VoidCallback onOpenStock;
  const _StockAlerts(this.vm, this.onOpenStock);

  @override
  Widget build(BuildContext context) {
    final low = vm.lowStock;
    final pending = vm.pendingProducts.length;
    if (low.isEmpty && pending == 0) return const SizedBox.shrink();
    final s = low.length > 1 ? 's' : '';
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(children: [
        if (pending > 0)
          _AccessRow(AppIcons.box, '$pending produit${pending > 1 ? 's' : ''} à confirmer',
              'Ajouté${pending > 1 ? 's' : ''} par l’équipe : à valider dans Stock', onOpenStock),
        if (pending > 0 && low.isNotEmpty) const SizedBox(height: 9),
        if (low.isNotEmpty)
          Material(
            color: const Color(0xFFFFF2D8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Color(0xFFF0D9A8))),
            child: InkWell(
              borderRadius: BorderRadius.circular(16), onTap: onOpenStock,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: SizedBox(
                  width: double.infinity,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('ALERTE STOCK', style: Txt.labelSmall.copyWith(color: const Color(0xFF8E651E))),
                    Padding(padding: const EdgeInsets.only(top: 2), child: Text('${low.length} produit$s bientôt épuisé$s', style: Txt.titleSmall)),
                    for (final p in low.take(5))
                      Padding(
                        padding: const EdgeInsets.only(top: 9),
                        child: Row(children: [
                          Expanded(child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Txt.bodyMedium)),
                          const SizedBox(width: 8),
                          _StockBadge(p),
                        ]),
                      ),
                    if (low.length > 5)
                      Padding(
                        padding: const EdgeInsets.only(top: 9),
                        child: Text('+ ${low.length - 5} autre${low.length - 5 > 1 ? 's' : ''} — voir le stock', style: Txt.bodySmall.copyWith(color: muted)),
                      ),
                  ]),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

class _StockTab extends StatelessWidget {
  final CaisseController vm;
  const _StockTab(this.vm);

  Future<void> _edit(BuildContext context, StockItem item) async {
    final ctl = TextEditingController(text: '${item.threshold}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text('Seuil d’alerte', style: Txt.titleMedium),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${item.name} — stock actuel : ${item.stock}', style: Txt.bodySmall.copyWith(color: muted)),
          const SizedBox(height: 10),
          LabeledField('Alerter quand le stock est inférieur ou égal à', ctl, '$seuilAlerteDefaut',
              keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly]),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Enregistrer', style: TextStyle(color: green))),
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler', style: TextStyle(color: muted))),
        ],
      ),
    );
    if (ok == true) vm.setThreshold(item.uuid, int.tryParse(ctl.text) ?? item.threshold);
    ctl.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const _Greeting('Stock', 'Suivi des quantités', 'Alerte quand le stock atteint le seuil du produit ($seuilAlerteDefaut par défaut).'),
        PrimaryButton('Ajouter un produit (scan)', vm.openAddProduct, leadingIcon: AppIcons.scan, margin: const EdgeInsets.only(top: 14)),
        if (vm.pendingProducts.isNotEmpty) _PendingProductsSection(vm),
        const SectionTitle('Alertes', 'Bientôt épuisés'),
        if (vm.lowStock.isEmpty)
          const EmptyBox(AppIcons.box, 'Aucune alerte', 'Tous les produits sont au-dessus de leur seuil d’alerte.')
        else
          Container(
            width: double.infinity, padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(color: const Color(0xFFFFF2D8), borderRadius: BorderRadius.circular(17)),
            child: Column(children: [
              for (final p in vm.lowStock) ...[
                InkWell(
                  onTap: () => _edit(context, p),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 62),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                          Text(p.name, style: Txt.titleSmall),
                          Text('Seuil d’alerte : ${p.threshold}', style: Txt.bodySmall.copyWith(color: muted)),
                        ]),
                      ),
                      _StockBadge(p),
                    ]),
                  ),
                ),
                const AppDivider(),
              ],
            ]),
          ),
        SectionTitle('${vm.stockItems.length} produits', 'Tous les produits'),
        Container(
          width: double.infinity, padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(17)),
          child: Column(children: [
            if (vm.stockItems.isEmpty)
              Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Text('Aucun produit.', style: Txt.bodySmall.copyWith(color: muted))),
            for (final p in vm.stockItems) ...[
              Container(
                constraints: const BoxConstraints(minHeight: 64),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.name, style: Txt.titleSmall),
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text('Stock : ${p.stock} • Seuil : ${p.threshold}', style: Txt.bodySmall.copyWith(color: p.low ? danger : muted)),
                      ),
                    ]),
                  ),
                  GreenTextButton('Seuil', () => _edit(context, p)),
                ]),
              ),
              const AppDivider(),
            ],
          ]),
        ),
      ]);
}

/// Produits ajoutés par l'équipe : confirmation ou refus EN MASSE. Tout est coché par défaut.
class _PendingProductsSection extends StatefulWidget {
  final CaisseController vm;
  const _PendingProductsSection(this.vm);
  @override
  State<_PendingProductsSection> createState() => _PendingProductsSectionState();
}

class _PendingProductsSectionState extends State<_PendingProductsSection> {
  final Set<String> _deselected = {};

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final pending = vm.pendingProducts;
    final selected = pending.where((p) => !_deselected.contains(p.uuid)).map((p) => p.uuid).toList();
    final all = selected.length == pending.length;
    final s = pending.length > 1 ? 's' : '';

    void toggleAll(bool check) => setState(() {
          _deselected.clear();
          if (!check) _deselected.addAll(pending.map((p) => p.uuid));
        });

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionTitle('À confirmer', '${pending.length} produit$s ajouté$s'),
      Container(
        width: double.infinity, padding: const EdgeInsets.fromLTRB(8, 4, 14, 14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(17)),
        child: Column(children: [
          InkWell(
            onTap: () => toggleAll(!all),
            child: Row(children: [
              Checkbox(value: all, onChanged: (v) => toggleAll(v == true), activeColor: green),
              Text('Tout sélectionner (${selected.length}/${pending.length})', style: Txt.labelMedium),
            ]),
          ),
          const AppDivider(),
          for (final p in pending) ...[
            InkWell(
              onTap: () => setState(() => _deselected.contains(p.uuid) ? _deselected.remove(p.uuid) : _deselected.add(p.uuid)),
              child: Row(children: [
                Checkbox(
                  value: !_deselected.contains(p.uuid), activeColor: green,
                  onChanged: (v) => setState(() => v == true ? _deselected.remove(p.uuid) : _deselected.add(p.uuid)),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.name, style: Txt.titleSmall),
                      Padding(padding: const EdgeInsets.only(top: 2), child: Text('Code ${p.code} • ${p.price.toFcfa()}', style: Txt.bodySmall.copyWith(color: muted))),
                      Text('Stock initial : ${p.stock} • Seuil : ${p.threshold}', style: Txt.bodySmall.copyWith(color: muted)),
                    ]),
                  ),
                ),
              ]),
            ),
            const AppDivider(),
          ],
          PrimaryButton('Confirmer la sélection (${selected.length})', () => vm.confirmProducts(selected),
              enabled: selected.isNotEmpty, leadingIcon: AppIcons.check, margin: const EdgeInsets.only(top: 13)),
          SizedBox(
            width: double.infinity,
            child: TextButton(
              onPressed: selected.isEmpty ? null : () => vm.rejectProducts(selected),
              child: Text('Refuser la sélection', style: Txt.labelMedium.copyWith(color: danger)),
            ),
          ),
        ]),
      ),
    ]);
  }
}

// ---------- Onglet Rapports ----------

class _ReportsTab extends StatelessWidget {
  final CaisseController vm;
  const _ReportsTab(this.vm);

  @override
  Widget build(BuildContext context) {
    final validated = vm.paymentRequests.where((r) => r.status == RequestStatus.validated).toList();
    int sum(Iterable<PaymentRequest> l) => l.fold(0, (a, r) => a + r.amount);
    final mobileTotal = sum(validated.where((r) => r.method == PaymentMethod.mobile));
    final cashTotal = sum(validated.where((r) => r.method == PaymentMethod.cash));

    final bars = vm.weeklyBars;
    var peak = -1, best = -1;
    for (var i = 0; i < bars.length; i++) {
      if (bars[i] > best) { best = bars[i]; peak = i; }
    }
    const days = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const _Greeting('Rapports d’activité', 'Résultats des ventes'),
      Container(
        margin: const EdgeInsets.only(top: 15), width: double.infinity, padding: const EdgeInsets.all(19),
        decoration: BoxDecoration(color: green, borderRadius: BorderRadius.circular(19)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Chiffre d’affaires validé', style: Txt.bodySmall.copyWith(color: const Color(0xFFB3CCC5))),
          Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(sum(validated).toFcfa(), style: Txt.displaySmall.copyWith(color: Colors.white))),
          Text('${validated.length} ventes validées', style: Txt.bodySmall.copyWith(color: lime)),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: _BreakdownCard('Mobile Money', mobileTotal.toFcfa())),
          const SizedBox(width: 9),
          Expanded(child: _BreakdownCard('Caisse — espèces', cashTotal.toFcfa())),
        ]),
      ),
      // Histogramme : ventes validées de la semaine en cours (données de la base)
      Container(
        margin: const EdgeInsets.only(top: 10), width: double.infinity, padding: const EdgeInsets.fromLTRB(14, 20, 14, 12),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(17)),
        child: Column(children: [
          Container(
            height: 160,
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: line))),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
              for (var i = 0; i < bars.length; i++)
                Container(
                  width: 20, height: 160 * bars[i] / 100,
                  decoration: BoxDecoration(
                    color: i == peak && bars[i] > 2 ? lime : green.withOpacity(0.85),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
                  ),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
              for (final d in days) SizedBox(width: 20, child: Text(d, style: Txt.bodySmall.copyWith(color: muted), textAlign: TextAlign.center)),
            ]),
          ),
        ]),
      ),
    ]);
  }
}

class _BreakdownCard extends StatelessWidget {
  final String label, value;
  const _BreakdownCard(this.label, this.value);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: Txt.bodySmall.copyWith(color: muted)),
          Padding(padding: const EdgeInsets.only(top: 5), child: Text(value, style: Txt.titleSmall.copyWith(color: green))),
        ]),
      );
}
