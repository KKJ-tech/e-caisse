import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../app/caisse_controller.dart';
import '../../app/ui_models.dart';
import '../app_icons.dart';
import '../components.dart';
import '../theme.dart';

// ===========================================================================
// 0. OPÉRATEURS MOBILE MONEY + CODE USSD DE CHACUN
// ===========================================================================

class MobileOperator {
  final String id, name;

  /// Code USSD de l'opérateur pour payer le marchand. {montant} et {reference} sont remplacés automatiquement.
  /// ⚠ À REMPLACER par le format EXACT donné par chaque opérateur pour ton compte marchand.
  final String ussdTemplate;
  final Color color;
  const MobileOperator(this.id, this.name, this.ussdTemplate, this.color);

  String ussdFor(int amount, String reference) =>
      ussdTemplate.replaceAll('{montant}', '$amount').replaceAll('{reference}', reference);

  /// Contenu du QR code : un lien « tel: » qui ouvre le clavier du téléphone avec le code USSD prêt à composer.
  String qrPayloadFor(int amount, String reference) => 'tel:${Uri.encodeComponent(ussdFor(amount, reference))}';
}

class PaymentOptions {
  static const cashId = 'cash';
  static const operators = [
    MobileOperator('orange', 'Orange Money', '*144*2*1*54472737*{montant}#', Color(0xFFE36F22)),
    MobileOperator('moov', 'Moov Money', '*555*62701675*{montant}#', Color(0xFF087F46)),
    MobileOperator('telecel', 'Telecel Money', '*110*NUMERO_MARCHAND*{montant}#', Color(0xFF1F5FA8)),
  ];
}

// ===========================================================================
// 1. Paiement : liste déroulante (3 opérateurs + espèces)
// ===========================================================================

class PaymentScreen extends StatefulWidget {
  final VoidCallback onBack, onRequestValidation, onValidated;
  const PaymentScreen({super.key, required this.onBack, required this.onRequestValidation, required this.onValidated});
  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen> {
  String? _choice;
  bool _busy = false;

  MobileOperator? get _operator {
    for (final o in PaymentOptions.operators) {
      if (o.id == _choice) return o;
    }
    return null;
  }

  Future<void> _askCancel(CaisseController vm) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text('Annuler le paiement ?'),
        content: const Text('La vente en cours est abandonnée. Le stock n’est pas modifié.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Oui, annuler', style: TextStyle(color: Color(0xFFB3261E)))),
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Retour')),
        ],
      ),
    );
    if (ok == true) {
      vm.selectedOperatorName = 'inconnu';
      vm.showToast('Paiement annulé');
      widget.onBack();
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<CaisseController>();
    final op = _operator;
    final isCash = _choice == PaymentOptions.cashId;
    return Scaffold(
      backgroundColor: paper,
      body: Stack(children: [
        Column(children: [
          AppTopBar(title: 'Paiement', onBack: widget.onBack),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottomInset(context)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: double.infinity, padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(color: green, borderRadius: BorderRadius.circular(20)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Total à régler', style: Txt.bodySmall.copyWith(color: const Color(0xFFB7CEC7))),
                    Padding(
                      padding: const EdgeInsets.only(top: 3, bottom: 11),
                      child: Text(vm.amountDue.toFcfa(), style: Txt.displaySmall.copyWith(color: Colors.white)),
                    ),
                    Text('Vente #${vm.nextSaleId}', style: Txt.bodySmall.copyWith(color: const Color(0xFF9DBBB2))),
                    if (vm.amountDue <= 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          vm.count > 0 ? 'Prix introuvable pour les articles du panier : vérifiez le prix des produits.' : 'Votre panier est vide.',
                          style: Txt.bodySmall.copyWith(color: const Color(0xFFFFD9A0)),
                        ),
                      ),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 24, bottom: 10),
                  child: Text('Mode de paiement', style: Txt.headlineMedium),
                ),
                _ModeDropdown(_choice, (id) {
                  setState(() => _choice = id);
                  vm.selectedOperatorName = PaymentOptions.operators.where((o) => o.id == id).firstOrNull?.name ?? 'inconnu';
                }),
                if (op != null)
                  _MobilePanel(vm, op, widget.onRequestValidation)
                else if (isCash)
                  _CashPanel(
                    amount: vm.amountDue, busy: _busy,
                    onValidate: () {
                      if (_busy) return;
                      setState(() => _busy = true);
                      vm.confirmCashPayment((result) {
                        if (!mounted) return;
                        switch (result) {
                          case CashResult.validated:
                            widget.onValidated(); // stock mis à jour -> reçu
                          case CashResult.pendingAtCashier:
                            widget.onRequestValidation(); // le caissier validera
                          case CashResult.failed:
                            setState(() => _busy = false);
                        }
                      });
                    },
                    onCancel: () => _askCancel(vm),
                  ),
              ]),
            ),
          ),
        ]),
        Positioned(left: 0, right: 0, bottom: bottomInset(context) + 80, child: Center(child: ToastPill(vm.toast))),
      ]),
    );
  }
}

