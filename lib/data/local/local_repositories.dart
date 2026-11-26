import 'package:decimal/decimal.dart';

import '../../core/exceptions.dart';
import '../../core/utils.dart';
import '../models.dart';
import '../sync/sync_engine.dart';
import 'daos.dart';
import 'entities.dart';
import 'local_db.dart';

/*
 * Repositories « local d'abord » : mêmes règles que les repositories Neon, mais sur SQLite,
 * avec ajout d'une commande dans l'outbox (même transaction). Aucun accès réseau.
 * Les erreurs sont les mêmes GestionException que d'habitude.
 */

int _calculerStock(TypeMouvement type, int ancien, int quantite) {
  final nouveau = switch (type) {
    TypeMouvement.entree => ancien + quantite,
    TypeMouvement.sortie || TypeMouvement.perte => ancien - quantite,
    TypeMouvement.ajustement || TypeMouvement.inventaire => quantite,
  };
  if (nouveau < 0) throw ErrStockInsuffisant('Stock insuffisant (actuel : $ancien, retrait : $quantite)');
  return nouveau;
}

// ===================== Objets de saisie basés sur uuid =====================

class LigneSaisie {
  final String produitUuid;
  final int quantite;
  const LigneSaisie(this.produitUuid, this.quantite);
}

class NouveauMessageLocal {
  final String operateur, numeroExpediteur, referenceTransaction, numeroReceptionUuid;
  final Decimal montant;
  final String? utilisateurNotifieUuid;
  const NouveauMessageLocal({
    required this.operateur, required this.montant, required this.numeroExpediteur,
    required this.referenceTransaction, required this.numeroReceptionUuid, this.utilisateurNotifieUuid,
  });
}

class CommandeComplete {
  final CommandeEntity commande;
  final List<LigneCommandeEntity> lignes;
  const CommandeComplete(this.commande, this.lignes);

  Decimal get total => lignes.fold(Decimal.zero, (a, l) => a + dec(l.prixUnitaire) * Decimal.fromInt(l.quantite));
}

Decimal _totalLignes(List<LigneCommandeEntity> l) =>
    l.fold(Decimal.zero, (a, x) => a + dec(x.prixUnitaire) * Decimal.fromInt(x.quantite));

// ===================== Produits =====================

class LocalProduitRepository {
  final LocalDb db;
  final SyncEngine sync;
  LocalProduitRepository(this.db, this.sync);

  Future<List<ProduitEntity>> vendables() => db.d.produits.vendables();
  Future<List<ProduitEntity>> tous() => db.d.produits.tous();
  Future<List<ProduitEntity>> enAttente() => db.d.produits.enAttente();
  Future<List<ProduitEntity>> alertes() => db.d.produits.alertes();
  Future<ProduitEntity?> parUuid(String uuid) => db.d.produits.parUuid(uuid);
  Future<ProduitEntity?> parCodeBarre(String code) => db.d.produits.parCodeBarre(code); // scan code-barres

  /// Seuls le gérant et le boss confirment les produits.
  Future<bool> _peutConfirmer(String acteurUuid) async {
    final r = (await db.d.utilisateurs.parUuid(acteurUuid))?.role;
    return r == DbRole.gerant.db || r == DbRole.admin.db;
  }

  /// Ajoute un produit (stock initial et seuil d'alerte compris). Les 4 rôles peuvent ajouter :
  ///  - gérant / boss : le produit est confirmé tout de suite ;
  ///  - les autres    : le produit reste « en attente » (invisible à la vente) jusqu'à confirmation.
  Future<ProduitEntity> creer(NouveauProduit n, String acteurUuid, {int seuilAlerte = seuilAlerteDefaut}) async {
    if (n.prix.signum < 0) throw const ErrValidation('Le prix ne peut pas être négatif');
    if (n.quantiteStock < 0) throw const ErrValidation('Le stock ne peut pas être négatif');
    if (seuilAlerte < 0) throw const ErrValidation("Le seuil d'alerte ne peut pas être négatif");
    if (await db.d.produits.parCodeBarre(n.codeBarre) != null) throw const ErrConflit('Ce code-barres existe déjà');
    final statut = await _peutConfirmer(acteurUuid) ? produitValide : produitEnAttente;
    final p = ProduitEntity(
      uuid: nouvelUuid(), nom: n.nom, prix: plain(n.prix), quantiteStock: n.quantiteStock,
      codeBarre: n.codeBarre, seuilAlerte: seuilAlerte, statutValidation: statut,
    );
    await db.withTransaction((tx) async {
      await tx.produits.upsert(p);
      await db.file(tx, 'produits', 'PRODUIT_CREER', p.uuid, {
        'uuid': p.uuid, 'nom': p.nom, 'prix': p.prix, 'stock': p.quantiteStock, 'codeBarre': p.codeBarre,
        'acteurUuid': acteurUuid, 'seuil': p.seuilAlerte, 'statut': p.statutValidation,
      });
    });
    sync.declencher();
    return p;
  }

