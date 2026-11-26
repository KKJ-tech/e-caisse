import 'package:flutter/material.dart';

import '../../data/gestion_db.dart';
import '../components.dart';
import '../theme.dart';

class _DbResult {
  final bool ok;
  final String title;
  final List<String> lines;
  const _DbResult(this.ok, this.title, this.lines);
}

/// Test réel :
///  1. lit la table utilisateurs de Neon et mesure le temps de réponse (connexion distante) ;
///  2. lance une synchronisation (envoi de la file d'attente puis téléchargement) ;
///  3. affiche l'état de la base locale du téléphone.
Future<_DbResult> _runDbTest() async {
  try {
    final start = DateTime.now();
    final users = await GestionDb.utilisateurs.lister(); // Neon (distant)
    final ms = DateTime.now().difference(start).inMilliseconds;

    final synchroOk = await GestionDb.synchroniserMaintenant(); // envoi + téléchargement

    final produitsLocaux = (await GestionDb.produits.tous()).length; // base du téléphone
    final enAttente = await GestionDb.sync.enAttente();
    final refuses = (await GestionDb.sync.bloques()).length;

    return _DbResult(true, 'Connexion réussie', [
      'Temps de réponse Neon : $ms ms',
      'Utilisateurs sur Neon : ${users.length}',
      'Produits sur le téléphone : $produitsLocaux',
      'Synchronisation : ${synchroOk ? 'terminée' : 'incomplète (sera réessayée automatiquement)'}',
      'Opérations à envoyer : $enAttente',
      'Opérations refusées par le serveur : $refuses',
    ]);
  } catch (e) {
    final msg = e.toString();
    final low = msg.toLowerCase();
    String? hint;
    if (msg.contains('non initialisée') || msg.contains('NEON_DATABASE_URL')) {
      hint = "L'URL de la base n'est pas fournie : lancez l'app avec --dart-define-from-file=env.json (voir README).";
    } else if (msg.contains('uuid') && msg.contains('does not exist')) {
      hint = "La colonne uuid est absente : exécutez migration_uuid.sql dans l'éditeur SQL de Neon.";
    } else if (msg.contains('does not exist')) {
      hint = "Les tables sont absentes : exécutez base_gestion_postgresql.sql dans l'éditeur SQL de Neon.";
    } else if (low.contains('authentication') || low.contains('password')) {
      hint = 'Identifiants refusés : vérifiez NEON_DATABASE_URL.';
    } else if (low.contains('timeout') || low.contains('resolve') || low.contains('lookup') || low.contains('socket')) {
      hint = "Problème réseau : vérifiez la connexion Internet de l'appareil.";
    }
    return _DbResult(false, 'Échec de la connexion', [msg.length > 300 ? msg.substring(0, 300) : msg, if (hint != null) hint]);
  }
}

class DatabaseTab extends StatefulWidget {
  const DatabaseTab({super.key});
  @override
  State<DatabaseTab> createState() => _DatabaseTabState();
}

class _DatabaseTabState extends State<DatabaseTab> {
  bool _running = false;
  _DbResult? _result;

  Future<void> _lancer() async {
    setState(() => _running = true);
    final r = await _runDbTest();
    if (mounted) setState(() { _result = r; _running = false; });
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('SUPERADMIN', style: Txt.labelSmall.copyWith(fontSize: 10, color: green)),
      Padding(padding: const EdgeInsets.only(top: 2), child: Text('Connexion à la base', style: Txt.headlineSmall)),
      Padding(
        padding: const EdgeInsets.only(top: 5),
        child: Text('Vérifie que l’application joint la base Neon, puis synchronise la base du téléphone avec elle.',
            style: Txt.bodySmall.copyWith(color: muted)),
      ),
      Container(
        margin: const EdgeInsets.only(top: 15), width: double.infinity, padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(17), border: Border.all(color: line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          PrimaryButton('Tester la connexion', _lancer, enabled: !_running),
          const SizedBox(height: 12),
          if (_running)
            Row(children: [
              const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: green, strokeWidth: 2)),
              const SizedBox(width: 10),
              Text('Test en cours…', style: Txt.bodySmall.copyWith(color: muted)),
            ])
          else if (r == null)
            Text('Aucun test lancé.', style: Txt.bodySmall.copyWith(color: muted))
          else
            Container(
              width: double.infinity, padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(color: r.ok ? const Color(0xFFEEF6E7) : const Color(0xFFFCEBEA), borderRadius: BorderRadius.circular(12)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${r.ok ? '✓ ' : '✕ '}${r.title}', style: Txt.titleSmall.copyWith(color: r.ok ? green : const Color(0xFFB3261E))),
                for (final l in r.lines) Padding(padding: const EdgeInsets.only(top: 4), child: Text(l, style: Txt.bodySmall)),
              ]),
            ),
        ]),
      ),
    ]);
  }
}
