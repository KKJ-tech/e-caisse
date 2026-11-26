import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/caisse_controller.dart';
import '../../app/ui_models.dart';
import '../app_icons.dart';
import '../components.dart';
import '../theme.dart';

class SearchScreen extends StatefulWidget {
  final VoidCallback onBack, onCart;
  const SearchScreen({super.key, required this.onBack, required this.onCart});
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<CaisseController>();
    final results = vm.products.where((p) => p.name.toLowerCase().contains(_query.toLowerCase())).toList();

    return Scaffold(
      backgroundColor: paper,
      body: Stack(children: [
        Column(children: [
          AppTopBar(title: 'Rechercher un produit', onBack: widget.onBack),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(
                autofocus: true, style: Txt.bodyLarge, onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  hintText: 'Nom du produit...', filled: true, fillColor: const Color(0xFFF3F1EA),
                  prefixIcon: const Padding(padding: EdgeInsets.all(14), child: AppIcon(AppIcons.search, size: 21, color: Color(0xFF82908A))),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(15), borderSide: BorderSide.none),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 2, top: 22, bottom: 11),
                child: SectionLabel('${results.length} produits disponibles'),
              ),
            ]),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 100),
              itemCount: results.length,
              separatorBuilder: (_, __) => const AppDivider(),
              itemBuilder: (context, i) {
                final p = results[i];
                return InkWell(
                  onTap: () => vm.addProduct(p),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 78),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(children: [
                      ProductMark(p),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(p.name, style: Txt.titleSmall),
                          const SizedBox(height: 3),
                          Text('${p.detail} • Stock : ${p.stock}', style: Txt.bodySmall.copyWith(color: muted)),
                        ]),
                      ),
                      const SizedBox(width: 12),
                      Text(p.price.toFcfa(), style: Txt.labelMedium.copyWith(color: green)),
                      const SizedBox(width: 12),
                      const SoftIconBox(AppIcons.plus, size: 28, iconSize: 18, radius: 8, bg: Color(0xFFE7F1DF)),
                    ]),
                  ),
                );
              },
            ),
          ),
        ]),
        Positioned(
          left: 0, right: 0, bottom: bottomInset(context) + 12,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ToastPill(vm.toast),
            const SizedBox(height: 8),
            if (vm.count > 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: CartDock(count: vm.count, total: vm.total, onTap: widget.onCart),
              ),
          ]),
        ),
      ]),
    );
  }
}