  /// Modifie le seuil d'alerte d'un produit.
  Future<void> definirSeuil(String uuid, int seuil, String acteurUuid) async {
    if (seuil < 0) throw const ErrValidation("Le seuil d'alerte ne peut pas être négatif");
    await db.withTransaction((tx) async {
      final p = await tx.produits.parUuid(uuid) ?? (throw const ErrNonTrouve('Produit introuvable'));
      await tx.produits.upsert(p.copyWith(seuilAlerte: seuil, updatedAt: maintenant(), synced: false));
      await db.file(tx, 'produits', 'PRODUIT_SEUIL', uuid, {'uuid': uuid, 'seuil': seuil, 'acteurUuid': acteurUuid});
    });
    sync.declencher();
  }

  /// Confirmation EN MASSE : tous les produits en attente de la liste sont confirmés. Retourne le nombre confirmé.
  Future<int> validerLot(List<String> uuids, String acteurUuid) => _decider(uuids, acteurUuid, produitValide, 'PRODUIT_VALIDER');

  /// Refus EN MASSE : les produits en attente de la liste sont refusés (ils ne se vendront pas).
  Future<int> refuserLot(List<String> uuids, String acteurUuid) => _decider(uuids, acteurUuid, produitRefuse, 'PRODUIT_REFUSER');

  Future<int> _decider(List<String> uuids, String acteurUuid, String statut, String operation) async {
    if (uuids.isEmpty) return 0;
    if (!await _peutConfirmer(acteurUuid)) {
      throw const ErrEtatInvalide('Seul le gérant ou le boss peut confirmer les produits');
    }
    var n = 0;
    await db.withTransaction((tx) async {
      for (final uuid in uuids.toSet()) {
        final p = await tx.produits.parUuid(uuid);
        if (p != null && p.statutValidation == produitEnAttente) {
          await tx.produits.upsert(p.copyWith(statutValidation: statut, updatedAt: maintenant(), synced: false));
          await db.file(tx, 'produits', operation, uuid, {'uuid': uuid, 'acteurUuid': acteurUuid});
          n++;
        }
      }
    });
    if (n > 0) sync.declencher();
    return n;
  }

  /// Le stock ne se modifie que via LocalMouvementStockRepository.
  Future<ProduitEntity> modifier(String uuid, String nom, Decimal prix, String codeBarre, String acteurUuid) async {
    final maj = await db.withTransaction((tx) async {
      final p = await tx.produits.parUuid(uuid) ?? (throw const ErrNonTrouve('Produit introuvable'));
      final m = p.copyWith(nom: nom, prix: plain(prix), codeBarre: codeBarre, updatedAt: maintenant(), synced: false);
      await tx.produits.upsert(m);
      await db.file(tx, 'produits', 'PRODUIT_MODIFIER', uuid,
          {'uuid': uuid, 'nom': nom, 'prix': m.prix, 'codeBarre': codeBarre, 'acteurUuid': acteurUuid});
      return m;
    });
    sync.declencher();
    return maj;
  }

