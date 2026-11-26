import '../../core/utils.dart';

/*
 * Conventions (identiques à la version Kotlin / Room) :
 *  - uuid      : identité réelle de la ligne (générée sur le téléphone, sert à la synchro)
 *  - serverId  : id Long de Neon, rempli après la première synchro (null tant que non envoyé)
 *  - montants  : String (texte décimal exact) pour ne perdre aucune précision
 *  - dates     : epoch millisecondes (int)
 *  - enums     : valeur db de l'enum (ex. DbRole.caissier.db = "caissier")
 *  - FK        : référencent les uuid, jamais les id Neon
 */

const seuilAlerteDefaut = 10;
const produitEnAttente = 'en_attente';
const produitValide = 'valide';
const produitRefuse = 'refuse';

typedef DbRow = Map<String, Object?>;

bool _b(Object? v) => v == 1 || v == true;

// ---------- Référentiels ----------

class UtilisateurEntity {
  final String uuid, identifiant, nom, prenom, telephone, mail, role, statut;
  final int? serverId;
  const UtilisateurEntity({
    required this.uuid, this.serverId, required this.identifiant, required this.nom, required this.prenom,
    required this.telephone, required this.mail, required this.role, required this.statut,
  });
  DbRow toMap() => {
        'uuid': uuid, 'serverId': serverId, 'identifiant': identifiant, 'nom': nom, 'prenom': prenom,
        'telephone': telephone, 'mail': mail, 'role': role, 'statut': statut,
      };
  factory UtilisateurEntity.fromMap(DbRow m) => UtilisateurEntity(
        uuid: m['uuid'] as String, serverId: m['serverId'] as int?, identifiant: m['identifiant'] as String,
        nom: m['nom'] as String, prenom: m['prenom'] as String, telephone: m['telephone'] as String,
        mail: m['mail'] as String, role: m['role'] as String, statut: m['statut'] as String,
      );
}

class ProduitEntity {
  final String uuid, nom, prix, codeBarre, statutValidation;
  final int? serverId;
  final int quantiteStock, updatedAt, seuilAlerte;
  final bool actif, synced;

  ProduitEntity({
    required this.uuid, this.serverId, required this.nom, required this.prix, required this.quantiteStock,
    required this.codeBarre, this.actif = true, int? updatedAt, this.synced = false,
    this.seuilAlerte = seuilAlerteDefaut, this.statutValidation = produitValide,
  }) : updatedAt = updatedAt ?? maintenant();

  ProduitEntity copyWith({
    String? nom, String? prix, String? codeBarre, String? statutValidation,
    int? quantiteStock, int? updatedAt, int? seuilAlerte, bool? actif, bool? synced,
  }) =>
      ProduitEntity(
        uuid: uuid, serverId: serverId, nom: nom ?? this.nom, prix: prix ?? this.prix,
        quantiteStock: quantiteStock ?? this.quantiteStock, codeBarre: codeBarre ?? this.codeBarre,
        actif: actif ?? this.actif, updatedAt: updatedAt ?? this.updatedAt, synced: synced ?? this.synced,
        seuilAlerte: seuilAlerte ?? this.seuilAlerte, statutValidation: statutValidation ?? this.statutValidation,
      );

  DbRow toMap() => {
        'uuid': uuid, 'serverId': serverId, 'nom': nom, 'prix': prix, 'quantiteStock': quantiteStock,
        'codeBarre': codeBarre, 'actif': actif ? 1 : 0, 'updatedAt': updatedAt, 'synced': synced ? 1 : 0,
        'seuilAlerte': seuilAlerte, 'statutValidation': statutValidation,
      };
  factory ProduitEntity.fromMap(DbRow m) => ProduitEntity(
        uuid: m['uuid'] as String, serverId: m['serverId'] as int?, nom: m['nom'] as String,
        prix: m['prix'] as String, quantiteStock: m['quantiteStock'] as int, codeBarre: m['codeBarre'] as String,
        actif: _b(m['actif']), updatedAt: m['updatedAt'] as int, synced: _b(m['synced']),
        seuilAlerte: m['seuilAlerte'] as int, statutValidation: m['statutValidation'] as String,
      );
}