class _ModeDropdown extends StatelessWidget {
  final String? choiceId;
  final ValueChanged<String> onSelect;
  const _ModeDropdown(this.choiceId, this.onSelect);

  @override
  Widget build(BuildContext context) {
    final label = PaymentOptions.operators.where((o) => o.id == choiceId).firstOrNull?.name ??
        (choiceId == PaymentOptions.cashId ? 'Paiement en espèces' : null);
    return LayoutBuilder(
      builder: (context, box) => PopupMenuButton<String>(
        onSelected: onSelect, position: PopupMenuPosition.under, color: Colors.white,
        constraints: BoxConstraints.tightFor(width: box.maxWidth),
        itemBuilder: (_) => [
          for (final op in PaymentOptions.operators)
            PopupMenuItem(
              value: op.id,
              child: Row(children: [
                Container(width: 12, height: 12, decoration: BoxDecoration(color: op.color, shape: BoxShape.circle)),
                const SizedBox(width: 12),
                Text(op.name, style: Txt.bodyMedium),
              ]),
            ),
          PopupMenuItem(
            value: PaymentOptions.cashId,
            child: Row(children: [
              const Text('CFA', style: TextStyle(color: cashFg, fontSize: 10, fontWeight: FontWeight.w800)),
              const SizedBox(width: 12),
              Text('Paiement en espèces', style: Txt.bodyMedium),
            ]),
          ),
        ],
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: line)),
          child: Row(children: [
            Expanded(child: Text(label ?? 'Choisissez un mode de paiement', style: Txt.titleSmall.copyWith(color: label != null ? ink : muted))),
            RotatedBox(quarterTurns: 1, child: const AppIcon(AppIcons.chevron, size: 20, color: muted)),
          ]),
        ),
      ),
    );
  }
}

class _MobilePanel extends StatelessWidget {
  final CaisseController vm;
  final MobileOperator op;
  final VoidCallback onRequestValidation;
  const _MobilePanel(this.vm, this.op, this.onRequestValidation);