  Future<void> definirActif(String uuid, bool actif, String acteurUuid) async {
    await db.withTransaction((tx) async {
      final p = await tx.produits.parUuid(uuid) ?? (throw const ErrNonTrouve('Produit introuvable'));
      await tx.produits.upsert(p.copyWith(actif: actif, updatedAt: maintenant(), synced: false));
      await db.file(tx, 'produits', 'PRODUIT_ACTIF', uuid, {'uuid': uuid, 'actif': actif, 'acteurUuid': acteurUuid});
    });
    sync.declencher();
  }
}

class LocalNumeroReceptionRepository {
  final LocalDb db;
  final SyncEngine sync;
  LocalNumeroReceptionRepository(this.db, this.sync);

  Future<List<NumeroReceptionEntity>> lister() => db.d.numeros.tous();

  Future<NumeroReceptionEntity> ajouter(String operateur, String numero) async {
    final n = NumeroReceptionEntity(uuid: nouvelUuid(), operateur: operateur, numero: numero);
    await db.withTransaction((tx) async {
      await tx.numeros.upsert(n);
      await db.file(tx, 'numeros_reception', 'NUMERO_AJOUTER', n.uuid,
          {'uuid': n.uuid, 'operateur': operateur, 'numero': numero});
    });
    sync.declencher();
    return n;
  }

  Future<void> supprimer(String uuid, String acteurUuid) async {
    await db.withTransaction((tx) async {
      await tx.numeros.parUuid(uuid) ?? (throw const ErrNonTrouve('Numéro introuvable'));
      await tx.numeros.supprimer(uuid);
      await db.file(tx, 'numeros_reception', 'NUMERO_SUPPRIMER', uuid, {'uuid': uuid, 'acteurUuid': acteurUuid});
    });
    sync.declencher();
  }
}

// ===================== Commandes =====================

class LocalCommandeRepository {
  final LocalDb db;
  final SyncEngine sync;
  LocalCommandeRepository(this.db, this.sync);

  Future<List<CommandeEntity>> toutes() => db.d.commandes.toutes();
  Future<List<CommandeEntity>> parStatut(StatutCommande s) => db.d.commandes.parStatut(s.db);
  Future<List<LigneCommandeEntity>> lignes(String commandeUuid) => db.d.commandes.lignes(commandeUuid);

  Future<CommandeComplete?> detail(String uuid) async {
    final c = await db.d.commandes.parUuid(uuid);
    return c == null ? null : CommandeComplete(c, await db.d.commandes.lignes(uuid));
  }

  /// Crée la commande (en attente) : fige le prix local, vérifie produit actif et stock, décrémente le stock.
  /// Tout ou rien. Le serveur rejouera la même opération à la synchronisation.
  Future<CommandeComplete> creer(String serveurUuid, List<LigneSaisie> lignes) async {
    if (lignes.isEmpty) throw const ErrValidation('Une commande doit contenir au moins un produit');
    if (lignes.any((l) => l.quantite <= 0)) throw const ErrValidation('Les quantités doivent être positives');
    if (lignes.map((l) => l.produitUuid).toSet().length != lignes.length) {
      throw const ErrValidation("Un produit ne peut apparaître qu'une fois : regroupez les quantités");
    }

    final res = await db.withTransaction((tx) async {
      final cmd = CommandeEntity(
        uuid: nouvelUuid(), dateCommande: maintenant(), statut: StatutCommande.enAttente.db, serveurUuid: serveurUuid,
      );
      final tries = [...lignes]..sort((a, b) => a.produitUuid.compareTo(b.produitUuid));
      final creees = <LigneCommandeEntity>[];
      for (final l in tries) {
        final p = await tx.produits.parUuid(l.produitUuid) ?? (throw const ErrNonTrouve('Produit introuvable'));
        if (!p.actif) throw ErrEtatInvalide("Le produit « ${p.nom} » n'est plus vendu");
        if (p.quantiteStock < l.quantite) {
          throw ErrStockInsuffisant(
              'Stock insuffisant pour « ${p.nom} » (disponible : ${p.quantiteStock}, demandé : ${l.quantite})');
        }
        await tx.produits.majStock(p.uuid, p.quantiteStock - l.quantite);
        creees.add(LigneCommandeEntity(cmd.uuid, p.uuid, l.quantite, p.prix));
      }
      await tx.commandes.upsert(cmd);
      await tx.commandes.upsertLignes(creees);
      await db.file(tx, 'commandes', 'COMMANDE_CREER', cmd.uuid, {
        'uuid': cmd.uuid, 'dateCommande': cmd.dateCommande, 'serveurUuid': serveurUuid,
        'lignes': [
          for (final x in creees) {'produitUuid': x.produitUuid, 'quantite': x.quantite, 'prixUnitaire': x.prixUnitaire},
        ],
      });
      return CommandeComplete(cmd, creees);
    });
    sync.declencher();
    return res;
  }

