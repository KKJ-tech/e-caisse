import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'daos.dart';
import 'entities.dart';

/// Base du téléphone (SQLite via sqflite) — équivalent de la base Room « gestion.db » (version 3).
class LocalDb {
  final Database raw;
  late final Daos d = Daos(raw);

  LocalDb._(this.raw);

  static LocalDb? _inst;

  static Future<LocalDb> open() async {
    if (_inst != null) return _inst!;
    final path = p.join(await getDatabasesPath(), 'gestion.db');
    final db = await openDatabase(path, version: 3, onCreate: _creer, onUpgrade: _migrer);
    return _inst = LocalDb._(db);
  }

  /// Transaction : tout ou rien. À utiliser pour l'écriture locale ET l'ajout dans l'outbox.
  Future<T> withTransaction<T>(Future<T> Function(Daos tx) body) => raw.transaction((txn) => body(Daos(txn)));

  /// Ajoute une commande dans la file d'attente. À appeler DANS la même transaction que l'écriture locale.
  Future<void> file(Daos tx, String table, String operation, String rowUuid, Map<String, Object?> commande) =>
      tx.outbox.ajouter(OutboxEntity(
        tableName: table, operation: operation, rowUuid: rowUuid, payload: jsonEncode(commande),
      ));

  static Future<void> _creer(Database db, int version) async {
    const t = [
      'CREATE TABLE utilisateurs (uuid TEXT NOT NULL PRIMARY KEY, serverId INTEGER, identifiant TEXT NOT NULL, '
          'nom TEXT NOT NULL, prenom TEXT NOT NULL, telephone TEXT NOT NULL, mail TEXT NOT NULL, '
          'role TEXT NOT NULL, statut TEXT NOT NULL)',
      'CREATE UNIQUE INDEX index_utilisateurs_identifiant ON utilisateurs (identifiant)',
      'CREATE TABLE produits (uuid TEXT NOT NULL PRIMARY KEY, serverId INTEGER, nom TEXT NOT NULL, prix TEXT NOT NULL, '
          'quantiteStock INTEGER NOT NULL, codeBarre TEXT NOT NULL, actif INTEGER NOT NULL, updatedAt INTEGER NOT NULL, '
          "synced INTEGER NOT NULL, seuilAlerte INTEGER NOT NULL DEFAULT 10, statutValidation TEXT NOT NULL DEFAULT 'valide')",
      'CREATE INDEX index_produits_codeBarre ON produits (codeBarre)',
      'CREATE TABLE numeros_reception (uuid TEXT NOT NULL PRIMARY KEY, serverId INTEGER, operateur TEXT NOT NULL, numero TEXT NOT NULL)',
      'CREATE TABLE commandes (uuid TEXT NOT NULL PRIMARY KEY, serverId INTEGER, dateCommande INTEGER NOT NULL, '
          'statut TEXT NOT NULL, numeroClientPayeur TEXT, justificationAnnulation TEXT, serveurUuid TEXT NOT NULL, '
          'updatedAt INTEGER NOT NULL, synced INTEGER NOT NULL)',
      'CREATE INDEX index_commandes_statut ON commandes (statut)',
      'CREATE INDEX index_commandes_serveurUuid ON commandes (serveurUuid)',
      'CREATE TABLE lignes_commande (commandeUuid TEXT NOT NULL, produitUuid TEXT NOT NULL, quantite INTEGER NOT NULL, '
          'prixUnitaire TEXT NOT NULL, PRIMARY KEY (commandeUuid, produitUuid))',
      'CREATE INDEX index_lignes_commande_produitUuid ON lignes_commande (produitUuid)',
      'CREATE TABLE paiements (uuid TEXT NOT NULL PRIMARY KEY, serverId INTEGER, type TEXT NOT NULL, montant TEXT NOT NULL, '
          'datePaiement INTEGER NOT NULL, statut TEXT NOT NULL, dateValidation INTEGER, referenceTransaction TEXT, '
          'numeroExpediteur TEXT, dateRemiseCaisse INTEGER, commandeUuid TEXT NOT NULL, genereParUuid TEXT NOT NULL, '
          'valideParUuid TEXT, recupereParUuid TEXT, messageUuid TEXT, updatedAt INTEGER NOT NULL, synced INTEGER NOT NULL)',
      'CREATE INDEX index_paiements_commandeUuid ON paiements (commandeUuid)',
      'CREATE INDEX index_paiements_statut ON paiements (statut)',
      'CREATE TABLE messages_transfert (uuid TEXT NOT NULL PRIMARY KEY, serverId INTEGER, operateur TEXT NOT NULL, '
          'montant TEXT NOT NULL, numeroExpediteur TEXT NOT NULL, referenceTransaction TEXT NOT NULL, '
          'dateReception INTEGER NOT NULL, statutRapprochement TEXT NOT NULL, numeroReceptionUuid TEXT NOT NULL, '
          'utilisateurNotifieUuid TEXT)',
      'CREATE INDEX index_messages_transfert_referenceTransaction ON messages_transfert (referenceTransaction)',
      'CREATE TABLE mouvements_stock (uuid TEXT NOT NULL PRIMARY KEY, serverId INTEGER, type TEXT NOT NULL, '
          'quantite INTEGER NOT NULL, ancienneValeur INTEGER NOT NULL, nouvelleValeur INTEGER NOT NULL, '
          'dateAction INTEGER NOT NULL, statut TEXT NOT NULL, dateValidation INTEGER, produitUuid TEXT NOT NULL, '
          'effectueParUuid TEXT NOT NULL, valideParUuid TEXT, synced INTEGER NOT NULL)',
      'CREATE INDEX index_mouvements_stock_produitUuid ON mouvements_stock (produitUuid)',
      'CREATE INDEX index_mouvements_stock_statut ON mouvements_stock (statut)',
      'CREATE TABLE sorties_caisse (uuid TEXT NOT NULL PRIMARY KEY, serverId INTEGER, categorie TEXT NOT NULL, '
          'montant TEXT NOT NULL, beneficiaire TEXT NOT NULL, motif TEXT NOT NULL, justificatif TEXT NOT NULL, '
          'dateSortie INTEGER NOT NULL, statut TEXT NOT NULL, dateValidation INTEGER, motifRefus TEXT, '
          'enregistreParUuid TEXT NOT NULL, valideParUuid TEXT, synced INTEGER NOT NULL)',
      'CREATE INDEX index_sorties_caisse_statut ON sorties_caisse (statut)',
      'CREATE TABLE outbox (id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, tableName TEXT NOT NULL, operation TEXT NOT NULL, '
          'rowUuid TEXT NOT NULL, payload TEXT NOT NULL, createdAt INTEGER NOT NULL, attempts INTEGER NOT NULL, '
          'bloque INTEGER NOT NULL, erreur TEXT)',
      'CREATE INDEX index_outbox_createdAt ON outbox (createdAt)',
      'CREATE INDEX index_outbox_rowUuid ON outbox (rowUuid)',
      'CREATE TABLE comptes_locaux (uuid TEXT NOT NULL PRIMARY KEY, identifiant TEXT NOT NULL, hash TEXT NOT NULL, '
          'role TEXT NOT NULL, nom TEXT NOT NULL, prenom TEXT NOT NULL, telephone TEXT NOT NULL, mail TEXT NOT NULL, '
          'serverId INTEGER NOT NULL, echecs INTEGER NOT NULL, bloque INTEGER NOT NULL)',
      'CREATE UNIQUE INDEX index_comptes_locaux_identifiant ON comptes_locaux (identifiant)',
    ];
    final b = db.batch();
    for (final s in t) {
      b.execute(s);
    }
    await b.commit(noResult: true);
  }

  /// Migrations de la version Kotlin (1→2 : comptes locaux, 2→3 : seuil d'alerte + statut de confirmation).
  static Future<void> _migrer(Database db, int ancienne, int nouvelle) async {
    if (ancienne < 2) {
      await db.execute('CREATE TABLE IF NOT EXISTS comptes_locaux (uuid TEXT NOT NULL PRIMARY KEY, identifiant TEXT NOT NULL, '
          'hash TEXT NOT NULL, role TEXT NOT NULL, nom TEXT NOT NULL, prenom TEXT NOT NULL, telephone TEXT NOT NULL, '
          'mail TEXT NOT NULL, serverId INTEGER NOT NULL, echecs INTEGER NOT NULL, bloque INTEGER NOT NULL)');
      await db.execute('CREATE UNIQUE INDEX IF NOT EXISTS index_comptes_locaux_identifiant ON comptes_locaux (identifiant)');
    }
    if (ancienne < 3) {
      await db.execute('ALTER TABLE produits ADD COLUMN seuilAlerte INTEGER NOT NULL DEFAULT 10');
      await db.execute("ALTER TABLE produits ADD COLUMN statutValidation TEXT NOT NULL DEFAULT 'valide'");
    }
  }
}