  @override
  Widget build(BuildContext context) {
    final reference = vm.nextSaleId.replaceAll('-', '');
    final montant = vm.amountDue;
    final ussd = op.ussdFor(montant, reference);
    final qrPayload = op.qrPayloadFor(montant, reference);

    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: op.color.withOpacity(0.10), borderRadius: BorderRadius.circular(7),
            border: Border.all(color: op.color.withOpacity(0.40)),
          ),
          child: Text(op.name, style: Txt.labelMedium.copyWith(color: op.color)),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 12),
          child: Text('Scannez ce QR code avec votre téléphone', style: Txt.bodyMedium),
        ),
        Container(
          width: 196, height: 196, padding: const EdgeInsets.all(18), alignment: Alignment.center,
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: const Color(0xFFF0EEE7))),
          child: Stack(alignment: Alignment.center, children: [
            if (montant > 0)
              QrImageView(
                data: qrPayload, padding: EdgeInsets.zero, backgroundColor: Colors.white,
                errorCorrectionLevel: QrErrorCorrectLevel.H, // reste lisible malgré le logo au centre
                eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: ink),
                dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: ink),
              )
            else
              Text('Montant à 0 :\nQR indisponible', style: Txt.bodySmall.copyWith(color: muted)),
            if (montant > 0)
              Container(
                width: 34, height: 34, alignment: Alignment.center,
                decoration: BoxDecoration(color: green, borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.white, width: 4)),
                child: const AppIcon(AppIcons.scan, size: 16, color: lime),
              ),
          ]),
        ),
        Padding(padding: const EdgeInsets.only(top: 13), child: Text(vm.amountDue.toFcfa(), style: Txt.headlineLarge.copyWith(color: green))),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text('Référence : ', style: Txt.bodySmall.copyWith(color: muted)),
          Text(vm.nextSaleId, style: Txt.labelMedium),
        ]),
        Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 10),
          child: Row(children: [
            const Expanded(child: AppDivider()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text('ou composez le code ${op.name}', style: Txt.bodySmall.copyWith(color: const Color(0xFF9BA39F))),
            ),
            const Expanded(child: AppDivider()),
          ]),
        ),
        Container(
          height: 48, padding: const EdgeInsets.only(left: 13, right: 8),
          decoration: BoxDecoration(color: const Color(0xFFF3F1EA), borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            Expanded(
              child: Text(ussd, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontFamily: 'Courier', fontWeight: FontWeight.w700, fontSize: 12, color: ink)),
            ),
            Material(
              color: Colors.white, shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () {
                  Clipboard.setData(ClipboardData(text: ussd));
                  vm.showToast('Code copié');
                },
                child: const SizedBox(width: 36, height: 36, child: Center(child: AppIcon(AppIcons.receipt, size: 18, color: green))),
              ),
            ),
          ]),
        ),
        PrimaryButton('Demander la validation', onRequestValidation, margin: const EdgeInsets.only(top: 16)),
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text('Le caissier confirme le paiement après vérification, puis la vente est validée.',
              style: Txt.bodySmall.copyWith(color: muted), textAlign: TextAlign.center),
        ),
      ]),
    );
  }
}

class _CashPanel extends StatelessWidget {
  final int amount;
  final bool busy;
  final VoidCallback onValidate, onCancel;
  const _CashPanel({required this.amount, required this.busy, required this.onValidate, required this.onCancel});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 20),
        child: Column(children: [
          Container(
            width: double.infinity, padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: cashBg, borderRadius: BorderRadius.circular(16)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('CFA', style: TextStyle(color: cashFg, fontSize: 13, fontWeight: FontWeight.w800)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Paiement en espèces', style: Txt.titleSmall),
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Encaissez ${amount.toFcfa()} puis validez : le stock est mis à jour et le reçu est généré.',
                        style: Txt.bodySmall.copyWith(color: muted)),
                  ),
                ]),
              ),
            ]),
          ),
          PrimaryButton('Valider le paiement', onValidate, enabled: !busy, margin: const EdgeInsets.only(top: 18)),
          SecondaryButton('Annuler le paiement', onCancel, margin: const EdgeInsets.only(top: 9)),
        ]),
      );
}

// ===========================================================================
// 2. Attente de validation par le caissier
// ===========================================================================