class NumeroReceptionEntity {
  final String uuid, operateur, numero;
  final int? serverId;
  const NumeroReceptionEntity({required this.uuid, this.serverId, required this.operateur, required this.numero});
  DbRow toMap() => {'uuid': uuid, 'serverId': serverId, 'operateur': operateur, 'numero': numero};
  factory NumeroReceptionEntity.fromMap(DbRow m) => NumeroReceptionEntity(
        uuid: m['uuid'] as String, serverId: m['serverId'] as int?,
        operateur: m['operateur'] as String, numero: m['numero'] as String,
      );
}

// ---------- Ventes ----------

class CommandeEntity {
  final String uuid, statut, serveurUuid;
  final int? serverId;
  final int dateCommande, updatedAt;
  final String? numeroClientPayeur, justificationAnnulation;
  final bool synced;

  CommandeEntity({
    required this.uuid, this.serverId, required this.dateCommande, required this.statut,
    this.numeroClientPayeur, this.justificationAnnulation, required this.serveurUuid,
    int? updatedAt, this.synced = false,
  }) : updatedAt = updatedAt ?? maintenant();

  CommandeEntity copyWith({
    String? statut, String? numeroClientPayeur, String? justificationAnnulation, int? updatedAt, bool? synced,
  }) =>
      CommandeEntity(
        uuid: uuid, serverId: serverId, dateCommande: dateCommande, statut: statut ?? this.statut,
        numeroClientPayeur: numeroClientPayeur ?? this.numeroClientPayeur,
        justificationAnnulation: justificationAnnulation ?? this.justificationAnnulation,
        serveurUuid: serveurUuid, updatedAt: updatedAt ?? this.updatedAt, synced: synced ?? this.synced,
      );

  DbRow toMap() => {
        'uuid': uuid, 'serverId': serverId, 'dateCommande': dateCommande, 'statut': statut,
        'numeroClientPayeur': numeroClientPayeur, 'justificationAnnulation': justificationAnnulation,
        'serveurUuid': serveurUuid, 'updatedAt': updatedAt, 'synced': synced ? 1 : 0,
      };
  factory CommandeEntity.fromMap(DbRow m) => CommandeEntity(
        uuid: m['uuid'] as String, serverId: m['serverId'] as int?, dateCommande: m['dateCommande'] as int,
        statut: m['statut'] as String, numeroClientPayeur: m['numeroClientPayeur'] as String?,
        justificationAnnulation: m['justificationAnnulation'] as String?, serveurUuid: m['serveurUuid'] as String,
        updatedAt: m['updatedAt'] as int, synced: _b(m['synced']),
      );
}

class LigneCommandeEntity {
  final String commandeUuid, produitUuid, prixUnitaire;
  final int quantite;
  const LigneCommandeEntity(this.commandeUuid, this.produitUuid, this.quantite, this.prixUnitaire);
  DbRow toMap() => {
        'commandeUuid': commandeUuid, 'produitUuid': produitUuid, 'quantite': quantite, 'prixUnitaire': prixUnitaire,
      };
  factory LigneCommandeEntity.fromMap(DbRow m) => LigneCommandeEntity(
        m['commandeUuid'] as String, m['produitUuid'] as String, m['quantite'] as int, m['prixUnitaire'] as String,
      );
}

class PaiementEntity {
  final String uuid, type, montant, statut, commandeUuid, genereParUuid;
  final int? serverId, dateValidation, dateRemiseCaisse;
  final int datePaiement, updatedAt;
  final String? referenceTransaction, numeroExpediteur, valideParUuid, recupereParUuid, messageUuid;
  final bool synced;

  PaiementEntity({
    required this.uuid, this.serverId, required this.type, required this.montant, required this.datePaiement,
    required this.statut, this.dateValidation, this.referenceTransaction, this.numeroExpediteur,
    this.dateRemiseCaisse, required this.commandeUuid, required this.genereParUuid, this.valideParUuid,
    this.recupereParUuid, this.messageUuid, int? updatedAt, this.synced = false,
  }) : updatedAt = updatedAt ?? maintenant();

