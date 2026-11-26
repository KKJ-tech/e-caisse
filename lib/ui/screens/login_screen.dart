import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../app/caisse_controller.dart';
import '../app_icons.dart';
import '../components.dart';
import '../theme.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _id = TextEditingController();
  final _pin = TextEditingController();

  @override
  void dispose() {
    _id.dispose();
    _pin.dispose();
    super.dispose();
  }

  InputDecoration _deco(String hint) => InputDecoration(
        hintText: hint, hintStyle: Txt.bodyLarge.copyWith(color: muted.withOpacity(0.7)),
        filled: true, fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: const BorderSide(color: line)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: const BorderSide(color: green, width: 1.5)),
      );

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<CaisseController>();
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: cream,
        body: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            // ----- En-tête sombre -----
            Container(
              width: double.infinity,
              padding: EdgeInsets.fromLTRB(24, topInset(context) + 30, 24, 28),
              decoration: const BoxDecoration(
                color: greenDark,
                borderRadius: BorderRadius.only(bottomLeft: Radius.circular(32), bottomRight: Radius.circular(32)),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Transform.rotate(
                  angle: -3 * math.pi / 180,
                  child: Container(
                    width: 52, height: 52, alignment: Alignment.center,
                    decoration: BoxDecoration(color: lime, borderRadius: BorderRadius.circular(16)),
                    child: const AppIcon(AppIcons.scan, size: 27, color: green),
                  ),
                ),
                const SizedBox(height: 28),
                Text('SYSTÈME DE CAISSE', style: Txt.labelSmall.copyWith(color: lime)),
                const SizedBox(height: 7),
                Text('Connexion à votre espace', style: Txt.displayMedium.copyWith(color: Colors.white)),
                const SizedBox(height: 10),
                Text('Saisissez vos identifiants pour accéder à votre espace de travail.',
                    style: Txt.bodyMedium.copyWith(color: const Color(0xFFAFC3BD))),
              ]),
            ),
            // ----- Formulaire -----
            Padding(
              padding: EdgeInsets.fromLTRB(20, 23, 20, 30 + bottomInset(context)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('IDENTIFIANT', style: Txt.labelSmall.copyWith(color: green)),
                const SizedBox(height: 7),
                TextField(
                  controller: _id, maxLength: 50, style: Txt.bodyLarge, autocorrect: false,
                  textInputAction: TextInputAction.next,
                  decoration: _deco('Saisissez votre identifiant').copyWith(counterText: ''),
                ),
                const SizedBox(height: 16),
                Text('CODE D’ACCÈS', style: Txt.labelSmall.copyWith(color: green)),
                const SizedBox(height: 7),
                TextField(
                  controller: _pin, maxLength: 32, obscureText: true, style: Txt.bodyLarge,
                  onSubmitted: (_) => vm.login(_id.text, _pin.text),
                  decoration: _deco('Saisissez votre code').copyWith(counterText: ''),
                ),
                PrimaryButton(
                  vm.loginLoading ? 'Connexion en cours…' : 'Se connecter',
                  () => vm.login(_id.text, _pin.text),
                  enabled: !vm.loginLoading, trailingIcon: AppIcons.chevron,
                  margin: const EdgeInsets.only(top: 16),
                ),
                if (vm.loginError.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: SizedBox(
                      width: double.infinity,
                      child: Text(vm.loginError,
                          style: Txt.bodySmall.copyWith(color: const Color(0xFFB3261E)), textAlign: TextAlign.center),
                    ),
                  ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
