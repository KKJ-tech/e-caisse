import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/ui_models.dart';
import 'app_icons.dart';
import 'theme.dart';

double topInset(BuildContext c) => MediaQuery.paddingOf(c).top;
double bottomInset(BuildContext c) => MediaQuery.paddingOf(c).bottom;

// ---------------------------------------------------------------------------
// Marque et barre du haut
// ---------------------------------------------------------------------------

class BrandMark extends StatelessWidget {
  final double size;
  final Color container, content;
  const BrandMark({super.key, this.size = 40, this.container = green, this.content = lime});

  @override
  Widget build(BuildContext context) => Transform.rotate(
        angle: -3 * math.pi / 180,
        child: Container(
          width: size, height: size,
          decoration: BoxDecoration(color: container, borderRadius: BorderRadius.circular(size * 0.3)),
          alignment: Alignment.center,
          child: AppIcon(AppIcons.scan, size: size * 0.54, color: content),
        ),
      );
}

class RoundIconButton extends StatelessWidget {
  final List<String> icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color container, tint;
  const RoundIconButton(this.icon, this.tooltip, this.onTap,
      {super.key, this.container = const Color(0xFFEEEAE0), this.tint = ink});

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Material(
          color: container, shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(), onTap: onTap,
            child: SizedBox(width: 40, height: 40, child: Center(child: AppIcon(icon, size: 22, color: tint))),
          ),
        ),
      );
}

/// Barre du haut : logo + « Libre-service / CAISSE » ou bouton retour + titre.
class AppTopBar extends StatelessWidget {
  final String? title;
  final VoidCallback? onBack;
  final bool quiet;
  const AppTopBar({super.key, this.title, this.onBack, this.quiet = false});

  @override
  Widget build(BuildContext context) => Container(
        color: quiet ? paper : cream,
        padding: EdgeInsets.only(top: topInset(context)),
        child: SizedBox(
          height: 78,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            child: Row(children: [
              onBack != null ? RoundIconButton(AppIcons.arrow, 'Retour', onBack!) : const BrandMark(),
              const SizedBox(width: 11),
              Expanded(
                child: title != null
                    ? Text(title!, style: Txt.titleLarge, maxLines: 1, overflow: TextOverflow.ellipsis)
                    : Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Libre-service', style: Txt.titleLarge),
                        Text('CAISSE', style: Txt.labelSmall.copyWith(fontSize: 10, letterSpacing: 1.4, color: muted)),
                      ]),
              ),
              if (onBack == null)
                const _OnlinePill()
              else
                RoundIconButton(AppIcons.user, 'Profil', () {}, container: const Color(0xFFF5F2EA)),
            ]),
          ),
        ),
      );
}

class _OnlinePill extends StatelessWidget {
  const _OnlinePill();
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFFF4FAF2), borderRadius: BorderRadius.circular(99),
          border: Border.all(color: const Color(0xFFD8E5D5)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 6, height: 6, decoration: const BoxDecoration(color: Color(0xFF55A962), shape: BoxShape.circle)),
          const SizedBox(width: 5),
          Text('En ligne', style: Txt.labelMedium.copyWith(color: const Color(0xFF3E6E55))),
        ]),
      );
}

// ---------------------------------------------------------------------------
// Produits
// ---------------------------------------------------------------------------

/// Petite « bouteille » colorée avec les initiales du produit.
class ProductMark extends StatelessWidget {
  final Product product;
  final bool large;
  const ProductMark(this.product, {super.key, this.large = false});

  @override
  Widget build(BuildContext context) {
    final w = large ? 65.0 : 52.0, h = large ? 82.0 : 58.0;
    final box = Container(
      width: w, height: h,
      decoration: BoxDecoration(
        color: product.color,
        borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(9), topRight: Radius.circular(9),
            bottomLeft: Radius.circular(15), bottomRight: Radius.circular(15)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(alignment: Alignment.center, children: [
        Positioned(left: 0, right: 0, bottom: 0, child: Container(height: 8, color: Colors.black.withOpacity(0.08))),
        Positioned(
          top: 9,
          child: Container(
              width: w * 0.7, height: 5,
              decoration: BoxDecoration(color: Colors.white.withOpacity(0.65), borderRadius: BorderRadius.circular(5))),
        ),
        Text(product.initials,
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: large ? 16 : 13)),
      ]),
    );
    return large ? Transform.rotate(angle: 4 * math.pi / 180, child: box) : box;
  }
}