  /// Annule une commande EN ATTENTE (justification obligatoire), remet le stock, rejette ses paiements en attente.
  Future<CommandeEntity> annuler(String commandeUuid, String justification, String acteurUuid) async {
    if (justification.trim().isEmpty) throw const ErrValidation("La justification d'annulation est obligatoire");
    final maj = await db.withTransaction((tx) async {
      final cmd = await tx.commandes.parUuid(commandeUuid) ?? (throw const ErrNonTrouve('Commande introuvable'));
      if (cmd.statut != StatutCommande.enAttente.db) {
        throw ErrEtatInvalide("Seule une commande en attente peut être annulée (statut actuel : ${cmd.statut})");
      }
      for (final l in await tx.commandes.lignes(commandeUuid)) {
        final p = await tx.produits.parUuid(l.produitUuid);
        if (p != null) await tx.produits.majStock(p.uuid, p.quantiteStock + l.quantite);
      }
      await tx.paiements.rejeterEnAttente(commandeUuid, acteurUuid, maintenant());
      final m = cmd.copyWith(
        statut: StatutCommande.annulee.db, justificationAnnulation: justification.trim(),
        updatedAt: maintenant(), synced: false,
      );
      await tx.commandes.upsert(m);
      await db.file(tx, 'commandes', 'COMMANDE_ANNULER', commandeUuid,
          {'uuid': commandeUuid, 'acteurUuid': acteurUuid, 'motif': justification.trim()});
      return m;
    });
    sync.declencher();
    return maj;
  }
}

// ===================== Paiements =====================

class LocalPaiementRepository {
  final LocalDb db;
  final SyncEngine sync;
  LocalPaiementRepository(this.db, this.sync);

  Future<List<PaiementEntity>> tous() => db.d.paiements.tous();
  Future<List<PaiementEntity>> parCommande(String commandeUuid) => db.d.paiements.parCommande(commandeUuid);
  Future<List<PaiementEntity>> parStatut(StatutPaiement s) => db.d.paiements.parStatut(s.db);
  Future<List<PaiementEntity>> especesARemettre() => db.d.paiements.especesARemettre();

  Future<PaiementEntity> creerEspeces(String commandeUuid, Decimal montant, String generePar) =>
      _creer(commandeUuid, montant, generePar, TypePaiement.especes, null, null);

  Future<PaiementEntity> creerMobileMoney(
    String commandeUuid, Decimal montant, String referenceTransaction, String numeroExpediteur, String generePar,
  ) {
    if (referenceTransaction.trim().isEmpty || numeroExpediteur.trim().isEmpty) {
      throw const ErrValidation('Référence et numéro expéditeur obligatoires pour Mobile Money');
    }
    return _creer(commandeUuid, montant, generePar, TypePaiement.mobileMoney,
        referenceTransaction.trim(), numeroExpediteur.trim());
  }

  Future<PaiementEntity> _creer(
    String commandeUuid, Decimal montant, String generePar, TypePaiement type, String? ref, String? expediteur,
  ) async {
    if (montant <= Decimal.zero) throw const ErrValidation('Le montant doit être positif');
    final p = await db.withTransaction((tx) async {
      final cmd = await tx.commandes.parUuid(commandeUuid) ?? (throw const ErrNonTrouve('Commande introuvable'));
      if (cmd.statut != StatutCommande.enAttente.db) {
        throw ErrEtatInvalide("La commande n'accepte plus de paiement (statut : ${cmd.statut})");
      }
      final p = PaiementEntity(
        uuid: nouvelUuid(), type: type.db, montant: plain(montant), datePaiement: maintenant(),
        statut: StatutPaiement.enAttente.db, referenceTransaction: ref, numeroExpediteur: expediteur,
        commandeUuid: commandeUuid, genereParUuid: generePar,
      );
      await tx.paiements.upsert(p);
      await db.file(tx, 'paiements', 'PAIEMENT_CREER', p.uuid, {
        'uuid': p.uuid, 'type': p.type, 'montant': p.montant, 'datePaiement': p.datePaiement,
        'commandeUuid': commandeUuid, 'genereParUuid': generePar, 'reference': ref, 'numeroExpediteur': expediteur,
      });
      return p;
    });
    sync.declencher();
    return p;
  }

