import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../app/caisse_controller.dart';
import '../../app/ui_models.dart';
import '../app_icons.dart';
import '../barcode_view.dart';
import '../components.dart';
import '../theme.dart';

/// Écran de scan : flux caméra + lecture des codes-barres / QR. Le produit est retrouvé dans la base par son code.
/// Les feuilles du bas (quantité, « scanner un autre produit ? ») sont des bottom sheets.
class ScanScreen extends StatefulWidget {
  final VoidCallback onBack, onSearch, onPay;
  const ScanScreen({super.key, required this.onBack, required this.onSearch, required this.onPay});
  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  bool _sheetOpen = false;
  bool _lookingUp = false;

  void _onCode(String code) {
    if (_lookingUp || _sheetOpen) return;
    final vm = context.read<CaisseController>();
    setState(() => _lookingUp = true);
    vm.scanBarcode(code, (found) {
      if (!mounted) return;
      setState(() => _lookingUp = false);
      if (found) _flow();
    });
  }

  Future<void> _flow() async {
    final vm = context.read<CaisseController>();
    setState(() => _sheetOpen = true);
    final added = await _sheet<bool>((_) => const _QuantitySheet());
    if (added == true && mounted) {
      final pay = await _sheet<bool>((_) => const _ContinueSheet());
      if (pay == true) {
        widget.onPay();
      } else if (pay == false) {
        vm.resetScan();
      }
    }
    if (mounted) setState(() => _sheetOpen = false);
  }

  Future<T?> _sheet<T>(WidgetBuilder builder) => showModalBottomSheet<T>(
        context: context, isScrollControlled: true, backgroundColor: paper,
        barrierColor: const Color(0xAD051410),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        builder: builder,
      );

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<CaisseController>();
    final codeInconnu = vm.codeInconnu;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: cameraBg,
        body: Stack(children: [
          Positioned.fill(child: BarcodeCameraView(enabled: !_sheetOpen && !_lookingUp, onCode: _onCode)),
          SafeArea(
            child: Column(children: [
              SizedBox(
                height: 86,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    _CameraButton(AppIcons.arrow, 'Retour', widget.onBack),
                    Text('Scanner un produit', style: Txt.titleMedium.copyWith(color: Colors.white)),
                    _CameraButton(AppIcons.signal, 'Signal', () {}),
                  ]),
                ),
              ),
              const Spacer(),
              const ScannerFrame(),
              Padding(
                padding: const EdgeInsets.only(top: 18),
                child: Column(children: [
                  Text('Placez le code dans le cadre', style: Txt.titleMedium.copyWith(color: Colors.white)),
                  const SizedBox(height: 5),
                  Text('La détection se fait automatiquement', style: Txt.bodySmall.copyWith(color: const Color(0xFFB8C4C0))),
                ]),
              ),
              // Code lu par la caméra mais absent de la base
              if (codeInconnu != null)
                Container(
                  margin: const EdgeInsets.fromLTRB(32, 14, 32, 0),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(color: const Color(0xFFB3261E).withOpacity(0.92), borderRadius: BorderRadius.circular(14)),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('Produit non trouvé', style: Txt.titleSmall.copyWith(color: Colors.white)),
                    const SizedBox(height: 2),
                    Text('Aucun produit ne correspond au code $codeInconnu',
                        style: Txt.bodySmall.copyWith(color: const Color(0xFFFFDAD6)), textAlign: TextAlign.center),
                  ]),
                ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                child: SecondaryButton('Rechercher à la place', widget.onSearch, leadingIcon: AppIcons.search, onDark: true),
              ),
            ]),
          ),
          Positioned(left: 0, right: 0, bottom: bottomInset(context) + 110, child: Center(child: ToastPill(vm.toast))),
        ]),
      ),
    );
  }
}

class _CameraButton extends StatelessWidget {
  final List<String> icon;
  final String tooltip;
  final VoidCallback onTap;
  const _CameraButton(this.icon, this.tooltip, this.onTap);

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: InkWell(
          customBorder: const CircleBorder(), onTap: onTap,
          child: Container(
            width: 41, height: 41, alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFF091814).withOpacity(0.5), shape: BoxShape.circle,
              border: Border.all(color: Colors.white.withOpacity(0.18)),
            ),
            child: AppIcon(icon, size: 22, color: Colors.white),
          ),
        ),
      );
}

/// Feuille « PRODUIT DÉTECTÉ » : quantité puis ajout au panier. Pop(true) si le produit est ajouté.
class _QuantitySheet extends StatefulWidget {
  const _QuantitySheet();
  @override
  State<_QuantitySheet> createState() => _QuantitySheetState();
}

class _QuantitySheetState extends State<_QuantitySheet> {
  int _q = 1;
  final _ctl = TextEditingController(text: '1');