class WaitingScreen extends StatelessWidget {
  final VoidCallback onValidated;
  const WaitingScreen({super.key, required this.onValidated});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<CaisseController>();
    final cash = vm.paymentMethod == PaymentMethod.cash;
    final validated = vm.currentRequest?.status == RequestStatus.validated;
    final amount = vm.currentRequest?.amount ?? vm.total;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: PopScope(
        canPop: false,
        child: Scaffold(
          backgroundColor: greenDark,
          body: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(24, topInset(context) + 28, 24, 28 + bottomInset(context)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const BrandMark(container: lime, content: green),
                const SizedBox(width: 10),
                Text('Caisse libre-service', style: Txt.titleLarge.copyWith(color: Colors.white)),
              ]),
              const Padding(padding: EdgeInsets.only(top: 48, bottom: 34), child: Center(child: _PulsingShield())),
              Text(cash ? 'PAIEMENT EN ESPÈCES' : 'PAIEMENT ENVOYÉ', style: Txt.labelSmall.copyWith(color: lime)),
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 12),
                child: Text(cash ? 'Remettez le montant\nau caissier' : 'Vérification\nen cours',
                    style: Txt.displayLarge.copyWith(fontSize: 40, height: 42 / 40, color: Colors.white)),
              ),
              Text(
                '${cash ? 'Le caissier encaisse et valide votre vente. ' : 'Un instant, le caissier confirme votre paiement. '}Montant à régler : ${amount.toFcfa()}.',
                style: Txt.bodyMedium.copyWith(color: const Color(0xFFADBFBA)),
              ),
              Container(
                margin: const EdgeInsets.only(top: 30), padding: const EdgeInsets.only(top: 18),
                decoration: BoxDecoration(border: Border(top: BorderSide(color: Colors.white.withOpacity(0.12)))),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Padding(padding: EdgeInsets.only(top: 4), child: _PulseDot()),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Ne fermez pas cette page', style: Txt.labelMedium.copyWith(color: Colors.white)),
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text('La confirmation prend généralement moins d’une minute.',
                            style: Txt.bodySmall.copyWith(color: const Color(0xFF8DA39D))),
                      ),
                    ]),
                  ),
                ]),
              ),
              const SizedBox(height: 32),
              if (validated)
                PrimaryButton('Paiement validé — voir le reçu', onValidated, container: lime, content: green)
              else
                Container(
                  width: double.infinity, constraints: const BoxConstraints(minHeight: 52),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: lime.withOpacity(0.22))),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    const _PulseDot(),
                    Text('  Demande envoyée à l’espace Caissier', style: Txt.labelMedium.copyWith(color: Colors.white)),
                  ]),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _PulsingShield extends StatefulWidget {
  const _PulsingShield();
  @override
  State<_PulsingShield> createState() => _PulsingShieldState();
}

class _PulsingShieldState extends State<_PulsingShield> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 220, height: 220,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => Stack(alignment: Alignment.center, children: [
            CustomPaint(size: const Size(220, 220), painter: _RingsPainter(1 + 0.04 * _c.value, 0.18 + 0.32 * _c.value)),
            Container(
              width: 84, height: 84, alignment: Alignment.center,
              decoration: BoxDecoration(color: lime, borderRadius: BorderRadius.circular(28)),
              child: const AppIcon(AppIcons.shield, size: 36, color: green),
            ),
          ]),
        ),
      );
}

class _RingsPainter extends CustomPainter {
  final double scale, alpha;
  _RingsPainter(this.scale, this.alpha);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = lime.withOpacity(alpha);
    for (final inset in const [0.0, 25.0, 50.0]) {
      canvas.drawCircle(size.center(Offset.zero), (size.width - 2 * inset) / 2 * scale, paint);
    }
  }

  @override
  bool shouldRepaint(_RingsPainter o) => o.scale != scale || o.alpha != alpha;
}

class _PulseDot extends StatelessWidget {
  const _PulseDot();
  @override
  Widget build(BuildContext context) => Container(
        width: 8, height: 8,
        decoration: BoxDecoration(
          color: lime, shape: BoxShape.circle,
          boxShadow: [BoxShadow(color: lime.withOpacity(0.10), spreadRadius: 6)],
        ),
      );
}

// ===========================================================================
// 3. Reçu
// ===========================================================================

const _mois = ['janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', 'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.'];

String _dateRecu() {
  final d = DateTime.now();
  String t(int n) => n.toString().padLeft(2, '0');
  return '${t(d.day)} ${_mois[d.month - 1]} ${d.year} • ${t(d.hour)}:${t(d.minute)}';
}