  /// Valide un paiement. Mobile Money : on peut lier le SMS (messageUuid), non rapproché et de même montant.
  /// La commande passe à « payee » quand les paiements validés couvrent son total.
  Future<PaiementEntity> valider(String paiementUuid, String valideParUuid, {String? messageUuid}) async {
    final maj = await db.withTransaction((tx) async {
      final p = await tx.paiements.parUuid(paiementUuid) ?? (throw const ErrNonTrouve('Paiement introuvable'));
      if (p.statut != StatutPaiement.enAttente.db) throw ErrEtatInvalide('Paiement déjà traité (${p.statut})');
      if (p.type == TypePaiement.especes.db && messageUuid != null) {
        throw const ErrValidation('Un paiement en espèces ne peut pas être lié à un message');
      }

      if (messageUuid != null) {
        final m = await tx.messages.parUuid(messageUuid) ?? (throw const ErrNonTrouve('Message introuvable'));
        if (m.statutRapprochement != StatutRapprochement.nonRapproche.db) {
          throw const ErrEtatInvalide('Ce message est déjà rapproché');
        }
        if (dec(m.montant).compareTo(dec(p.montant)) != 0) {
          throw ErrValidation('Montant du message (${m.montant}) différent du paiement (${p.montant})');
        }
        await tx.messages.upsert(m.copyWith(statutRapprochement: StatutRapprochement.rapproche.db));
      }

      final maj = p.copyWith(
        statut: StatutPaiement.valide.db, dateValidation: maintenant(), valideParUuid: valideParUuid,
        messageUuid: messageUuid, updatedAt: maintenant(), synced: false,
      );
      await tx.paiements.upsert(maj);

      final cmd = await tx.commandes.parUuid(p.commandeUuid) ?? (throw const ErrNonTrouve('Commande introuvable'));
      if (cmd.statut == StatutCommande.annulee.db) throw const ErrEtatInvalide('La commande est annulée');
      final paye = (await tx.paiements.valides(cmd.uuid)).fold(Decimal.zero, (a, x) => a + dec(x.montant));
      final total = _totalLignes(await tx.commandes.lignes(cmd.uuid));
      if (paye >= total) {
        // Cascade : on garde le drapeau synced de la commande, le serveur fait foi après envoi.
        await tx.commandes.upsert(cmd.copyWith(
          statut: StatutCommande.payee.db, numeroClientPayeur: p.numeroExpediteur ?? cmd.numeroClientPayeur,
        ));
      }
      await db.file(tx, 'paiements', 'PAIEMENT_VALIDER', paiementUuid,
          {'uuid': paiementUuid, 'acteurUuid': valideParUuid, 'messageUuid': messageUuid});
      return maj;
    });
    sync.declencher();
    return maj;
  }

  /// Cherche le SMS correspondant (même référence et montant) parmi les messages déjà téléchargés, puis valide.
  Future<PaiementEntity> rapprocherEtValider(String paiementUuid, String valideParUuid) async {
    final p = await db.d.paiements.parUuid(paiementUuid) ?? (throw const ErrNonTrouve('Paiement introuvable'));
    if (p.type != TypePaiement.mobileMoney.db) {
      throw const ErrEtatInvalide('Rapprochement réservé aux paiements Mobile Money');
    }
    final candidats = await db.d.messages.candidats(p.referenceTransaction ?? '');
    final m = candidats.where((c) => dec(c.montant).compareTo(dec(p.montant)) == 0).firstOrNull ??
        (throw ErrNonTrouve("Aucun message de transfert correspondant (référence ${p.referenceTransaction}). "
            "Il n'est peut-être pas encore synchronisé."));
    return valider(paiementUuid, valideParUuid, messageUuid: m.uuid);
  }