  void _set(int v, int stock) {
    _q = v.clamp(1, stock < 1 ? 1 : stock);
    _ctl.text = '$_q';
    _ctl.selection = TextSelection.collapsed(offset: _ctl.text.length);
    setState(() {});
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.read<CaisseController>();
    final p = vm.scannedProduct;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 24, 20, 24 + MediaQuery.viewInsetsOf(context).bottom + bottomInset(context)),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('PRODUIT DÉTECTÉ', style: Txt.labelSmall.copyWith(color: green), textAlign: TextAlign.center),
          Container(
            margin: const EdgeInsets.only(top: 14, bottom: 20), padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: line)),
            child: Row(children: [
              ProductMark(p),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p.name, style: Txt.titleMedium),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text('${p.detail} • Stock disponible : ${p.stock}', style: Txt.bodySmall.copyWith(color: muted)),
                  ),
                  Text(p.price.toFcfa(), style: Txt.labelMedium.copyWith(color: green)),
                ]),
              ),
              const SoftIconBox(AppIcons.check, size: 30, iconSize: 17, radius: 15, bg: Color(0xFFE6F0D9)),
            ]),
          ),
          Text('Nombre d’exemplaires', style: Txt.labelMedium),
          Container(
            height: 52, margin: const EdgeInsets.only(top: 9),
            decoration: BoxDecoration(color: const Color(0xFFF5F3EC), borderRadius: BorderRadius.circular(14), border: Border.all(color: line)),
            child: Row(children: [
              _QtyButton(AppIcons.minus, () => _set(_q - 1, p.stock)),
              Expanded(
                child: TextField(
                  controller: _ctl, textAlign: TextAlign.center, keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  style: const TextStyle(color: ink, fontSize: 18, fontWeight: FontWeight.w800),
                  cursorColor: green,
                  decoration: const InputDecoration(border: InputBorder.none, isCollapsed: true),
                  onChanged: (t) {
                    final n = int.tryParse(t) ?? 1;
                    final c = n.clamp(1, p.stock < 1 ? 1 : p.stock);
                    setState(() => _q = c);
                    if (c != n) {
                      _ctl.text = '$c';
                      _ctl.selection = TextSelection.collapsed(offset: _ctl.text.length);
                    }
                  },
                ),
              ),
              _QtyButton(AppIcons.plus, () => _set(_q + 1, p.stock)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 4),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text('Total pour ce produit', style: Txt.bodySmall.copyWith(color: muted)),
              Text((p.price * _q).toFcfa(), style: Txt.titleSmall.copyWith(color: green)),
            ]),
          ),
          PrimaryButton(
            p.stock == 0 ? 'Produit en rupture de stock' : 'Ajouter au panier',
            () {
              // On ne passe à « Continuer / Payer » que si le produit est vraiment dans le panier
              if (vm.addScannedProduct(_q)) Navigator.of(context).pop(true);
            },
            enabled: p.stock > 0, margin: const EdgeInsets.only(top: 12),
          ),
          GreenTextButton('Annuler', () => Navigator.of(context).pop(false)),
        ]),
      ),
    );
  }
}

class _QtyButton extends StatelessWidget {
  final List<String> icon;
  final VoidCallback onTap;
  const _QtyButton(this.icon, this.onTap);
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white, shape: const CircleBorder(),
        child: InkWell(customBorder: const CircleBorder(), onTap: onTap,
            child: SizedBox(width: 52, height: 52, child: Center(child: AppIcon(icon, size: 20, color: green)))),
      );
}

/// Feuille « Voulez-vous scanner un autre produit ? ». Pop(false) = autre produit, Pop(true) = paiement.
class _ContinueSheet extends StatelessWidget {
  const _ContinueSheet();

  @override
  Widget build(BuildContext context) {
    final count = context.read<CaisseController>().count;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 8, 20, 24 + bottomInset(context)),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 72, height: 72, alignment: Alignment.center,
          decoration: const BoxDecoration(color: Color(0xFFE9EFDD), shape: BoxShape.circle),
          child: Container(
            width: 58, height: 58, alignment: Alignment.center,
            decoration: const BoxDecoration(color: green, shape: BoxShape.circle),
            child: const AppIcon(AppIcons.check, size: 28, color: lime),
          ),
        ),
        Padding(padding: const EdgeInsets.only(top: 14), child: Text('PRODUIT AJOUTÉ AU PANIER', style: Txt.labelSmall.copyWith(color: green))),
        Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 7),
          child: Text('Voulez-vous scanner un autre produit ?',
              style: Txt.headlineSmall.copyWith(fontSize: 26), textAlign: TextAlign.center),
        ),
        Text('Votre panier contient maintenant $count article${count > 1 ? 's' : ''}.', style: Txt.bodySmall.copyWith(color: muted)),
        PrimaryButton('Oui, scanner un autre produit', () => Navigator.of(context).pop(false), margin: const EdgeInsets.only(top: 20)),
        SecondaryButton('Non, passer au paiement', () => Navigator.of(context).pop(true), margin: const EdgeInsets.only(top: 12)),
      ]),
    );
  }
}
