import 'dart:async';

import '../../core/exceptions.dart';
import '../local/entities.dart';
import '../local/local_db.dart';
import 'remote_executor.dart';
import 'remote_pull.dart';

/// Moteur de synchronisation.
///  1. POUSSER : rejoue la file (outbox) sur Neon, dans l'ordre.
///  2. TIRER   : télécharge l'état du serveur dans la base locale.
///
/// - Pas de réseau / Neon en panne : la file est conservée et on réessaie (délai croissant).
/// - Refus du serveur (stock insuffisant, déjà traité...) : la commande est mise de côté (« conflit »)
///   sans bloquer les suivantes. Voir [bloques], [reessayer], [abandonner].
///
/// Différence avec Android : iOS n'autorise pas de tâche de fond fiable (WorkManager). La synchro
/// tourne donc tant que l'application est ouverte (minuteur + retour du réseau) et reprend à l'ouverture.
class SyncEngine {
  final LocalDb db;
  final Future<bool> Function() reseauDisponible;

  SyncEngine(this.db, this.reseauDisponible);

  static const _maxTentatives = 10;

  Future<void> _verrou = Future.value();
  Timer? _periodique, _reessai;
  int _delaiSec = 30;
  bool _planifie = false;

  /// Filet de sécurité : une passe toutes les 15 minutes tant que l'app est ouverte.
  void programmerPeriodique() {
    _periodique?.cancel();
    _periodique = Timer.periodic(const Duration(minutes: 15), (_) => declencher());
  }

  /// À appeler après chaque écriture locale. Non bloquant.
  void declencher() {
    if (_planifie) return;
    _planifie = true;
    unawaited(() async {
      try {
        _reessai?.cancel();
        final ok = await reseauDisponible() && await synchroniser();
        if (ok) {
          _delaiSec = 30;
        } else {
          _reessai = Timer(Duration(seconds: _delaiSec), declencher);
          _delaiSec = (_delaiSec * 2).clamp(30, 900).toInt();
        }
      } catch (_) {
        _reessai = Timer(Duration(seconds: _delaiSec), declencher);
      } finally {
        _planifie = false;
      }
    }());
  }

  /// Nombre d'opérations qui attendent d'être envoyées (pour un badge « à synchroniser »).
  Future<int> enAttente() => db.d.outbox.nombre();

  /// Opérations refusées par le serveur : à montrer à un gérant.
  Future<List<OutboxEntity>> bloques() => db.d.outbox.bloques();

  /// Remet une opération refusée dans la file (par exemple après avoir corrigé le stock côté serveur).
  Future<void> reessayer(int opId) async {
    await db.d.outbox.debloquer(opId);
    declencher();
  }

  /// Abandonne une opération refusée : la ligne locale reprend l'état du serveur à la prochaine synchro.
  Future<void> abandonner(int opId) async {
    final op = await db.d.outbox.parId(opId);
    if (op == null) return;
    await db.d.outbox.retirer(opId);
    await _marquerSynchro(op, -1);
    declencher();
  }

  /// Synchronisation immédiate (bouton « actualiser », première ouverture). Retourne true si tout est passé.
  Future<bool> synchroniser() async {
    final precedent = _verrou;
    final fin = Completer<void>();
    _verrou = fin.future;
    await precedent;
    try {
      if (!await _pousser()) return false;
      try {
        await RemotePull.tirer(db);
        return true;
      } catch (_) {
        return false;
      }
    } finally {
      fin.complete();
    }
  }

  // ---------------------------------------------------------------------------------------

  Future<bool> _pousser() async {
    final outbox = db.d.outbox;
    while (true) {
      final lot = await outbox.suivants(50);
      if (lot.isEmpty) return true;
      for (final op in lot) {
        try {
          await RemoteExecutor.executer(op);
          await _marquerSynchro(op, op.id);
          await outbox.retirer(op.id);
        } on ErrConnexion catch (e) {
          if (!await _poursuivreApresEchecTransitoire(op, e)) return false;
        } on GestionException catch (e) {
          await outbox.bloquer(op.id, e.message); // refus définitif : on passe à la suivante
        } catch (e) {
          if (!await _poursuivreApresEchecTransitoire(op, e)) return false;
        }
      }
    }
  }

  /// true = on continue avec l'opération suivante ; false = on s'arrête et on réessaiera plus tard.
  Future<bool> _poursuivreApresEchecTransitoire(OutboxEntity op, Object e) async {
    if (op.attempts + 1 >= _maxTentatives) {
      await db.d.outbox.bloquer(op.id, 'Échec répété : $e');
      return true;
    }
    await db.d.outbox.echec(op.id);
    return false;
  }

  /// Après un envoi réussi, la ligne n'est plus « en attente » (sauf s'il reste d'autres opérations pour elle).
  Future<void> _marquerSynchro(OutboxEntity op, int opId) async {
    final d = db.d;
    switch (op.tableName) {
      case 'produits': return d.produits.marquer(op.rowUuid, opId);
      case 'commandes': return d.commandes.marquer(op.rowUuid, opId);
      case 'paiements': return d.paiements.marquer(op.rowUuid, opId);
      case 'mouvements_stock': return d.mouvements.marquer(op.rowUuid, opId);
      case 'sorties_caisse': return d.sorties.marquer(op.rowUuid, opId);
    }
  }

  void dispose() {
    _periodique?.cancel();
    _reessai?.cancel();
  }
}