  Future<PaiementEntity> rejeter(String paiementUuid, String valideParUuid) async {
    final maj = await db.withTransaction((tx) async {
      final p = await tx.paiements.parUuid(paiementUuid) ?? (throw const ErrNonTrouve('Paiement introuvable'));
      if (p.statut != StatutPaiement.enAttente.db) throw ErrEtatInvalide('Paiement déjà traité (${p.statut})');
      final m = p.copyWith(
        statut: StatutPaiement.rejete.db, dateValidation: maintenant(), valideParUuid: valideParUuid,
        updatedAt: maintenant(), synced: false,
      );
      await tx.paiements.upsert(m);
      await db.file(tx, 'paiements', 'PAIEMENT_REJETER', paiementUuid, {'uuid': paiementUuid, 'acteurUuid': valideParUuid});
      return m;
    });
    sync.declencher();
    return maj;
  }

  /// Remise de l'argent à la personne qui récupère la caisse (paiement validé uniquement).
  Future<PaiementEntity> remettreEnCaisse(String paiementUuid, String recupereParUuid) async {
    final maj = await db.withTransaction((tx) async {
      final p = await tx.paiements.parUuid(paiementUuid) ?? (throw const ErrNonTrouve('Paiement introuvable'));
      if (p.statut != StatutPaiement.valide.db) {
        throw const ErrEtatInvalide('Seul un paiement validé peut être remis en caisse');
      }
      if (p.dateRemiseCaisse != null) throw const ErrEtatInvalide('Déjà remis en caisse');
      final m = p.copyWith(dateRemiseCaisse: maintenant(), recupereParUuid: recupereParUuid, updatedAt: maintenant(), synced: false);
      await tx.paiements.upsert(m);
      await db.file(tx, 'paiements', 'PAIEMENT_REMETTRE', paiementUuid, {'uuid': paiementUuid, 'acteurUuid': recupereParUuid});
      return m;
    });
    sync.declencher();
    return maj;
  }
}

// ===================== Messages de transfert (SMS Mobile Money) =====================

class LocalMessageTransfertRepository {
  final LocalDb db;
  final SyncEngine sync;
  LocalMessageTransfertRepository(this.db, this.sync);

  Future<List<MessageTransfertEntity>> tous() => db.d.messages.tous();
  Future<List<MessageTransfertEntity>> parStatut(StatutRapprochement s) => db.d.messages.parStatut(s.db);

  /// Retourne null si ce couple (opérateur, référence) existe déjà.
  Future<MessageTransfertEntity?> enregistrer(NouveauMessageLocal n) async {
    if (n.montant.signum <= 0) throw const ErrValidation('Le montant doit être positif');
    final ref = n.referenceTransaction.trim();
    final m = await db.withTransaction<MessageTransfertEntity?>((tx) async {
      if (await tx.messages.parOperateurEtReference(n.operateur, ref) != null) return null;
      final m = MessageTransfertEntity(
        uuid: nouvelUuid(), operateur: n.operateur, montant: plain(n.montant), numeroExpediteur: n.numeroExpediteur,
        referenceTransaction: ref, dateReception: maintenant(),
        statutRapprochement: StatutRapprochement.nonRapproche.db, numeroReceptionUuid: n.numeroReceptionUuid,
        utilisateurNotifieUuid: n.utilisateurNotifieUuid,
      );
      await tx.messages.upsert(m);
      await db.file(tx, 'messages_transfert', 'MESSAGE_ENREGISTRER', m.uuid, {
        'uuid': m.uuid, 'operateur': m.operateur, 'montant': m.montant, 'numeroExpediteur': m.numeroExpediteur,
        'reference': ref, 'dateReception': m.dateReception, 'numeroReceptionUuid': m.numeroReceptionUuid,
        'utilisateurNotifieUuid': m.utilisateurNotifieUuid,
      });
      return m;
    });
    if (m != null) sync.declencher();
    return m;
  }

