import 'package:cryptography_flutter/cryptography_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'app/caisse_controller.dart';
import 'data/gestion_db.dart';
import 'ui/app.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterCryptography.enable(); // PBKDF2 natif (rapide) sur iOS / Android
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.dark);

  Object? erreurInit;
  try {
    await GestionDb.init(); // base locale + synchro Neon (équivalent de MonApp.onCreate)
  } catch (e) {
    erreurInit = e;
  }
  runApp(erreurInit == null ? const CaisseRoot() : InitErrorApp(erreurInit.toString()));
}

class CaisseRoot extends StatelessWidget {
  const CaisseRoot({super.key});

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider(
        create: (_) => CaisseController(),
        child: MaterialApp(
          title: 'Caisse libre-service',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(),
          home: const CaisseApp(),
        ),
      );
}

/// Affichée si la configuration est incomplète (par exemple NEON_DATABASE_URL absente).
class InitErrorApp extends StatelessWidget {
  final String message;
  const InitErrorApp(this.message, {super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Text('Configuration manquante', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                Text(message, textAlign: TextAlign.center),
              ]),
            ),
          ),
        ),
      );
}
