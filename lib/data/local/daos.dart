import 'package:sqflite/sqflite.dart';

import 'entities.dart';

/// Accès aux tables locales (équivalent des DAO Room). Chaque DAO travaille sur un
/// [DatabaseExecutor] : soit la base, soit la transaction en cours (voir LocalDb.withTransaction).
Future<List<T>> _list<T>(DatabaseExecutor e, String sql, List<Object?> args, T Function(DbRow) f) async =>
    (await e.rawQuery(sql, args)).map(f).toList();

Future<T?> _one<T>(DatabaseExecutor e, String sql, List<Object?> args, T Function(DbRow) f) async {
  final r = await e.rawQuery(sql, args);
  return r.isEmpty ? null : f(r.first);
}

Future<void> _upsert(DatabaseExecutor e, String table, DbRow m) =>
    e.insert(table, m, conflictAlgorithm: ConflictAlgorithm.replace);

Future<void> _upsertAll(DatabaseExecutor e, String table, Iterable<DbRow> rows) async {
  final b = e.batch();
  for (final m in rows) {
    b.insert(table, m, conflictAlgorithm: ConflictAlgorithm.replace);
  }
  await b.commit(noResult: true);
}

class UtilisateurDao {
  final DatabaseExecutor e;
  UtilisateurDao(this.e);
  Future<List<UtilisateurEntity>> tous() => _list(e, 'SELECT * FROM utilisateurs ORDER BY nom', [], UtilisateurEntity.fromMap);
  Future<UtilisateurEntity?> parUuid(String uuid) =>
      _one(e, 'SELECT * FROM utilisateurs WHERE uuid = ?', [uuid], UtilisateurEntity.fromMap);
  Future<UtilisateurEntity?> parServerId(int id) =>
      _one(e, 'SELECT * FROM utilisateurs WHERE serverId = ? LIMIT 1', [id], UtilisateurEntity.fromMap);
  Future<void> upsertAll(List<UtilisateurEntity> l) => _upsertAll(e, 'utilisateurs', l.map((x) => x.toMap()));
}

class ProduitDao {
  final DatabaseExecutor e;
  ProduitDao(this.e);

  /// Produits vendables : actifs ET confirmés.
  Future<List<ProduitEntity>> vendables() => _list(e,
      "SELECT * FROM produits WHERE actif = 1 AND statutValidation = 'valide' ORDER BY nom", [], ProduitEntity.fromMap);

  /// Produits ajoutés mais pas encore confirmés par le gérant / le boss.
  Future<List<ProduitEntity>> enAttente() => _list(e,
      "SELECT * FROM produits WHERE statutValidation = 'en_attente' ORDER BY updatedAt DESC", [], ProduitEntity.fromMap);

  /// Produits vendables dont le stock est au niveau du seuil d'alerte ou en dessous (les plus bas d'abord).
  Future<List<ProduitEntity>> alertes() => _list(e,
      "SELECT * FROM produits WHERE actif = 1 AND statutValidation = 'valide' AND quantiteStock <= seuilAlerte ORDER BY quantiteStock, nom",
      [], ProduitEntity.fromMap);

  Future<List<ProduitEntity>> tous() => _list(e, 'SELECT * FROM produits ORDER BY nom', [], ProduitEntity.fromMap);
  Future<ProduitEntity?> parUuid(String uuid) => _one(e, 'SELECT * FROM produits WHERE uuid = ?', [uuid], ProduitEntity.fromMap);
  Future<ProduitEntity?> parCodeBarre(String code) =>
      _one(e, 'SELECT * FROM produits WHERE codeBarre = ? LIMIT 1', [code], ProduitEntity.fromMap);
  Future<void> upsert(ProduitEntity p) => _upsert(e, 'produits', p.toMap());
  Future<void> upsertAll(List<ProduitEntity> l) => _upsertAll(e, 'produits', l.map((x) => x.toMap()));

  /// Le stock bouge sans toucher au drapeau synced : c'est le serveur qui fait foi après envoi.
  Future<void> majStock(String uuid, int q) => e.rawUpdate('UPDATE produits SET quantiteStock = ? WHERE uuid = ?', [q, uuid]);

  Future<List<String>> uuidsNonSynchro() =>
      _list(e, 'SELECT uuid FROM produits WHERE synced = 0', [], (m) => m['uuid'] as String);
  Future<void> marquer(String uuid, int opId) => e.rawUpdate(
      'UPDATE produits SET synced = 1 WHERE uuid = ? AND NOT EXISTS (SELECT 1 FROM outbox WHERE rowUuid = ? AND id != ?)',
      [uuid, uuid, opId]);
}