  PaiementEntity copyWith({
    String? statut, int? dateValidation, String? valideParUuid, String? messageUuid,
    int? dateRemiseCaisse, String? recupereParUuid, int? updatedAt, bool? synced,
  }) =>
      PaiementEntity(
        uuid: uuid, serverId: serverId, type: type, montant: montant, datePaiement: datePaiement,
        statut: statut ?? this.statut, dateValidation: dateValidation ?? this.dateValidation,
        referenceTransaction: referenceTransaction, numeroExpediteur: numeroExpediteur,
        dateRemiseCaisse: dateRemiseCaisse ?? this.dateRemiseCaisse, commandeUuid: commandeUuid,
        genereParUuid: genereParUuid, valideParUuid: valideParUuid ?? this.valideParUuid,
        recupereParUuid: recupereParUuid ?? this.recupereParUuid, messageUuid: messageUuid ?? this.messageUuid,
        updatedAt: updatedAt ?? this.updatedAt, synced: synced ?? this.synced,
      );

  DbRow toMap() => {
        'uuid': uuid, 'serverId': serverId, 'type': type, 'montant': montant, 'datePaiement': datePaiement,
        'statut': statut, 'dateValidation': dateValidation, 'referenceTransaction': referenceTransaction,
        'numeroExpediteur': numeroExpediteur, 'dateRemiseCaisse': dateRemiseCaisse, 'commandeUuid': commandeUuid,
        'genereParUuid': genereParUuid, 'valideParUuid': valideParUuid, 'recupereParUuid': recupereParUuid,
        'messageUuid': messageUuid, 'updatedAt': updatedAt, 'synced': synced ? 1 : 0,
      };
  factory PaiementEntity.fromMap(DbRow m) => PaiementEntity(
        uuid: m['uuid'] as String, serverId: m['serverId'] as int?, type: m['type'] as String,
        montant: m['montant'] as String, datePaiement: m['datePaiement'] as int, statut: m['statut'] as String,
        dateValidation: m['dateValidation'] as int?, referenceTransaction: m['referenceTransaction'] as String?,
        numeroExpediteur: m['numeroExpediteur'] as String?, dateRemiseCaisse: m['dateRemiseCaisse'] as int?,
        commandeUuid: m['commandeUuid'] as String, genereParUuid: m['genereParUuid'] as String,
        valideParUuid: m['valideParUuid'] as String?, recupereParUuid: m['recupereParUuid'] as String?,
        messageUuid: m['messageUuid'] as String?, updatedAt: m['updatedAt'] as int, synced: _b(m['synced']),
      );
}

/// Reçus depuis le serveur (SMS / passerelle).
class MessageTransfertEntity {
  final String uuid, operateur, montant, numeroExpediteur, referenceTransaction, statutRapprochement, numeroReceptionUuid;
  final int? serverId;
  final int dateReception;
  final String? utilisateurNotifieUuid;

  const MessageTransfertEntity({
    required this.uuid, this.serverId, required this.operateur, required this.montant,
    required this.numeroExpediteur, required this.referenceTransaction, required this.dateReception,
    required this.statutRapprochement, required this.numeroReceptionUuid, this.utilisateurNotifieUuid,
  });

  MessageTransfertEntity copyWith({String? statutRapprochement}) => MessageTransfertEntity(
        uuid: uuid, serverId: serverId, operateur: operateur, montant: montant,
        numeroExpediteur: numeroExpediteur, referenceTransaction: referenceTransaction,
        dateReception: dateReception, statutRapprochement: statutRapprochement ?? this.statutRapprochement,
        numeroReceptionUuid: numeroReceptionUuid, utilisateurNotifieUuid: utilisateurNotifieUuid,
      );

  DbRow toMap() => {
        'uuid': uuid, 'serverId': serverId, 'operateur': operateur, 'montant': montant,
        'numeroExpediteur': numeroExpediteur, 'referenceTransaction': referenceTransaction,
        'dateReception': dateReception, 'statutRapprochement': statutRapprochement,
        'numeroReceptionUuid': numeroReceptionUuid, 'utilisateurNotifieUuid': utilisateurNotifieUuid,
      };
  factory MessageTransfertEntity.fromMap(DbRow m) => MessageTransfertEntity(
        uuid: m['uuid'] as String, serverId: m['serverId'] as int?, operateur: m['operateur'] as String,
        montant: m['montant'] as String, numeroExpediteur: m['numeroExpediteur'] as String,
        referenceTransaction: m['referenceTransaction'] as String, dateReception: m['dateReception'] as int,
        statutRapprochement: m['statutRapprochement'] as String, numeroReceptionUuid: m['numeroReceptionUuid'] as String,
        utilisateurNotifieUuid: m['utilisateurNotifieUuid'] as String?,
      );
}