  Future<void> signalerAnomalie(String uuid, String acteurUuid) async {
    await db.withTransaction((tx) async {
      final m = await tx.messages.parUuid(uuid);
      if (m == null || m.statutRapprochement != StatutRapprochement.nonRapproche.db) {
        throw const ErrEtatInvalide('Message introuvable ou déjà traité');
      }
      await tx.messages.upsert(m.copyWith(statutRapprochement: StatutRapprochement.anomalie.db));
      await db.file(tx, 'messages_transfert', 'MESSAGE_ANOMALIE', uuid, {'uuid': uuid, 'acteurUuid': acteurUuid});
    });
    sync.declencher();
  }
}

// ===================== Mouvements de stock =====================

class LocalMouvementStockRepository {
  final LocalDb db;
  final SyncEngine sync;
  LocalMouvementStockRepository(this.db, this.sync);

  Future<List<MouvementStockEntity>> tous() => db.d.mouvements.tous();
  Future<List<MouvementStockEntity>> parStatut(StatutValidation s) => db.d.mouvements.parStatut(s.db);
  Future<List<MouvementStockEntity>> parProduit(String produitUuid) => db.d.mouvements.parProduit(produitUuid);

  /// Demande EN ATTENTE : le stock ne change qu'à la validation.
  Future<MouvementStockEntity> demander(String produitUuid, TypeMouvement type, int quantite, String effectueParUuid) async {
    if (quantite <= 0) throw const ErrValidation('La quantité doit être positive');
    final m = await db.withTransaction((tx) async {
      final p = await tx.produits.parUuid(produitUuid) ?? (throw const ErrNonTrouve('Produit introuvable'));
      final m = MouvementStockEntity(
        uuid: nouvelUuid(), type: type.db, quantite: quantite, ancienneValeur: p.quantiteStock,
        nouvelleValeur: _calculerStock(type, p.quantiteStock, quantite), dateAction: maintenant(),
        statut: StatutValidation.enAttente.db, produitUuid: produitUuid, effectueParUuid: effectueParUuid,
      );
      await tx.mouvements.upsert(m);
      await db.file(tx, 'mouvements_stock', 'MOUVEMENT_DEMANDER', m.uuid, {
        'uuid': m.uuid, 'type': m.type, 'quantite': quantite, 'dateAction': m.dateAction,
        'produitUuid': produitUuid, 'effectueParUuid': effectueParUuid,
      });
      return m;
    });
    sync.declencher();
    return m;
  }

  /// Recalcule sur le stock RÉEL du moment, met à jour le produit et fige ancienne/nouvelle valeur.
  Future<MouvementStockEntity> valider(String uuid, String valideParUuid) async {
    final maj = await db.withTransaction((tx) async {
      final m = await tx.mouvements.parUuid(uuid) ?? (throw const ErrNonTrouve('Mouvement introuvable'));
      if (m.statut != StatutValidation.enAttente.db) throw ErrEtatInvalide('Mouvement déjà traité (${m.statut})');
      final p = await tx.produits.parUuid(m.produitUuid) ?? (throw const ErrNonTrouve('Produit introuvable'));
      final nouveau = _calculerStock(TypeMouvement.fromDb(m.type), p.quantiteStock, m.quantite);
      await tx.produits.majStock(p.uuid, nouveau);
      final maj = m.copyWith(
        statut: StatutValidation.valide.db, dateValidation: maintenant(), valideParUuid: valideParUuid,
        ancienneValeur: p.quantiteStock, nouvelleValeur: nouveau, synced: false,
      );
      await tx.mouvements.upsert(maj);
      await db.file(tx, 'mouvements_stock', 'MOUVEMENT_VALIDER', uuid, {'uuid': uuid, 'acteurUuid': valideParUuid});
      return maj;
    });
    sync.declencher();
    return maj;
  }