class NumeroReceptionDao {
  final DatabaseExecutor e;
  NumeroReceptionDao(this.e);
  Future<List<NumeroReceptionEntity>> tous() =>
      _list(e, 'SELECT * FROM numeros_reception ORDER BY operateur, numero', [], NumeroReceptionEntity.fromMap);
  Future<NumeroReceptionEntity?> parUuid(String uuid) =>
      _one(e, 'SELECT * FROM numeros_reception WHERE uuid = ?', [uuid], NumeroReceptionEntity.fromMap);
  Future<void> upsert(NumeroReceptionEntity n) => _upsert(e, 'numeros_reception', n.toMap());
  Future<void> upsertAll(List<NumeroReceptionEntity> l) => _upsertAll(e, 'numeros_reception', l.map((x) => x.toMap()));
  Future<void> supprimer(String uuid) => e.rawDelete('DELETE FROM numeros_reception WHERE uuid = ?', [uuid]);
}

class CommandeDao {
  final DatabaseExecutor e;
  CommandeDao(this.e);
  Future<List<CommandeEntity>> toutes() =>
      _list(e, 'SELECT * FROM commandes ORDER BY dateCommande DESC', [], CommandeEntity.fromMap);
  Future<List<CommandeEntity>> parStatut(String statut) => _list(
      e, 'SELECT * FROM commandes WHERE statut = ? ORDER BY dateCommande DESC', [statut], CommandeEntity.fromMap);
  Future<CommandeEntity?> parUuid(String uuid) => _one(e, 'SELECT * FROM commandes WHERE uuid = ?', [uuid], CommandeEntity.fromMap);
  Future<void> upsert(CommandeEntity c) => _upsert(e, 'commandes', c.toMap());
  Future<void> upsertAll(List<CommandeEntity> l) => _upsertAll(e, 'commandes', l.map((x) => x.toMap()));

  Future<List<String>> uuidsNonSynchro() =>
      _list(e, 'SELECT uuid FROM commandes WHERE synced = 0', [], (m) => m['uuid'] as String);
  Future<void> marquer(String uuid, int opId) => e.rawUpdate(
      'UPDATE commandes SET synced = 1 WHERE uuid = ? AND NOT EXISTS (SELECT 1 FROM outbox WHERE rowUuid = ? AND id != ?)',
      [uuid, uuid, opId]);

  Future<List<LigneCommandeEntity>> lignes(String commandeUuid) => _list(
      e, 'SELECT * FROM lignes_commande WHERE commandeUuid = ?', [commandeUuid], LigneCommandeEntity.fromMap);
  Future<void> upsertLignes(List<LigneCommandeEntity> l) => _upsertAll(e, 'lignes_commande', l.map((x) => x.toMap()));
  Future<void> supprimerLignes(List<String> uuids) async {
    if (uuids.isEmpty) return;
    final marks = List.filled(uuids.length, '?').join(',');
    await e.rawDelete('DELETE FROM lignes_commande WHERE commandeUuid IN ($marks)', uuids);
  }
}

class PaiementDao {
  final DatabaseExecutor e;
  PaiementDao(this.e);
  Future<List<PaiementEntity>> tous() =>
      _list(e, 'SELECT * FROM paiements ORDER BY datePaiement DESC', [], PaiementEntity.fromMap);
  Future<List<PaiementEntity>> parCommande(String commandeUuid) => _list(
      e, 'SELECT * FROM paiements WHERE commandeUuid = ? ORDER BY datePaiement', [commandeUuid], PaiementEntity.fromMap);
  Future<List<PaiementEntity>> parStatut(String statut) => _list(
      e, 'SELECT * FROM paiements WHERE statut = ? ORDER BY datePaiement DESC', [statut], PaiementEntity.fromMap);
  Future<List<PaiementEntity>> especesARemettre() => _list(e,
      "SELECT * FROM paiements WHERE type = 'especes' AND statut = 'valide' AND dateRemiseCaisse IS NULL ORDER BY dateValidation",
      [], PaiementEntity.fromMap);
  Future<PaiementEntity?> parUuid(String uuid) => _one(e, 'SELECT * FROM paiements WHERE uuid = ?', [uuid], PaiementEntity.fromMap);
  Future<List<PaiementEntity>> valides(String commandeUuid) => _list(
      e, "SELECT * FROM paiements WHERE commandeUuid = ? AND statut = 'valide'", [commandeUuid], PaiementEntity.fromMap);
  Future<void> upsert(PaiementEntity p) => _upsert(e, 'paiements', p.toMap());
  Future<void> upsertAll(List<PaiementEntity> l) => _upsertAll(e, 'paiements', l.map((x) => x.toMap()));