// ---------- Stock et caisse ----------

class MouvementStockEntity {
  final String uuid, type, statut, produitUuid, effectueParUuid;
  final int? serverId, dateValidation;
  final int quantite, ancienneValeur, nouvelleValeur, dateAction;
  final String? valideParUuid;
  final bool synced;

  const MouvementStockEntity({
    required this.uuid, this.serverId, required this.type, required this.quantite, required this.ancienneValeur,
    required this.nouvelleValeur, required this.dateAction, required this.statut, this.dateValidation,
    required this.produitUuid, required this.effectueParUuid, this.valideParUuid, this.synced = false,
  });

  MouvementStockEntity copyWith({
    String? statut, int? dateValidation, String? valideParUuid, int? ancienneValeur, int? nouvelleValeur, bool? synced,
  }) =>
      MouvementStockEntity(
        uuid: uuid, serverId: serverId, type: type, quantite: quantite,
        ancienneValeur: ancienneValeur ?? this.ancienneValeur, nouvelleValeur: nouvelleValeur ?? this.nouvelleValeur,
        dateAction: dateAction, statut: statut ?? this.statut, dateValidation: dateValidation ?? this.dateValidation,
        produitUuid: produitUuid, effectueParUuid: effectueParUuid,
        valideParUuid: valideParUuid ?? this.valideParUuid, synced: synced ?? this.synced,
      );

  DbRow toMap() => {
        'uuid': uuid, 'serverId': serverId, 'type': type, 'quantite': quantite, 'ancienneValeur': ancienneValeur,
        'nouvelleValeur': nouvelleValeur, 'dateAction': dateAction, 'statut': statut, 'dateValidation': dateValidation,
        'produitUuid': produitUuid, 'effectueParUuid': effectueParUuid, 'valideParUuid': valideParUuid,
        'synced': synced ? 1 : 0,
      };
  factory MouvementStockEntity.fromMap(DbRow m) => MouvementStockEntity(
        uuid: m['uuid'] as String, serverId: m['serverId'] as int?, type: m['type'] as String,
        quantite: m['quantite'] as int, ancienneValeur: m['ancienneValeur'] as int,
        nouvelleValeur: m['nouvelleValeur'] as int, dateAction: m['dateAction'] as int, statut: m['statut'] as String,
        dateValidation: m['dateValidation'] as int?, produitUuid: m['produitUuid'] as String,
        effectueParUuid: m['effectueParUuid'] as String, valideParUuid: m['valideParUuid'] as String?,
        synced: _b(m['synced']),
      );
}

class SortieCaisseEntity {
  final String uuid, categorie, montant, beneficiaire, motif, justificatif, statut, enregistreParUuid;
  final int? serverId, dateValidation;
  final int dateSortie;
  final String? motifRefus, valideParUuid;
  final bool synced;

  const SortieCaisseEntity({
    required this.uuid, this.serverId, required this.categorie, required this.montant, required this.beneficiaire,
    required this.motif, required this.justificatif, required this.dateSortie, required this.statut,
    this.dateValidation, this.motifRefus, required this.enregistreParUuid, this.valideParUuid, this.synced = false,
  });

  SortieCaisseEntity copyWith({
    String? statut, int? dateValidation, String? valideParUuid, String? motifRefus, bool? synced,
  }) =>
      SortieCaisseEntity(
        uuid: uuid, serverId: serverId, categorie: categorie, montant: montant, beneficiaire: beneficiaire,
        motif: motif, justificatif: justificatif, dateSortie: dateSortie, statut: statut ?? this.statut,
        dateValidation: dateValidation ?? this.dateValidation, motifRefus: motifRefus ?? this.motifRefus,
        enregistreParUuid: enregistreParUuid, valideParUuid: valideParUuid ?? this.valideParUuid,
        synced: synced ?? this.synced,
      );

