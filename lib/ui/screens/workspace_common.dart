import 'package:flutter/material.dart';

import '../../app/ui_models.dart';
import '../app_icons.dart';
import '../components.dart';
import '../theme.dart';

// Éléments communs aux espaces de travail (Caissier, Gérant, Boss)

class WorkspaceHeader extends StatelessWidget {
  final String title, exitLabel;
  final VoidCallback onExit;
  const WorkspaceHeader({super.key, required this.title, required this.exitLabel, required this.onExit});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity, color: greenDark,
        padding: EdgeInsets.fromLTRB(20, topInset(context) + 18, 20, 18),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('ESPACE DE TRAVAIL', style: Txt.labelSmall.copyWith(color: lime)),
            Padding(padding: const EdgeInsets.only(top: 2), child: Text(title, style: Txt.headlineLarge.copyWith(color: Colors.white))),
          ]),
          InkWell(
            onTap: onExit, borderRadius: BorderRadius.circular(10),
            child: Container(
              constraints: const BoxConstraints(minHeight: 40), padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.08), borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white.withOpacity(0.18)),
              ),
              child: Text(exitLabel, maxLines: 1, style: Txt.labelMedium.copyWith(color: Colors.white)),
            ),
          ),
        ]),
      );
}

class SectionTitle extends StatelessWidget {
  final String eyebrow, title;
  const SectionTitle(this.eyebrow, this.title, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 25, bottom: 10),
        child: SizedBox(
          width: double.infinity,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(eyebrow.toUpperCase(), style: Txt.labelSmall.copyWith(fontSize: 10, color: green)),
            Padding(padding: const EdgeInsets.only(top: 2), child: Text(title, style: Txt.headlineSmall)),
          ]),
        ),
      );
}

class SummaryCard extends StatelessWidget {
  final String label, value, caption;
  const SummaryCard(this.label, this.value, this.caption, {super.key});

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Container(
          width: double.infinity, constraints: const BoxConstraints(minHeight: 117), color: green,
          child: CustomPaint(
            painter: _RingPainter(),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: Txt.bodySmall.copyWith(color: const Color(0xFFB2CBC3))),
                Text(value, style: Txt.displayMedium.copyWith(fontSize: 38, color: Colors.white)),
                Text(caption, style: Txt.bodySmall.copyWith(color: lime)),
              ]),
            ),
          ),
        ),
      );
}

class _RingPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) => canvas.drawCircle(
      Offset(size.width, 0), 49,
      Paint()..color = lime.withOpacity(0.12)..style = PaintingStyle.stroke..strokeWidth = 22);

  @override
  bool shouldRepaint(_RingPainter o) => false;
}

class EmptyBox extends StatelessWidget {
  final List<String> icon;
  final String title, text;
  const EmptyBox(this.icon, this.title, this.text, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity, constraints: const BoxConstraints(minHeight: 180), padding: const EdgeInsets.all(25),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFFD6D5CC))),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          AppIcon(icon, size: 30, color: green),
          Padding(padding: const EdgeInsets.only(top: 10), child: Text(title, style: Txt.titleSmall)),
          Padding(padding: const EdgeInsets.only(top: 4), child: Text(text, style: Txt.bodySmall.copyWith(color: muted), textAlign: TextAlign.center)),
        ]),
      );
}

class ValidateButton extends StatelessWidget {
  final VoidCallback onTap;
  final String label;
  const ValidateButton(this.onTap, {super.key, this.label = 'Valider'});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap, borderRadius: BorderRadius.circular(9),
        child: Container(
          constraints: const BoxConstraints(minHeight: 40), padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: green, borderRadius: BorderRadius.circular(9)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const AppIcon(AppIcons.check, size: 16, color: Colors.white),
            Text('  $label', style: Txt.labelMedium.copyWith(color: Colors.white)),
          ]),
        ),
      );
}

class ValidatedLabel extends StatelessWidget {
  const ValidatedLabel({super.key});
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        const AppIcon(AppIcons.check, size: 15, color: green),
        Text(' Validé', style: Txt.labelMedium.copyWith(color: green)),
      ]);
}

class DisbursementCard extends StatelessWidget {
  final DisbursementRequest request;
  final Widget trailing;
  const DisbursementCard(this.request, this.trailing, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity, constraints: const BoxConstraints(minHeight: 70), padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: line)),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${request.id} • ${request.createdAt}', style: Txt.bodySmall.copyWith(color: muted)),
              Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text(request.reason, style: Txt.titleSmall)),
              Text(request.amount.toFcfa(), style: Txt.labelMedium.copyWith(color: green)),
            ]),
          ),
          trailing,
        ]),
      );
}

/// Pastille d'état « En attente du Gérant » / « Validé ».
class StatusPill extends StatelessWidget {
  final bool pending;
  final String pendingText;
  const StatusPill({super.key, required this.pending, this.pendingText = 'En attente du Gérant'});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(color: pending ? const Color(0xFFFFF2D8) : const Color(0xFFE9F3E4), borderRadius: BorderRadius.circular(99)),
        child: Text(pending ? pendingText : 'Validé',
            style: Txt.labelMedium.copyWith(fontSize: 11, color: pending ? const Color(0xFF8E651E) : green)),
      );
}

/// Carte « demande de paiement » : validation par le caissier ou le gérant.
class PaymentRequestCard extends StatelessWidget {
  final PaymentRequest request;
  final VoidCallback onValidate;
  const PaymentRequestCard(this.request, this.onValidate, {super.key});

  @override
  Widget build(BuildContext context) {
    final validated = request.status == RequestStatus.validated;
    final mobile = request.method == PaymentMethod.mobile;
    return Container(
      width: double.infinity, constraints: const BoxConstraints(minHeight: 80), padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(validated ? 0.72 : 1), borderRadius: BorderRadius.circular(16), border: Border.all(color: line)),
      child: Row(children: [
        Container(
          width: 44, height: 44, alignment: Alignment.center,
          decoration: BoxDecoration(color: mobile ? const Color(0xFFE6F0D9) : cashBg, borderRadius: BorderRadius.circular(13)),
          child: mobile
              ? const AppIcon(AppIcons.wallet, size: 22, color: green)
              : const Text('CFA', style: TextStyle(color: cashFg, fontSize: 11, fontWeight: FontWeight.w800)),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${request.id} • ${request.createdAt}', style: Txt.bodySmall.copyWith(color: muted)),
            Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text(request.amount.toFcfa(), style: Txt.titleSmall)),
            Text(mobile ? 'Mobile Money' : 'Caisse — espèces', style: Txt.bodySmall.copyWith(color: green)),
          ]),
        ),
        const SizedBox(width: 11),
        validated ? const ValidatedLabel() : ValidateButton(onValidate),
      ]),
    );
  }
}