  Future<MouvementStockEntity> refuser(String uuid, String valideParUuid) async {
    final maj = await db.withTransaction((tx) async {
      final m = await tx.mouvements.parUuid(uuid) ?? (throw const ErrNonTrouve('Mouvement introuvable'));
      if (m.statut != StatutValidation.enAttente.db) throw ErrEtatInvalide('Mouvement déjà traité (${m.statut})');
      final maj = m.copyWith(
        statut: StatutValidation.refuse.db, dateValidation: maintenant(), valideParUuid: valideParUuid, synced: false,
      );
      await tx.mouvements.upsert(maj);
      await db.file(tx, 'mouvements_stock', 'MOUVEMENT_REFUSER', uuid, {'uuid': uuid, 'acteurUuid': valideParUuid});
      return maj;
    });
    sync.declencher();
    return maj;
  }
}

// ===================== Sorties de caisse =====================

class LocalSortieCaisseRepository {
  final LocalDb db;
  final SyncEngine sync;
  LocalSortieCaisseRepository(this.db, this.sync);

  Future<List<SortieCaisseEntity>> toutes() => db.d.sorties.toutes();
  Future<List<SortieCaisseEntity>> parStatut(StatutValidation s) => db.d.sorties.parStatut(s.db);

  Future<SortieCaisseEntity> enregistrer(NouvelleSortie n, String enregistreParUuid) async {
    if (n.montant.signum <= 0) throw const ErrValidation('Le montant doit être positif');
    if (n.motif.trim().isEmpty || n.justificatif.trim().isEmpty || n.beneficiaire.trim().isEmpty) {
      throw const ErrValidation('Bénéficiaire, motif et justificatif sont obligatoires');
    }
    final s = SortieCaisseEntity(
      uuid: nouvelUuid(), categorie: n.categorie, montant: plain(n.montant), beneficiaire: n.beneficiaire,
      motif: n.motif, justificatif: n.justificatif, dateSortie: maintenant(),
      statut: StatutValidation.enAttente.db, enregistreParUuid: enregistreParUuid,
    );
    await db.withTransaction((tx) async {
      await tx.sorties.upsert(s);
      await db.file(tx, 'sorties_caisse', 'SORTIE_ENREGISTRER', s.uuid, {
        'uuid': s.uuid, 'categorie': s.categorie, 'montant': s.montant, 'beneficiaire': s.beneficiaire,
        'motif': s.motif, 'justificatif': s.justificatif, 'dateSortie': s.dateSortie, 'enregistreParUuid': enregistreParUuid,
      });
    });
    sync.declencher();
    return s;
  }

  Future<SortieCaisseEntity> valider(String uuid, String valideParUuid) async {
    final maj = await db.withTransaction((tx) async {
      final s = await _verrouiller(tx, uuid);
      final m = s.copyWith(statut: StatutValidation.valide.db, dateValidation: maintenant(), valideParUuid: valideParUuid, synced: false);
      await tx.sorties.upsert(m);
      await db.file(tx, 'sorties_caisse', 'SORTIE_VALIDER', uuid, {'uuid': uuid, 'acteurUuid': valideParUuid});
      return m;
    });
    sync.declencher();
    return maj;
  }

  Future<SortieCaisseEntity> refuser(String uuid, String valideParUuid, String motifRefus) async {
    if (motifRefus.trim().isEmpty) throw const ErrValidation('Le motif de refus est obligatoire');
    final maj = await db.withTransaction((tx) async {
      final s = await _verrouiller(tx, uuid);
      final m = s.copyWith(
        statut: StatutValidation.refuse.db, dateValidation: maintenant(), valideParUuid: valideParUuid,
        motifRefus: motifRefus.trim(), synced: false,
      );
      await tx.sorties.upsert(m);
      await db.file(tx, 'sorties_caisse', 'SORTIE_REFUSER', uuid,
          {'uuid': uuid, 'acteurUuid': valideParUuid, 'motif': motifRefus.trim()});
      return m;
    });
    sync.declencher();
    return maj;
  }

  Future<SortieCaisseEntity> _verrouiller(Daos tx, String uuid) async {
    final s = await tx.sorties.parUuid(uuid) ?? (throw const ErrNonTrouve('Sortie de caisse introuvable'));
    if (s.statut != StatutValidation.enAttente.db) throw ErrEtatInvalide('Sortie déjà traitée (${s.statut})');
    return s;
  }
}