  DbRow toMap() => {
        'uuid': uuid, 'serverId': serverId, 'categorie': categorie, 'montant': montant, 'beneficiaire': beneficiaire,
        'motif': motif, 'justificatif': justificatif, 'dateSortie': dateSortie, 'statut': statut,
        'dateValidation': dateValidation, 'motifRefus': motifRefus, 'enregistreParUuid': enregistreParUuid,
        'valideParUuid': valideParUuid, 'synced': synced ? 1 : 0,
      };
  factory SortieCaisseEntity.fromMap(DbRow m) => SortieCaisseEntity(
        uuid: m['uuid'] as String, serverId: m['serverId'] as int?, categorie: m['categorie'] as String,
        montant: m['montant'] as String, beneficiaire: m['beneficiaire'] as String, motif: m['motif'] as String,
        justificatif: m['justificatif'] as String, dateSortie: m['dateSortie'] as int, statut: m['statut'] as String,
        dateValidation: m['dateValidation'] as int?, motifRefus: m['motifRefus'] as String?,
        enregistreParUuid: m['enregistreParUuid'] as String, valideParUuid: m['valideParUuid'] as String?,
        synced: _b(m['synced']),
      );
}

// ---------- File d'attente de synchronisation ----------

class OutboxEntity {
  final int id;
  final String tableName; // "produits", "commandes", ...
  final String operation; // "PRODUIT_CREER", "COMMANDE_ANNULER", ...
  final String rowUuid;
  final String payload; // JSON de la commande
  final int createdAt, attempts;
  /// true = refusée par le serveur (conflit) : elle ne bloque plus la file, un humain doit trancher.
  final bool bloque;
  final String? erreur;

  OutboxEntity({
    this.id = 0, required this.tableName, required this.operation, required this.rowUuid,
    required this.payload, int? createdAt, this.attempts = 0, this.bloque = false, this.erreur,
  }) : createdAt = createdAt ?? maintenant();

  DbRow toMap() => {
        if (id != 0) 'id': id,
        'tableName': tableName, 'operation': operation, 'rowUuid': rowUuid, 'payload': payload,
        'createdAt': createdAt, 'attempts': attempts, 'bloque': bloque ? 1 : 0, 'erreur': erreur,
      };
  factory OutboxEntity.fromMap(DbRow m) => OutboxEntity(
        id: m['id'] as int, tableName: m['tableName'] as String, operation: m['operation'] as String,
        rowUuid: m['rowUuid'] as String, payload: m['payload'] as String, createdAt: m['createdAt'] as int,
        attempts: m['attempts'] as int, bloque: _b(m['bloque']), erreur: m['erreur'] as String?,
      );
}

/// Connexion hors-ligne : empreinte PBKDF2 du mot de passe mémorisée sur le téléphone.
class CompteLocalEntity {
  final String uuid, identifiant, hash, role, nom, prenom, telephone, mail;
  final int serverId, echecs;
  final bool bloque;

  const CompteLocalEntity({
    required this.uuid, required this.identifiant, required this.hash, required this.role, required this.nom,
    required this.prenom, required this.telephone, required this.mail, required this.serverId,
    required this.echecs, required this.bloque,
  });

  CompteLocalEntity copyWith({int? echecs, bool? bloque}) => CompteLocalEntity(
        uuid: uuid, identifiant: identifiant, hash: hash, role: role, nom: nom, prenom: prenom,
        telephone: telephone, mail: mail, serverId: serverId, echecs: echecs ?? this.echecs,
        bloque: bloque ?? this.bloque,
      );

  DbRow toMap() => {
        'uuid': uuid, 'identifiant': identifiant, 'hash': hash, 'role': role, 'nom': nom, 'prenom': prenom,
        'telephone': telephone, 'mail': mail, 'serverId': serverId, 'echecs': echecs, 'bloque': bloque ? 1 : 0,
      };
  factory CompteLocalEntity.fromMap(DbRow m) => CompteLocalEntity(
        uuid: m['uuid'] as String, identifiant: m['identifiant'] as String, hash: m['hash'] as String,
        role: m['role'] as String, nom: m['nom'] as String, prenom: m['prenom'] as String,
        telephone: m['telephone'] as String, mail: m['mail'] as String, serverId: m['serverId'] as int,
        echecs: m['echecs'] as int, bloque: _b(m['bloque']),
      );
}