// ---------------------------------------------------------------------------
// Boutons
// ---------------------------------------------------------------------------

class _BtnContent extends StatelessWidget {
  final String text;
  final List<String>? leading, trailing;
  final Color color;
  const _BtnContent(this.text, this.leading, this.trailing, this.color);

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
        if (leading != null) ...[AppIcon(leading!, size: 20, color: color), const SizedBox(width: 9)],
        Flexible(child: Text(text, style: Txt.labelLarge.copyWith(color: color), textAlign: TextAlign.center)),
        if (trailing != null) ...[const SizedBox(width: 9), AppIcon(trailing!, size: 20, color: color)],
      ]);
}

class PrimaryButton extends StatelessWidget {
  final String text;
  final VoidCallback? onPressed;
  final bool enabled;
  final List<String>? leadingIcon, trailingIcon;
  final Color container, content;
  final EdgeInsets margin;
  const PrimaryButton(this.text, this.onPressed,
      {super.key, this.enabled = true, this.leadingIcon, this.trailingIcon, this.container = green,
      this.content = Colors.white, this.margin = EdgeInsets.zero});

  @override
  Widget build(BuildContext context) {
    final on = enabled && onPressed != null;
    return Padding(
      padding: margin,
      child: SizedBox(
        width: double.infinity,
        child: ElevatedButton(
          onPressed: on ? onPressed : null,
          style: ElevatedButton.styleFrom(
            backgroundColor: on ? container : container.withOpacity(0.45),
            foregroundColor: content,
            disabledBackgroundColor: container.withOpacity(0.45),
            elevation: 0, minimumSize: const Size.fromHeight(52),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
          ),
          child: _BtnContent(text, leadingIcon, trailingIcon, on ? content : content.withOpacity(0.8)),
        ),
      ),
    );
  }
}

class SecondaryButton extends StatelessWidget {
  final String text;
  final VoidCallback onPressed;
  final List<String>? leadingIcon;
  final bool onDark;
  final EdgeInsets margin;
  const SecondaryButton(this.text, this.onPressed,
      {super.key, this.leadingIcon, this.onDark = false, this.margin = EdgeInsets.zero});

  @override
  Widget build(BuildContext context) {
    final fg = onDark ? Colors.white : ink;
    return Padding(
      padding: margin,
      child: SizedBox(
        width: double.infinity,
        child: ElevatedButton(
          onPressed: onPressed,
          style: ElevatedButton.styleFrom(
            backgroundColor: onDark ? Colors.white.withOpacity(0.09) : Colors.white,
            foregroundColor: fg, elevation: 0, minimumSize: const Size.fromHeight(52),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            side: BorderSide(color: onDark ? Colors.white.withOpacity(0.22) : line),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
          ),
          child: _BtnContent(text, leadingIcon, null, fg),
        ),
      ),
    );
  }
}

class GreenTextButton extends StatelessWidget {
  final String text;
  final VoidCallback onPressed;
  final Color color;
  const GreenTextButton(this.text, this.onPressed, {super.key, this.color = green});

  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: onPressed,
        child: Text(text, style: Txt.labelLarge.copyWith(fontSize: 13, color: color)),
      );
}

// ---------------------------------------------------------------------------
// Petits éléments communs
// ---------------------------------------------------------------------------

/// Petit titre en majuscules espacées (« COMMENT ÇA MARCHE ? »).
class SectionLabel extends StatelessWidget {
  final String text;
  final Color color;
  const SectionLabel(this.text, {super.key, this.color = const Color(0xFF88928E)});
  @override
  Widget build(BuildContext context) => Text(text.toUpperCase(), style: Txt.labelSmall.copyWith(color: color));
}

class AppDivider extends StatelessWidget {
  const AppDivider({super.key});
  @override
  Widget build(BuildContext context) => const Divider(height: 1, thickness: 1, color: line);
}

/// Message bref en bas d'écran (équivalent de la pastille « toast »).
class ToastPill extends StatefulWidget {
  final String message;
  const ToastPill(this.message, {super.key});
  @override
  State<ToastPill> createState() => _ToastPillState();
}

