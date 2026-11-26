import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../app/caisse_controller.dart';
import '../../data/local/entities.dart' show seuilAlerteDefaut;
import '../app_icons.dart';
import '../barcode_view.dart';
import '../components.dart';
import '../theme.dart';

/// Ajout d'un produit, ouvert aux 4 rôles. Même caméra et même lecteur que l'écran de scan de vente :
/// le code détecté est inscrit automatiquement, et sur le MÊME écran on renseigne le nom, le prix,
/// le stock initial et le seuil d'alerte (10 par défaut).
///  - gérant / boss : le produit est disponible tout de suite ;
///  - les autres rôles : il attend la confirmation du gérant ou du boss (onglet Stock).
class AddProductScreen extends StatefulWidget {
  final VoidCallback onBack;
  const AddProductScreen({super.key, required this.onBack});
  @override
  State<AddProductScreen> createState() => _AddProductScreenState();
}

class _AddProductScreenState extends State<AddProductScreen> {
  final _code = TextEditingController();
  final _name = TextEditingController();
  final _price = TextEditingController();
  final _stock = TextEditingController();
  final _threshold = TextEditingController(text: '$seuilAlerteDefaut');
  bool _scanning = true, _lookingUp = false, _saving = false;
  String? _duplicate;

  final _digits = [FilteringTextInputFormatter.digitsOnly];

  @override
  void dispose() {
    for (final c in [_code, _name, _price, _stock, _threshold]) {
      c.dispose();
    }
    super.dispose();
  }

  void _onCode(String lu) {
    if (_lookingUp) return;
    setState(() => _lookingUp = true);
    context.read<CaisseController>().checkNewBarcode(lu, (existant) {
      if (!mounted) return;
      setState(() {
        _lookingUp = false;
        if (existant != null) {
          _duplicate = 'Ce code existe déjà : « $existant »';
        } else {
          _duplicate = null;
          _code.text = lu;
          _scanning = false;
        }
      });
    });
  }

  bool get _valide => !_saving && _code.text.trim().isNotEmpty && _name.text.trim().isNotEmpty && (int.tryParse(_price.text) ?? 0) > 0;

  void _save() {
    final vm = context.read<CaisseController>();
    setState(() => _saving = true);
    vm.addScannedProductToCatalog(
      _code.text, _name.text, int.tryParse(_price.text) ?? 0, int.tryParse(_stock.text) ?? 0,
      int.tryParse(_threshold.text) ?? seuilAlerteDefaut,
      (ok) {
        if (!mounted) return;
        setState(() {
          _saving = false;
          if (ok) {
            // prêt pour le produit suivant
            _code.clear(); _name.clear(); _price.clear(); _stock.clear();
            _threshold.text = '$seuilAlerteDefaut';
            _duplicate = null;
            _scanning = true;
          }
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<CaisseController>();
    return Scaffold(
      backgroundColor: paper,
      body: Stack(children: [
        Column(children: [
          AppTopBar(title: 'Ajouter un produit', onBack: widget.onBack),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 24 + bottomInset(context)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                // ----- Caméra : le code se lit tout seul -----
                if (_scanning) ...[
                  Text('Placez le code-barres du produit dans le cadre : il est détecté automatiquement.',
                      style: Txt.bodySmall.copyWith(color: muted)),
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      height: 300, color: cameraBg,
                      child: Stack(alignment: Alignment.center, children: [
                        Positioned.fill(child: BarcodeCameraView(enabled: _scanning && !_lookingUp, onCode: _onCode)),
                        const ScannerFrame(),
                      ]),
                    ),
                  ),
                  if (_duplicate != null)
                    Container(
                      margin: const EdgeInsets.only(top: 14), padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: danger.withOpacity(0.1), borderRadius: BorderRadius.circular(12)),
                      child: Text(_duplicate!, style: Txt.bodySmall.copyWith(color: danger), textAlign: TextAlign.center),
                    ),
                ] else
                  GreenTextButton('Scanner un autre code', () => setState(() { _code.clear(); _duplicate = null; _scanning = true; })),
                const SizedBox(height: 14),

                // ----- Informations du produit (même écran) -----
                Container(
                  padding: const EdgeInsets.all(15),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(17)),
                  child: Column(children: [
                    LabeledField('Code-barres', _code, 'Scannez ou saisissez le code', onChanged: (_) => setState(() {})),
                    const SizedBox(height: 11),
                    LabeledField('Nom du produit', _name, 'Ex. Bière blonde', onChanged: (_) => setState(() {})),
                    const SizedBox(height: 11),
                    LabeledField('Prix de vente (FCFA)', _price, 'Ex. 1 000',
                        keyboardType: TextInputType.number, inputFormatters: _digits, onChanged: (_) => setState(() {})),
                    const SizedBox(height: 11),
                    LabeledField('Stock initial', _stock, 'Ex. 24', keyboardType: TextInputType.number, inputFormatters: _digits),
                    const SizedBox(height: 11),
                    LabeledField('Seuil d’alerte (alerte quand le stock est inférieur ou égal)', _threshold, '$seuilAlerteDefaut',
                        keyboardType: TextInputType.number, inputFormatters: _digits),
                  ]),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: const Color(0xFFFFF2D8), borderRadius: BorderRadius.circular(12)),
                  child: Text(
                    vm.canConfirmProducts
                        ? 'Le produit sera disponible tout de suite à la vente.'
                        : 'Ce produit devra être confirmé par le gérant ou le boss avant d’être vendu.',
                    style: Txt.bodySmall.copyWith(color: const Color(0xFF8E651E)), textAlign: TextAlign.center,
                  ),
                ),
                PrimaryButton('Enregistrer le produit', _save,
                    enabled: _valide, leadingIcon: AppIcons.plus, margin: const EdgeInsets.only(top: 14)),
              ]),
            ),
          ),
        ]),
        Positioned(left: 0, right: 0, bottom: bottomInset(context) + 24, child: Center(child: ToastPill(vm.toast))),
      ]),
    );
  }
}
