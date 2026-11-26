import 'package:decimal/decimal.dart';

// ===================== Enums (valeurs = CHECK de la base) =====================

enum DbRole {
  admin('admin'), gerant('gerant'), caissier('caissier'), serveur('serveur');
  final String db;
  const DbRole(this.db);
  static DbRole fromDb(String s) => values.firstWhere((e) => e.db == s);
}

enum StatutCompte {
  actif('actif'), bloque('bloque'), desactive('desactive');
  final String db;
  const StatutCompte(this.db);
  static StatutCompte fromDb(String s) => values.firstWhere((e) => e.db == s);
}

enum StatutCommande {
  enAttente('en_attente'), payee('payee'), annulee('annulee');
  final String db;
  const StatutCommande(this.db);
  static StatutCommande fromDb(String s) => values.firstWhere((e) => e.db == s);
}

enum TypePaiement {
  especes('especes'), mobileMoney('mobile_money');
  final String db;
  const TypePaiement(this.db);
  static TypePaiement fromDb(String s) => values.firstWhere((e) => e.db == s);
}

enum StatutPaiement {
  enAttente('en_attente'), valide('valide'), rejete('rejete');
  final String db;
  const StatutPaiement(this.db);
  static StatutPaiement fromDb(String s) => values.firstWhere((e) => e.db == s);
}

enum StatutRapprochement {
  nonRapproche('non_rapproche'), rapproche('rapproche'), anomalie('anomalie');
  final String db;
  const StatutRapprochement(this.db);
  static StatutRapprochement fromDb(String s) => values.firstWhere((e) => e.db == s);
}

enum TypeMouvement {
  entree('entree'), sortie('sortie'), ajustement('ajustement'), perte('perte'), inventaire('inventaire');
  final String db;
  const TypeMouvement(this.db);
  static TypeMouvement fromDb(String s) => values.firstWhere((e) => e.db == s);
}

enum StatutValidation {
  enAttente('en_attente'), valide('valide'), refuse('refuse');
  final String db;
  const StatutValidation(this.db);
  static StatutValidation fromDb(String s) => values.firstWhere((e) => e.db == s);
}

enum ActionAudit {
  insert('INSERT'), update('UPDATE'), delete('DELETE');
  final String db;
  const ActionAudit(this.db);
  static ActionAudit fromDb(String s) => values.firstWhere((e) => e.db == s);
}

enum MotifFinSession {
  deconnexion('deconnexion'), expiration('expiration'), blocage('blocage'), forcee('forcee');
  final String db;
  const MotifFinSession(this.db);
  static MotifFinSession fromDb(String s) => values.firstWhere((e) => e.db == s);
}

// ===================== Entités =====================

/// Le hash du mot de passe n'est jamais exposé hors de la couche de données.
class Utilisateur {
  final int id;
  final String identifiant, nom, prenom, telephone, mail;
  final DbRole role;
  final StatutCompte statut;
  final int compteurEchecs;

  const Utilisateur({
    required this.id, required this.identifiant, required this.nom, required this.prenom,
    required this.telephone, required this.mail, required this.role,
    required this.statut, required this.compteurEchecs,
  });

  Utilisateur copyWith({int? compteurEchecs}) => Utilisateur(
        id: id, identifiant: identifiant, nom: nom, prenom: prenom, telephone: telephone, mail: mail,
        role: role, statut: statut, compteurEchecs: compteurEchecs ?? this.compteurEchecs,
      );
}

class EntreeAudit {
  final int id;
  final DateTime dateAction;
  final String table;
  final int enregistrementId;
  final ActionAudit action;
  final String? ancienneValeurJson, nouvelleValeurJson, adresseIp;
  final int utilisateurId;

  const EntreeAudit({
    required this.id, required this.dateAction, required this.table, required this.enregistrementId,
    required this.action, this.ancienneValeurJson, this.nouvelleValeurJson, this.adresseIp,
    required this.utilisateurId,
  });
}

class SessionUtilisateur {
  final int id;
  final DateTime heureConnexion;
  final DateTime? heureDeconnexion;
  final MotifFinSession? motifFin;
  final String? adresseIp, appareil;
  final int utilisateurId;

  const SessionUtilisateur({
    required this.id, required this.heureConnexion, this.heureDeconnexion, this.motifFin,
    this.adresseIp, this.appareil, required this.utilisateurId,
  });
}

// ===================== Objets de création =====================

class NouvelUtilisateur {
  final String identifiant, nom, prenom, telephone, mail, motDePasse;
  final DbRole role;
  const NouvelUtilisateur({
    required this.identifiant, required this.nom, required this.prenom, required this.telephone,
    required this.mail, required this.role, required this.motDePasse,
  });
}

class NouveauProduit {
  final String nom, codeBarre;
  final Decimal prix;
  final int quantiteStock;
  const NouveauProduit(this.nom, this.prix, this.quantiteStock, this.codeBarre);
}

class NouvelleSortie {
  final String categorie, beneficiaire, motif, justificatif;
  final Decimal montant;
  const NouvelleSortie({
    required this.categorie, required this.montant, required this.beneficiaire,
    required this.motif, required this.justificatif,
  });
}
