import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app/caisse_controller.dart';
import '../app/ui_models.dart';
import 'screens/add_product_screen.dart';
import 'screens/admin_screen.dart';
import 'screens/cart_screen.dart';
import 'screens/cashier_screen.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'screens/payment_screens.dart';
import 'screens/scan_screen.dart';
import 'screens/search_screen.dart';

/// Noms des routes de l'espace Commerciale.
class Routes {
  static const home = 'home';
  static const scan = 'scan';
  static const search = 'search';
  static const cart = 'cart';
  static const payment = 'payment';
  static const waiting = 'waiting';
  static const receipt = 'receipt';
}

/// Point d'entrée de l'interface.
///  - pas connecté  -> écran de connexion
///  - Caissier      -> espace Caissier
///  - Gérant / Boss -> espace d'administration
///  - Commerciale   -> parcours de vente (Navigator imbriqué)
class CaisseApp extends StatelessWidget {
  const CaisseApp({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<CaisseController>();
    final Widget body;
    if (vm.authenticatedRole == null) {
      body = const LoginScreen();
    } else if (vm.workspaceRole == UiRole.cashier) {
      body = const CashierScreen();
    } else if (vm.workspaceRole == UiRole.manager || vm.workspaceRole == UiRole.boss) {
      body = const AdminScreen();
    } else {
      body = const SalesNavigator();
    }

    return Stack(children: [
      Positioned.fill(child: body),
      // « Ajouter un produit » : ouvert par n'importe quel rôle, par-dessus l'espace en cours
      if (vm.authenticatedRole != null && vm.addProductOpen)
        Positioned.fill(
          child: PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) vm.closeAddProduct();
            },
            child: AddProductScreen(onBack: vm.closeAddProduct),
          ),
        ),
    ]);
  }
}

class SalesNavigator extends StatelessWidget {
  const SalesNavigator({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.read<CaisseController>();

    void backToHome(BuildContext c) =>
        Navigator.of(c).pushNamedAndRemoveUntil(Routes.home, (r) => false);

    void finishSale(BuildContext c) {
      vm.clearCart();
      backToHome(c);
    }

    return Navigator(
      initialRoute: Routes.home,
      onGenerateRoute: (settings) {
        Widget build(BuildContext c) {
          switch (settings.name) {
            case Routes.scan:
              return ScanScreen(
                onBack: () => Navigator.of(c).pop(),
                onSearch: () => Navigator.of(c).pushNamed(Routes.search),
                onPay: () {
                  if (vm.count > 0) {
                    Navigator.of(c).pushNamed(Routes.payment);
                  } else {
                    vm.showToast('Votre panier est vide');
                  }
                },
              );
            case Routes.search:
              return SearchScreen(
                onBack: () => Navigator.of(c).pop(),
                onCart: () => Navigator.of(c).pushNamed(Routes.cart),
              );
            case Routes.cart:
              return CartScreen(
                onBack: () => Navigator.of(c).pop(),
                onPay: () => Navigator.of(c).pushNamed(Routes.payment),
              );
            case Routes.payment:
              return PaymentScreen(
                onBack: () => Navigator.of(c).pop(),
                // Mobile Money (ou espèces à faire valider par le caissier) : on crée la demande puis on attend
                onRequestValidation: () => vm.requestSelectedPaymentValidation((ok) {
                  if (ok && c.mounted) Navigator.of(c).pushNamed(Routes.waiting);
                }),
                // Espèces validées tout de suite : reçu
                onValidated: () => Navigator.of(c).pushNamed(Routes.receipt),
              );
            case Routes.waiting:
              // Pendant l'attente, « retour » ramène à l'accueil (la vente reste suivie depuis l'accueil).
              return PopScope(
                canPop: false,
                onPopInvokedWithResult: (didPop, _) {
                  if (!didPop) backToHome(c);
                },
                child: WaitingScreen(onValidated: () => Navigator.of(c).pushNamed(Routes.receipt)),
              );
            case Routes.receipt:
              return PopScope(
                canPop: false,
                onPopInvokedWithResult: (didPop, _) {
                  if (!didPop) finishSale(c);
                },
                child: ReceiptScreen(onFinish: () => finishSale(c)),
              );
            case Routes.home:
            default:
              return HomeScreen(
                onScan: () => Navigator.of(c).pushNamed(Routes.scan),
                onSearch: () => Navigator.of(c).pushNamed(Routes.search),
                onCart: () => Navigator.of(c).pushNamed(Routes.cart),
                onWaiting: () => Navigator.of(c).pushNamed(Routes.waiting),
              );
          }
        }

        return MaterialPageRoute(settings: settings, builder: build);
      },
    );
  }
}