  /// Cascade de l'annulation d'une commande (le serveur fait la même chose).
  Future<void> rejeterEnAttente(String commandeUuid, String par, int t) => e.rawUpdate(
      "UPDATE paiements SET statut = 'rejete', dateValidation = ?, valideParUuid = ? WHERE commandeUuid = ? AND statut = 'en_attente'",
      [t, par, commandeUuid]);

  Future<List<String>> uuidsNonSynchro() =>
      _list(e, 'SELECT uuid FROM paiements WHERE synced = 0', [], (m) => m['uuid'] as String);
  Future<void> marquer(String uuid, int opId) => e.rawUpdate(
      'UPDATE paiements SET synced = 1 WHERE uuid = ? AND NOT EXISTS (SELECT 1 FROM outbox WHERE rowUuid = ? AND id != ?)',
      [uuid, uuid, opId]);
}

class MessageTransfertDao {
  final DatabaseExecutor e;
  MessageTransfertDao(this.e);
  Future<List<MessageTransfertEntity>> tous() =>
      _list(e, 'SELECT * FROM messages_transfert ORDER BY dateReception DESC', [], MessageTransfertEntity.fromMap);
  Future<List<MessageTransfertEntity>> parStatut(String statut) => _list(e,
      'SELECT * FROM messages_transfert WHERE statutRapprochement = ? ORDER BY dateReception DESC', [statut],
      MessageTransfertEntity.fromMap);
  Future<MessageTransfertEntity?> parUuid(String uuid) =>
      _one(e, 'SELECT * FROM messages_transfert WHERE uuid = ?', [uuid], MessageTransfertEntity.fromMap);
  Future<MessageTransfertEntity?> parOperateurEtReference(String operateur, String reference) => _one(e,
      'SELECT * FROM messages_transfert WHERE operateur = ? AND referenceTransaction = ? LIMIT 1',
      [operateur, reference], MessageTransfertEntity.fromMap);

  /// Messages non rapprochés, de cette référence, pas encore liés à un paiement.
  Future<List<MessageTransfertEntity>> candidats(String reference) => _list(e,
      "SELECT m.* FROM messages_transfert m WHERE m.referenceTransaction = ? AND m.statutRapprochement = 'non_rapproche' "
      'AND NOT EXISTS (SELECT 1 FROM paiements p WHERE p.messageUuid = m.uuid)',
      [reference], MessageTransfertEntity.fromMap);

  Future<void> upsert(MessageTransfertEntity m) => _upsert(e, 'messages_transfert', m.toMap());
  Future<void> upsertAll(List<MessageTransfertEntity> l) => _upsertAll(e, 'messages_transfert', l.map((x) => x.toMap()));

  /// Même SMS déjà connu du serveur sous un autre uuid : on ne garde que la version du serveur.
  Future<void> supprimerDoublonsLocaux(String operateur, String reference, String uuid) => e.rawDelete(
      'DELETE FROM messages_transfert WHERE operateur = ? AND referenceTransaction = ? AND uuid != ? AND serverId IS NULL',
      [operateur, reference, uuid]);
}

class MouvementStockDao {
  final DatabaseExecutor e;
  MouvementStockDao(this.e);
  Future<List<MouvementStockEntity>> tous() =>
      _list(e, 'SELECT * FROM mouvements_stock ORDER BY dateAction DESC', [], MouvementStockEntity.fromMap);
  Future<List<MouvementStockEntity>> parStatut(String statut) => _list(e,
      'SELECT * FROM mouvements_stock WHERE statut = ? ORDER BY dateAction DESC', [statut], MouvementStockEntity.fromMap);
  Future<List<MouvementStockEntity>> parProduit(String produitUuid) => _list(e,
      'SELECT * FROM mouvements_stock WHERE produitUuid = ? ORDER BY dateAction DESC', [produitUuid],
      MouvementStockEntity.fromMap);
  Future<MouvementStockEntity?> parUuid(String uuid) =>
      _one(e, 'SELECT * FROM mouvements_stock WHERE uuid = ?', [uuid], MouvementStockEntity.fromMap);
  Future<void> upsert(MouvementStockEntity m) => _upsert(e, 'mouvements_stock', m.toMap());
  Future<void> upsertAll(List<MouvementStockEntity> l) => _upsertAll(e, 'mouvements_stock', l.map((x) => x.toMap()));
  Future<List<String>> uuidsNonSynchro() =>
      _list(e, 'SELECT uuid FROM mouvements_stock WHERE synced = 0', [], (m) => m['uuid'] as String);
  Future<void> marquer(String uuid, int opId) => e.rawUpdate(
      'UPDATE mouvements_stock SET synced = 1 WHERE uuid = ? AND NOT EXISTS (SELECT 1 FROM outbox WHERE rowUuid = ? AND id != ?)',
      [uuid, uuid, opId]);
}