class ReceiptScreen extends StatefulWidget {
  final VoidCallback onFinish;
  const ReceiptScreen({super.key, required this.onFinish});
  @override
  State<ReceiptScreen> createState() => _ReceiptScreenState();
}

class _ReceiptScreenState extends State<ReceiptScreen> {
  final String _date = _dateRecu();

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<CaisseController>();
    final request = vm.currentRequest;
    final cash = (request?.method ?? vm.paymentMethod) == PaymentMethod.cash;
    // Les articles viennent de la demande, car le panier peut avoir changé.
    final lines = <(Product, int)>[
      for (final l in request?.items ?? const <PaymentLine>[])
        if (vm.products.where((p) => p.id == l.productId).firstOrNull case final p?) (p, l.quantity),
    ];
    final total = request?.amount ?? vm.total;

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: cream,
        body: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, topInset(context) + 30, 20, 25 + bottomInset(context)),
          child: Column(children: [
            Container(
              width: 84, height: 84, alignment: Alignment.center,
              decoration: const BoxDecoration(color: Color(0xFFE4EBD7), shape: BoxShape.circle),
              child: Container(
                width: 68, height: 68, alignment: Alignment.center,
                decoration: const BoxDecoration(color: green, shape: BoxShape.circle),
                child: const AppIcon(AppIcons.check, size: 38, color: lime),
              ),
            ),
            Padding(padding: const EdgeInsets.only(top: 15), child: Text('Paiement confirmé !', style: Txt.displaySmall)),
            Padding(
              padding: const EdgeInsets.only(top: 5, bottom: 20),
              child: Text('Votre vente a été validée par le caissier.', style: Txt.bodySmall.copyWith(color: muted)),
            ),
            Container(
              width: double.infinity, padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
              child: Column(children: [
                Row(children: [
                  const SoftIconBox(AppIcons.receipt, bg: green, fg: lime, iconSize: 20),
                  const SizedBox(width: 10),
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Reçu de vente', style: Txt.titleLarge.copyWith(fontSize: 18)),
                    Text('Référence #${request?.id ?? vm.nextSaleId}', style: Txt.bodySmall.copyWith(color: muted)),
                  ]),
                ]),
                const _DashedLine(),
                for (final (product, quantity) in lines)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      Flexible(child: Text('$quantity × ${product.name}', style: Txt.bodySmall)),
                      Text((product.price * quantity).toFcfa(), style: Txt.labelMedium),
                    ]),
                  ),
                const _DashedLine(),
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Text('Total payé', style: Txt.titleSmall),
                  Text(total.toFcfa(), style: Txt.headlineSmall.copyWith(color: green)),
                ]),
                Container(
                  margin: const EdgeInsets.only(top: 10), padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: const Color(0xFFF6F4ED), borderRadius: BorderRadius.circular(10)),
                  child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    Text(cash ? 'Espèces' : (vm.selectedOperatorName != 'inconnu' ? vm.selectedOperatorName : 'Mobile Money'),
                        style: Txt.bodySmall.copyWith(color: muted)),
                    Text(_date, style: Txt.labelMedium),
                  ]),
                ),
              ]),
            ),
            SecondaryButton('Recevoir le reçu par SMS', () {}, leadingIcon: AppIcons.receipt, margin: const EdgeInsets.only(top: 13)),
            PrimaryButton('Terminer', widget.onFinish, margin: const EdgeInsets.only(top: 9)),
          ]),
        ),
      ),
    );
  }
}

class _DashedLine extends StatelessWidget {
  const _DashedLine();
  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: SizedBox(height: 1, width: double.infinity, child: CustomPaint(painter: _DashPainter())));
}

class _DashPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0xFFD8D7CF)..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 18) {
      canvas.drawLine(Offset(x, 0), Offset((x + 10).clamp(0, size.width), 0), p);
    }
  }

  @override
  bool shouldRepaint(_DashPainter o) => false;
}
