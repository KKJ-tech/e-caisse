import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../app/caisse_controller.dart';
import '../../app/ui_models.dart';
import '../app_icons.dart';
import '../components.dart';
import '../theme.dart';
import 'workspace_common.dart';

class CashierScreen extends StatefulWidget {
  const CashierScreen({super.key});
  @override
  State<CashierScreen> createState() => _CashierScreenState();
}

class _CashierScreenState extends State<CashierScreen> {
  final _amount = TextEditingController();
  final _reason = TextEditingController();
  String _notice = '';

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<CaisseController>();
    final pending = vm.paymentRequests.where((r) => r.status == RequestStatus.pending).length;
    final auth = vm.authenticatedRole ?? UiRole.cashier;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: workspace,
        body: Column(children: [
          WorkspaceHeader(
            title: 'Caissier',
            exitLabel: auth == UiRole.cashier ? 'Déconnexion' : 'Retour ${auth.label}',
            onExit: () => auth == UiRole.cashier ? vm.logout() : vm.openWorkspace(auth),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottomInset(context)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SummaryCard('Demandes en attente', '$pending', 'À vérifier et valider'),
                const SectionTitle('Catalogue', 'Ajouter un produit'),
                PrimaryButton('Scanner un produit à ajouter', vm.openAddProduct, leadingIcon: AppIcons.scan),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('Le gérant ou le boss devra le confirmer avant la vente.', style: Txt.bodySmall.copyWith(color: muted)),
                ),
                const SectionTitle('Caisse', 'Demander un décaissement'),
                Container(
                  padding: const EdgeInsets.all(15),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(17), border: Border.all(color: line)),
                  child: Column(children: [
                    LabeledField('Montant à décaisser (FCFA)', _amount, 'Ex. 25 000',
                        keyboardType: TextInputType.number, container: const Color(0xFFF8F6F0),
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly]),
                    const SizedBox(height: 10),
                    LabeledField('Motif du décaissement', _reason, 'Ex. Achat de fournitures', container: const Color(0xFFF8F6F0)),
                    const SizedBox(height: 10),
                    PrimaryButton('Soumettre au Gérant', () {
                      vm.submitDisbursement(int.tryParse(_amount.text) ?? 0, _reason.text, (ok) {
                        if (ok && mounted) {
                          setState(() {
                            _amount.clear();
                            _reason.clear();
                            _notice = 'Demande envoyée au Gérant pour validation.';
                          });
                        }
                      });
                    }),
                    if (_notice.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity, padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(color: const Color(0xFFEEF6E7), borderRadius: BorderRadius.circular(9)),
                        child: Text(_notice, style: Txt.bodySmall.copyWith(color: green), textAlign: TextAlign.center),
                      ),
                    ],
                  ]),
                ),
                if (vm.disbursements.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 9),
                    child: Column(children: [
                      for (final r in vm.disbursements) ...[
                        DisbursementCard(r, StatusPill(pending: r.status == RequestStatus.pending)),
                        const SizedBox(height: 8),
                      ],
                    ]),
                  ),
                const SectionTitle('Paiements', 'Demandes de validation'),
                if (vm.paymentRequests.isEmpty)
                  const EmptyBox(AppIcons.wallet, 'Aucune demande', 'Les demandes envoyées par le commercial apparaîtront ici.')
                else
                  Column(children: [
                    for (final r in vm.paymentRequests) ...[
                      PaymentRequestCard(r, () => vm.validatePayment(r.id)),
                      const SizedBox(height: 9),
                    ],
                  ]),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