class _ToastPillState extends State<ToastPill> {
  String _last = '';

  @override
  Widget build(BuildContext context) {
    if (widget.message.isNotEmpty) _last = widget.message;
    final visible = widget.message.isNotEmpty;
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0, duration: const Duration(milliseconds: 200),
        child: AnimatedSlide(
          offset: visible ? Offset.zero : const Offset(0, 0.5), duration: const Duration(milliseconds: 200),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            decoration: BoxDecoration(color: ink, borderRadius: BorderRadius.circular(99)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const AppIcon(AppIcons.check, size: 18, color: Colors.white),
              const SizedBox(width: 8),
              Flexible(child: Text(_last, style: Txt.labelMedium.copyWith(color: Colors.white))),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Bandeau flottant « Votre panier · total · Voir ».
class CartDock extends StatelessWidget {
  final int count, total;
  final VoidCallback onTap;
  const CartDock({super.key, required this.count, required this.total, required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        color: greenDark, elevation: 8, borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18), onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 62),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(children: [
                Container(
                  width: 43, height: 43,
                  decoration: BoxDecoration(color: Colors.white.withOpacity(0.12), borderRadius: BorderRadius.circular(13)),
                  child: Stack(alignment: Alignment.center, children: [
                    const AppIcon(AppIcons.bag, size: 22, color: Colors.white),
                    Positioned(
                      right: 0, top: 0,
                      child: Container(
                        width: 18, height: 18, alignment: Alignment.center,
                        decoration: const BoxDecoration(color: lime, shape: BoxShape.circle),
                        child: Text('$count', style: const TextStyle(color: green, fontSize: 10, fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ]),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Votre panier', style: Txt.bodySmall.copyWith(color: const Color(0xFFA4C2BA))),
                    Text(total.toFcfa(), style: Txt.titleSmall.copyWith(color: Colors.white)),
                  ]),
                ),
                Text('Voir', style: Txt.labelMedium.copyWith(color: Colors.white)),
                const AppIcon(AppIcons.chevron, size: 20, color: Colors.white),
              ]),
            ),
          ),
        ),
      );
}

/// Carte blanche à bord fin (ligne, formulaire…).
class OutlinedBox extends StatelessWidget {
  final Widget child;
  final double corner;
  final Color container, border;
  final EdgeInsets padding;
  const OutlinedBox({super.key, required this.child, this.corner = 16, this.container = Colors.white,
      this.border = line, this.padding = EdgeInsets.zero});

  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(color: container, borderRadius: BorderRadius.circular(corner), border: Border.all(color: border)),
        child: child,
      );
}

/// Champ de formulaire avec son libellé.
class LabeledField extends StatelessWidget {
  final String label, placeholder;
  final TextEditingController controller;
  final ValueChanged<String>? onChanged;
  final TextInputType keyboardType;
  final Color container;
  final List<TextInputFormatter>? inputFormatters;
  const LabeledField(this.label, this.controller, this.placeholder,
      {super.key, this.onChanged, this.keyboardType = TextInputType.text, this.container = Colors.white, this.inputFormatters});

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: Txt.labelMedium.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        TextField(
          controller: controller, onChanged: onChanged, keyboardType: keyboardType, style: Txt.bodyMedium,
          inputFormatters: inputFormatters,
          decoration: InputDecoration(
            hintText: placeholder, hintStyle: Txt.bodyMedium.copyWith(color: muted.withOpacity(0.7)),
            filled: true, fillColor: container, isDense: false,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: line)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: green, width: 1.5)),
          ),
        ),
      ]);
}

/// Pastille de couleur ronde pour une icône sur fond doux.
class SoftIconBox extends StatelessWidget {
  final List<String> icon;
  final double size, iconSize, radius;
  final Color bg, fg;
  const SoftIconBox(this.icon, {super.key, this.size = 40, this.iconSize = 22, this.radius = 12,
      this.bg = const Color(0xFFE9EFE2), this.fg = green});

  @override
  Widget build(BuildContext context) => Container(
        width: size, height: size, alignment: Alignment.center,
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(radius)),
        child: AppIcon(icon, size: iconSize, color: fg),
      );
}