class SortieCaisseDao {
  final DatabaseExecutor e;
  SortieCaisseDao(this.e);
  Future<List<SortieCaisseEntity>> toutes() =>
      _list(e, 'SELECT * FROM sorties_caisse ORDER BY dateSortie DESC', [], SortieCaisseEntity.fromMap);
  Future<List<SortieCaisseEntity>> parStatut(String statut) => _list(e,
      'SELECT * FROM sorties_caisse WHERE statut = ? ORDER BY dateSortie DESC', [statut], SortieCaisseEntity.fromMap);
  Future<SortieCaisseEntity?> parUuid(String uuid) =>
      _one(e, 'SELECT * FROM sorties_caisse WHERE uuid = ?', [uuid], SortieCaisseEntity.fromMap);
  Future<void> upsert(SortieCaisseEntity s) => _upsert(e, 'sorties_caisse', s.toMap());
  Future<void> upsertAll(List<SortieCaisseEntity> l) => _upsertAll(e, 'sorties_caisse', l.map((x) => x.toMap()));
  Future<List<String>> uuidsNonSynchro() =>
      _list(e, 'SELECT uuid FROM sorties_caisse WHERE synced = 0', [], (m) => m['uuid'] as String);
  Future<void> marquer(String uuid, int opId) => e.rawUpdate(
      'UPDATE sorties_caisse SET synced = 1 WHERE uuid = ? AND NOT EXISTS (SELECT 1 FROM outbox WHERE rowUuid = ? AND id != ?)',
      [uuid, uuid, opId]);
}

class OutboxDao {
  final DatabaseExecutor e;
  OutboxDao(this.e);
  Future<void> ajouter(OutboxEntity o) => _upsert(e, 'outbox', o.toMap());
  Future<List<OutboxEntity>> suivants(int n) =>
      _list(e, 'SELECT * FROM outbox WHERE bloque = 0 ORDER BY id ASC LIMIT ?', [n], OutboxEntity.fromMap);
  Future<OutboxEntity?> parId(int id) => _one(e, 'SELECT * FROM outbox WHERE id = ?', [id], OutboxEntity.fromMap);
  Future<void> retirer(int id) => e.rawDelete('DELETE FROM outbox WHERE id = ?', [id]);
  Future<void> echec(int id) => e.rawUpdate('UPDATE outbox SET attempts = attempts + 1 WHERE id = ?', [id]);
  Future<void> bloquer(int id, String erreur) =>
      e.rawUpdate('UPDATE outbox SET bloque = 1, erreur = ? WHERE id = ?', [erreur, id]);
  Future<void> debloquer(int id) =>
      e.rawUpdate('UPDATE outbox SET bloque = 0, erreur = NULL, attempts = 0 WHERE id = ?', [id]);
  Future<int> nombre() async =>
      Sqflite.firstIntValue(await e.rawQuery('SELECT COUNT(*) FROM outbox WHERE bloque = 0')) ?? 0;
  Future<List<OutboxEntity>> bloques() =>
      _list(e, 'SELECT * FROM outbox WHERE bloque = 1 ORDER BY id', [], OutboxEntity.fromMap);
}

class CompteLocalDao {
  final DatabaseExecutor e;
  CompteLocalDao(this.e);
  Future<CompteLocalEntity?> parIdentifiant(String identifiant) =>
      _one(e, 'SELECT * FROM comptes_locaux WHERE identifiant = ?', [identifiant], CompteLocalEntity.fromMap);
  Future<void> upsert(CompteLocalEntity c) => _upsert(e, 'comptes_locaux', c.toMap());

  /// Pour le mode test hors-ligne : un compte actif de ce rôle, parmi les utilisateurs déjà téléchargés.
  Future<UtilisateurEntity?> premierUtilisateurActif(String role) => _one(e,
      "SELECT * FROM utilisateurs WHERE role = ? AND statut = 'actif' ORDER BY nom LIMIT 1", [role],
      UtilisateurEntity.fromMap);
}

/// Tous les DAO, liés au même exécuteur (base ou transaction).
class Daos {
  final DatabaseExecutor e;
  Daos(this.e);
  late final utilisateurs = UtilisateurDao(e);
  late final produits = ProduitDao(e);
  late final numeros = NumeroReceptionDao(e);
  late final commandes = CommandeDao(e);
  late final paiements = PaiementDao(e);
  late final messages = MessageTransfertDao(e);
  late final mouvements = MouvementStockDao(e);
  late final sorties = SortieCaisseDao(e);
  late final outbox = OutboxDao(e);
  late final comptes = CompteLocalDao(e);
}
