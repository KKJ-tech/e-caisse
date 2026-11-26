import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';

import '../config/env.dart';
import '../core/exceptions.dart';
import '../core/utils.dart';
import '../data/gestion_db.dart';
import '../data/local/entities.dart';
import '../data/local/local_repositories.dart';
import '../data/models.dart';
import '../data/repository/online_repos.dart' show UtilisateurRepository, SessionRepository;
import 'ui_models.dart';

// ===========================================================================
// Conversions base locale (SQLite)  <->  modèles de l'interface
// ===========================================================================
// L'interface garde ses identifiants habituels (int pour les produits, "VT-xxxxxx" pour les ventes).
// En coulisses, chaque identifiant est relié à l'uuid de la ligne (tables produitUuidParId et uuidParIdUi).

const _palette = [
  Color(0xFF537F72), Color(0xFF8A6D3B), Color(0xFF5B6FA6),
  Color(0xFFA0526B), Color(0xFF6B8E3A), Color(0xFF7A5BA6),
];

/// Id réservé au produit « vide » de l'écran de scan.
const idAucunProduit = -2147483648;

/// Équivalent de String.hashCode de Java/Kotlin (32 bits signé) : ids et couleurs stables.
int _javaHash(String s) {
  var h = 0;
  for (final c in s.codeUnits) {
    h = (31 * h + c) & 0xFFFFFFFF;
  }
  return h >= 0x80000000 ? h - 0x100000000 : h;
}

DbRole _toDb(UiRole r) => switch (r) {
      UiRole.commercial => DbRole.serveur,
      UiRole.cashier => DbRole.caissier,
      UiRole.manager => DbRole.gerant,
      UiRole.boss => DbRole.admin,
    };

UiRole _toUi(DbRole r) => switch (r) {
      DbRole.serveur => UiRole.commercial,
      DbRole.caissier => UiRole.cashier,
      DbRole.gerant => UiRole.manager,
      DbRole.admin => UiRole.boss,
    };

String _initialesDe(String nom) {
  final mots = nom.trim().split(RegExp(r'\s+')).where((m) => m.isNotEmpty);
  return mots.map((m) => m[0]).join().toUpperCase().characters.take(2).toString();
}

Product _produitUi(ProduitEntity e) {
  final h = _javaHash(e.uuid);
  return Product(
    id: h, name: e.nom, detail: 'Code • ${e.codeBarre}', price: decToInt(dec(e.prix)), stock: e.quantiteStock,
    color: _palette[h.abs() % _palette.length], initials: _initialesDe(e.nom),
  );
}

StockItem _stockItem(ProduitEntity e) => StockItem(
    uuid: e.uuid, name: e.nom, code: e.codeBarre, price: decToInt(dec(e.prix)), stock: e.quantiteStock, threshold: e.seuilAlerte);

PendingProduct _pending(ProduitEntity e) => PendingProduct(
    uuid: e.uuid, name: e.nom, code: e.codeBarre, price: decToInt(dec(e.prix)), stock: e.quantiteStock, threshold: e.seuilAlerte);

String _two(int n) => n.toString().padLeft(2, '0');

String _formate(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${_two(d.day)}/${_two(d.month)} ${_two(d.hour)}:${_two(d.minute)}';
}

String _idVente(String uuid) => 'VT-${uuid.substring(0, 6).toUpperCase()}';
String _idDecaissement(String uuid) => 'DEC-${uuid.substring(0, 6).toUpperCase()}';

PaymentRequest _demandeUi(PaiementEntity p, [List<PaymentLine> items = const []]) => PaymentRequest(
      id: _idVente(p.uuid), amount: decToInt(dec(p.montant)),
      method: p.type == TypePaiement.especes.db ? PaymentMethod.cash : PaymentMethod.mobile,
      status: p.statut == StatutPaiement.valide.db ? RequestStatus.validated : RequestStatus.pending,
      createdAt: _formate(p.datePaiement), items: items,
    );

DisbursementRequest _decaissementUi(SortieCaisseEntity s) => DisbursementRequest(
      id: _idDecaissement(s.uuid), amount: decToInt(dec(s.montant)), reason: s.motif,
      status: s.statut == StatutValidation.valide.db ? RequestStatus.validated : RequestStatus.pending,
      createdAt: _formate(s.dateSortie),
    );

/// Ventes validées de la semaine en cours (lundi → dimanche), en % de la meilleure journée.
List<int> _semaineEnPourcentages(List<PaiementEntity> paiements) {
  final now = DateTime.now();
  final lundi = DateTime.utc(now.year, now.month, now.day).subtract(Duration(days: now.weekday - 1));
  final sommes = List<Decimal>.filled(7, Decimal.zero);
  for (final p in paiements.where((p) => p.statut == StatutPaiement.valide.db)) {
    final d = DateTime.fromMillisecondsSinceEpoch(p.datePaiement);
    final jour = DateTime.utc(d.year, d.month, d.day);
    final i = jour.difference(lundi).inDays;
    if (i >= 0 && i <= 6) sommes[i] = sommes[i] + dec(p.montant);
  }
  final max = sommes.reduce((a, b) => a > b ? a : b);
  if (max.signum == 0) return List.filled(7, 0);
  return sommes.map((s) {
    if (s.signum == 0) return 2;
    final pct = (s.toDouble() * 100 / max.toDouble()).round();
    return pct < 4 ? 4 : pct;
  }).toList();
}

/// Clé de comparaison d'un code (celui de la base comme celui lu par la caméra) : lettres et chiffres
/// seulement, en majuscules, sans zéros de tête. Ainsi « PRD-000123 », « prd 000123 » et « PRD000123 »
/// sont le même code, et un EAN-13 qui commence par 0 est reconnu aussi lu en UPC-A de 12 chiffres.
String cleCode(String code) =>
    code.toUpperCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '').replaceFirst(RegExp(r'^0+'), '');

String _nouvelleReference() => 'REF-${Random().nextInt(1000000).toString().padLeft(6, '0')}';

/// Comptes de test (mode test) : l'identifiant détermine l'espace ouvert.
const _comptesTest = <String, UiRole>{
  'test@gmail.com': UiRole.boss,
  'test.commercial': UiRole.commercial,
  'test.caissier': UiRole.cashier,
  'test.gerant': UiRole.manager,
};

/// Résultat d'un paiement en espèces confirmé depuis l'écran de paiement.
enum CashResult {
  /// Encaissé et validé tout de suite : stock mis à jour, on passe au reçu.
  validated,
  /// La demande existe mais la validation est réservée au caissier : on passe à l'écran d'attente.
  pendingAtCashier,
  /// Rien n'a été enregistré (panier vide, produit introuvable, stock insuffisant...).
  failed,
}

/// État de l'application, « local d'abord » : toutes les lectures et écritures passent par la base du
/// téléphone. L'envoi vers Neon et la récupération des changements des autres appareils se font en
/// arrière-plan, sans jamais bloquer l'interface. Seules la connexion, les comptes et les sessions restent en ligne.
class CaisseController extends ChangeNotifier {
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _syncToken++;
    _toastTimer?.cancel();
    _codeInconnuTimer?.cancel();
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  // Accès aux repositories
  UtilisateurRepository get _utilisateursRepo => GestionDb.utilisateurs;
  SessionRepository get _sessionsRepo => GestionDb.sessions;
  LocalProduitRepository get _produitsRepo => GestionDb.produits;
  LocalCommandeRepository get _commandesRepo => GestionDb.commandes;
  LocalPaiementRepository get _paiementsRepo => GestionDb.paiements;
  LocalSortieCaisseRepository get _sortiesRepo => GestionDb.sortiesCaisse;
  LocalMouvementStockRepository get _mouvementsRepo => GestionDb.mouvementsStock;

  // Correspondance identifiant d'affichage -> uuid de la ligne
  final Map<int, String> _produitUuidParId = {};
  final Map<String, String> _uuidParIdUi = {}; // "VT-xxxxxx" / "DEC-xxxxxx" -> uuid
  final Map<String, Product> _produitParCode = {}; // code-barres normalisé -> produit actif

  // ---------- Outils internes ----------
  String _messageOf(Object e) =>
      e is GestionException ? (e.message.isEmpty ? 'Opération refusée' : e.message) : 'Erreur : ${_cut(e.toString(), 90)}';

  static String _cut(String s, int n) => s.length <= n ? s : s.substring(0, n);

  void _launchDb(Future<void> Function() block) {
    () async {
      try {
        await block();
      } catch (e) {
        showToast(_messageOf(e));
      }
    }();
  }

  Future<void> _quiet(Future<void> Function() block) async {
    try {
      await block();
    } catch (_) {
      // réseau instable : on réessaiera au prochain cycle
    }
  }

  // ---------- Session ----------
  UiRole? authenticatedRole;
  UiRole workspaceRole = UiRole.commercial;
  String loginError = '';
  bool loginLoading = false;

  /// true si l'appareil n'a pas d'Internet : l'app travaille alors sur la base du téléphone.
  bool horsLigne = false;

  Utilisateur? _currentUser;
  int? _sessionId;
  String? _userUuid;

  /// Connexion en ligne (mot de passe vérifié sur Neon) ou hors-ligne (empreinte mémorisée sur le téléphone).
  /// Le rôle (et donc l'espace ouvert) vient du compte lui-même.
  Future<void> login(String identifiant, String motDePasse) async {
    if (loginLoading) return;
    final id = identifiant.trim();
    if (id.isEmpty || motDePasse.trim().isEmpty) {
      loginError = 'Saisissez votre identifiant et votre code d’accès';
      notifyListeners();
      return;
    }
    loginLoading = true;
    loginError = '';
    notifyListeners();
    final roleTest = Env.testModeEnabled && motDePasse == Env.testMotDePasse ? _comptesTest[id.toLowerCase()] : null;
    try {
      final user = roleTest != null ? await _utilisateurDeTest(roleTest) : await GestionDb.connecter(id, motDePasse);
      final role = _toUi(user.role);

      // Télécharge les données du serveur si c'est la première fois sur cet appareil
      _userUuid = await GestionDb.uuidDe(user);
      _currentUser = user;
      horsLigne = !await GestionDb.reseauDisponible();
      if (horsLigne) {
        _sessionId = null;
      } else {
        try {
          final appareil = _cut('${Platform.operatingSystem} ${Platform.operatingSystemVersion}', 60);
          _sessionId = (await _sessionsRepo.ouvrir(user.id, appareil: appareil)).id;
        } catch (_) {
          _sessionId = null; // la session en ligne est facultative
        }
      }
      authenticatedRole = role;
      workspaceRole = role;
      notifyListeners();
      unawaited(_quiet(_refresh));
      _startSync();
    } catch (e) {
      loginError = _messageOf(e);
    } finally {
      loginLoading = false;
      notifyListeners();
    }
  }

  Future<Utilisateur> _utilisateurDeTest(UiRole role) async {
    if (await GestionDb.reseauDisponible()) {
      try {
        return await _utilisateurDeTestEnLigne(role);
      } on ErrConnexion {
        // Neon injoignable : on bascule sur les comptes déjà téléchargés
      }
    }
    return await GestionDb.utilisateurLocalDeTest(_toDb(role)) ??
        (throw ErrConnexion('Hors-ligne : connectez-vous au moins une fois en ligne avec un compte ${role.label}'));
  }

  Future<Utilisateur> _utilisateurDeTestEnLigne(UiRole role) async {
    final dbRole = _toDb(role);
    final existants = await _utilisateursRepo.lister(role: dbRole, statut: StatutCompte.actif);
    if (existants.isNotEmpty) return existants.first;
    return _utilisateursRepo.creer(NouvelUtilisateur(
      identifiant: 'test_${dbRole.db}', nom: 'Test', prenom: role.label, telephone: '0000000000',
      mail: 'test_${dbRole.db}@test.local', role: dbRole, motDePasse: 'test1234',
    ));
  }

  void logout() {
    _syncToken++;
    final sid = _sessionId;
    if (sid != null) unawaited(_quiet(() => _sessionsRepo.fermer(sid)));
    _sessionId = null;
    _currentUser = null;
    _userUuid = null;
    authenticatedRole = null;
    workspaceRole = UiRole.commercial;
    loginError = '';
    loginLoading = false;
    horsLigne = false;
    products = [];
    paymentRequests = [];
    disbursements = [];
    weeklyBars = List.filled(7, 0);
    cart.clear();
    _produitUuidParId.clear();
    _uuidParIdUi.clear();
    _produitParCode.clear();
    _prixParId.clear();
    _stockParId.clear();
    stockItems = [];
    lowStock = [];
    pendingProducts = [];
    addProductOpen = false;
    codeInconnu = null;
    currentRequestId = null;
    paymentRejected = false;
    selectedOperatorName = 'inconnu';
    notifyListeners();
  }

  void openWorkspace(UiRole role) {
    workspaceRole = role;
    notifyListeners();
  }

  // ---------- Synchronisation et rafraîchissement ----------
  int _syncToken = 0;

  /// Boucle tant que l'utilisateur est connecté : synchronise avec Neon (envoi de la file puis
  /// téléchargement des changements des autres appareils), puis relit la base locale.
  /// Sans Internet, on ne tente pas la synchro (pas d'attente inutile).
  void _startSync() {
    final token = ++_syncToken;
    () async {
      while (token == _syncToken && !_disposed) {
        final enAttente = currentRequest?.status == RequestStatus.pending;
        await Future.delayed(Duration(milliseconds: enAttente ? 2500 : 6000));
        if (token != _syncToken || _disposed) break;
        final reseau = await GestionDb.reseauDisponible();
        if (horsLigne == reseau) {
          horsLigne = !reseau;
          notifyListeners();
        }
        if (reseau) await _quiet(() async => GestionDb.synchroniserMaintenant());
        if (token != _syncToken) break;
        await _quiet(_refresh);
      }
    }();
  }

  /// Relit uniquement la base du téléphone (instantané, sans réseau).
  Future<void> _refresh() async {
    final role = authenticatedRole;
    if (role == null) return;
    await _refreshProducts();
    if (role != UiRole.commercial) {
      await _refreshPayments();
      await _refreshDisbursements();
    }
    await _pollCurrentPayment();
  }

  Future<void> _refreshProducts() async {
    final entites = await _produitsRepo.vendables(); // produits actifs et confirmés
    final liste = <Product>[];
    for (final e in entites) {
      final p = _produitUi(e);
      _produitUuidParId[p.id] = e.uuid;
      liste.add(p);
    }
    _produitParCode.clear();
    for (var i = 0; i < entites.length; i++) {
      final cle = cleCode(entites[i].codeBarre);
      if (cle.isNotEmpty) _produitParCode[cle] = liste[i];
    }
    for (final p in liste) {
      _prixParId[p.id] = p.price;
      _stockParId[p.id] = p.stock;
    }
    products = liste;

    // Stock, alertes « bientôt épuisé » et produits à confirmer (même base locale)
    final toutes = await _produitsRepo.tous();
    final vendables = toutes.where((e) => e.actif && e.statutValidation == produitValide).map(_stockItem).toList();
    stockItems = vendables;
    lowStock = vendables.where((s) => s.low).toList()
      ..sort((a, b) => a.stock != b.stock ? a.stock.compareTo(b.stock) : a.name.compareTo(b.name));
    pendingProducts = toutes.where((e) => e.statutValidation == produitEnAttente).map(_pending).toList();
    notifyListeners();
  }

  Future<void> _refreshPayments() async {
    final tous = await _paiementsRepo.tous(); // déjà triés du plus récent au plus ancien
    final courant = currentRequest;
    paymentRequests = tous.where((p) => p.statut != StatutPaiement.rejete.db).take(100).map((p) {
      final ui = _demandeUi(p);
      _uuidParIdUi[ui.id] = p.uuid;
      return courant != null && courant.id == ui.id ? ui.copyWith(items: courant.items) : ui;
    }).toList();
    weeklyBars = _semaineEnPourcentages(tous.take(500).toList());
    notifyListeners();
  }

  Future<void> _refreshDisbursements() async {
    final l = await _sortiesRepo.toutes();
    disbursements = l.where((s) => s.statut != StatutValidation.refuse.db).map((s) {
      final ui = _decaissementUi(s);
      _uuidParIdUi[ui.id] = s.uuid;
      return ui;
    }).toList();
    notifyListeners();
  }

  // ---------- Produits et panier ----------
  List<Product> products = [];
  final Map<int, int> cart = {};

  List<Product> get cartItems => products.where((p) => (cart[p.id] ?? 0) > 0).toList();
  int get count => cart.values.fold(0, (a, b) => a + b);

  /// Derniers prix connus par produit : le total reste juste même si la liste est rechargée.
  final Map<int, int> _prixParId = {};

  /// Derniers stocks connus : évite qu'un article disparaisse du panier si la liste est rechargée.
  final Map<int, int> _stockParId = {};

  Product? _produit(int id) {
    for (final p in products) {
      if (p.id == id) return p;
    }
    return null;
  }

  int get total => cart.entries.fold(0, (a, e) => a + (_produit(e.key)?.price ?? _prixParId[e.key] ?? 0) * e.value);

  /// Montant à régler : le panier, ou la demande en cours une fois le panier vidé.
  int get amountDue => cart.isNotEmpty ? total : currentRequest?.amount ?? 0;

  void updateQuantity(int id, int delta) {
    final stock = _produit(id)?.stock ?? _stockParId[id] ?? 0;
    final quantity = min(stock, (cart[id] ?? 0) + delta);
    if (quantity <= 0) {
      cart.remove(id);
    } else {
      cart[id] = quantity;
    }
    notifyListeners();
  }

  void addProduct(Product product) {
    if (product.stock <= (cart[product.id] ?? 0)) {
      showToast('Stock insuffisant pour ce produit');
      return;
    }
    _prixParId[product.id] = product.price;
    _stockParId[product.id] = product.stock;
    updateQuantity(product.id, 1);
    showToast('${product.name} ajouté au panier');
  }

  void clearCart() {
    cart.clear();
    selectedOperatorName = 'inconnu';
    notifyListeners();
  }

  // ---------- Scan (caméra) ----------
  static const _produitVide = Product(
      id: idAucunProduit, name: 'Aucun produit', detail: 'En attente de scan', price: 0, stock: 0,
      color: Color(0xFF9AA29F), initials: '—');

  /// Produit renvoyé par le scanner actuel.
  Product scannedProduct = _produitVide;

  /// Code lu par la caméra mais absent de la base : affiché sur l'écran de scan (null = rien à afficher).
  String? codeInconnu;
  Timer? _codeInconnuTimer;

  /// Appelé par l'écran de scan après la détection d'un code par la caméra.
  /// Cherche dans la base locale du téléphone (donc aussi hors-ligne), produits ACTIFS uniquement :
  ///  - trouvé  : [scannedProduct] reçoit le produit et le callback reçoit true ;
  ///  - inconnu : [codeInconnu] est renseigné pendant 3 secondes et le callback reçoit false.
  Future<void> scanBarcode(String code, [void Function(bool) onResult = _ignore]) async {
    final lu = code.trim();
    if (lu.isEmpty || lu.length > 64) {
      onResult(false);
      return;
    }
    if (_produitParCode.isEmpty) await _quiet(_refreshProducts); // première ouverture
    final produit = _trouverProduit(lu);
    if (produit != null) {
      _codeInconnuTimer?.cancel();
      codeInconnu = null;
      scannedProduct = produit;
      notifyListeners();
      onResult(true);
    } else {
      _signalerCodeInconnu(lu);
      onResult(false);
    }
  }

  static void _ignore(bool _) {}

  /// Retrouve le produit d'après le champ codeBarre de la base :
  ///  1. le code lu est identique au code du produit (format ignoré : tirets, espaces, casse) ;
  ///  2. sinon, le texte lu CONTIENT le code d'un produit (QR contenant « Code • PRD-000123 »...) :
  ///     on prend le code connu le plus long qui s'y trouve.
  Product? _trouverProduit(String lu) {
    final cle = cleCode(lu);
    if (cle.isEmpty) return null;
    final direct = _produitParCode[cle];
    if (direct != null) return direct;
    MapEntry<String, Product>? meilleur;
    for (final e in _produitParCode.entries) {
      if (e.key.length >= 4 && cle.contains(e.key) && (meilleur == null || e.key.length > meilleur.key.length)) {
        meilleur = e;
      }
    }
    return meilleur?.value;
  }

  void _signalerCodeInconnu(String code) {
    codeInconnu = code;
    notifyListeners();
    _codeInconnuTimer?.cancel();
    _codeInconnuTimer = Timer(const Duration(seconds: 3), () {
      codeInconnu = null;
      notifyListeners();
    });
  }

  /// Remet l'écran de scan à zéro pour scanner le produit suivant.
  void resetScan() {
    _codeInconnuTimer?.cancel();
    codeInconnu = null;
    scannedProduct = _produitVide;
    notifyListeners();
  }

  /// Ajoute le produit actuellement scanné au panier avec la quantité demandée.
  bool addScannedProduct(int quantity) {
    final p = scannedProduct;
    if (p.id == idAucunProduit) return false;
    final q = min(p.stock, (cart[p.id] ?? 0) + quantity);
    if (q <= 0) {
      showToast('Stock insuffisant pour ce produit');
      return false;
    }
    _prixParId[p.id] = p.price;
    _stockParId[p.id] = p.stock;
    cart[p.id] = q;
    notifyListeners();
    showToast('${p.name} ajouté au panier');
    return true;
  }

  // ---------- Paiement ----------
  PaymentMethod paymentMethod = PaymentMethod.mobile;

  /// Opérateur Mobile Money choisi sur l'écran de paiement (« inconnu » = espèces ou aucun choix).
  String selectedOperatorName = 'inconnu';

  List<PaymentRequest> paymentRequests = [];
  String? currentRequestId;
  bool paymentRejected = false;

  PaymentRequest? get currentRequest {
    for (final r in paymentRequests) {
      if (r.id == currentRequestId) return r;
    }
    return null;
  }

  String _saleRef = _nouvelleReference();
  String get nextSaleId => _saleRef;

  /// Crée la commande et la demande de paiement dans la base du téléphone (instantané, fonctionne
  /// hors-ligne) et met l'état à jour. Lève une exception si la base refuse (stock, produit...).
  Future<PaymentRequest> _creerDemandePaiement(PaymentMethod method, String uid, List<PaymentLine> lignes) async {
    final reference = _saleRef;
    // Montant du panier relevé AVANT de le vider : garde-fou et valeur de secours.
    final montantPanier = total;
    if (montantPanier <= 0) throw const ErrNonTrouve('Prix introuvable pour les articles du panier : rechargez la liste');
    final saisies = lignes.map((l) {
      final produitUuid = _produitUuidParId[l.productId] ?? (throw const ErrNonTrouve('Produit introuvable : rechargez la liste'));
      return LigneSaisie(produitUuid, l.quantity);
    }).toList();
    final commande = await _commandesRepo.creer(uid, saisies);
    final montant = commande.total;
    final PaiementEntity paiement;
    try {
      paiement = method == PaymentMethod.cash
          ? await _paiementsRepo.creerEspeces(commande.commande.uuid, montant, uid)
          : await _paiementsRepo.creerMobileMoney(commande.commande.uuid, montant, reference, 'inconnu', uid);
    } catch (e) {
      await _quiet(() async {
        await _commandesRepo.annuler(commande.commande.uuid, 'Échec de création du paiement', uid);
      });
      rethrow;
    }
    // Si la base renvoie un montant à 0, on garde le total réel du panier pour l'affichage et le reçu.
    var demande = _demandeUi(paiement, lignes);
    if (demande.amount <= 0) demande = demande.copyWith(amount: montantPanier);
    _uuidParIdUi[demande.id] = paiement.uuid;
    paymentRequests = [demande, ...paymentRequests.where((r) => r.id != demande.id)];
    currentRequestId = demande.id;
    paymentRejected = false;
    cart.clear();
    _saleRef = _nouvelleReference();
    notifyListeners();
    return demande;
  }

  /// Crée la demande de paiement et laisse le caissier la valider (écran d'attente).
  Future<void> requestPaymentValidation(PaymentMethod method, [void Function(bool) onResult = _ignore]) async {
    final uid = _userUuid;
    final lignes = cartItems.map((p) => PaymentLine(p.id, cart[p.id] ?? 0)).toList();
    if (uid == null || lignes.isEmpty) {
      showToast('Votre panier est vide');
      onResult(false);
      return;
    }
    paymentMethod = method;
    notifyListeners();
    var ok = false;
    try {
      await _creerDemandePaiement(method, uid, lignes);
      ok = true;
    } catch (e) {
      showToast(_messageOf(e));
    }
    await _quiet(_refreshProducts);
    onResult(ok);
  }

  /// Bouton « Demander la validation » : le mode (Mobile Money ou Espèces) est déduit de [selectedOperatorName].
  /// Si la demande existe déjà (panier déjà vidé), on ne la recrée pas : on renvoie simplement vers l'attente.
  Future<void> requestSelectedPaymentValidation([void Function(bool) onResult = _ignore]) async {
    final enCours = currentRequest;
    if (cartItems.isEmpty && enCours != null && enCours.status == RequestStatus.pending) {
      onResult(true);
      return;
    }
    final method = selectedOperatorName != 'inconnu' ? PaymentMethod.mobile : PaymentMethod.cash;
    await requestPaymentValidation(method, onResult);
  }

  /// Bouton « Valider le paiement » (espèces) : crée la vente puis la valide aussitôt, ce qui met le stock
  /// à jour. Si la validation est refusée (rôle non autorisé), la demande reste en attente pour le caissier.
  Future<void> confirmCashPayment([void Function(CashResult) onResult = _ignoreCash]) async {
    final uid = _userUuid;
    final lignes = cartItems.map((p) => PaymentLine(p.id, cart[p.id] ?? 0)).toList();
    if (uid == null || lignes.isEmpty) {
      showToast('Votre panier est vide');
      onResult(CashResult.failed);
      return;
    }
    paymentMethod = PaymentMethod.cash;
    notifyListeners();
    final PaymentRequest demande;
    try {
      demande = await _creerDemandePaiement(PaymentMethod.cash, uid, lignes);
    } catch (e) {
      showToast(_messageOf(e));
      await _quiet(_refreshProducts);
      onResult(CashResult.failed);
      return;
    }
    CashResult resultat;
    try {
      await _paiementsRepo.valider(_uuidParIdUi[demande.id]!, uid);
      paymentRequests = paymentRequests
          .map((r) => r.id == demande.id ? r.copyWith(status: RequestStatus.validated) : r)
          .toList();
      notifyListeners();
      resultat = CashResult.validated;
    } catch (_) {
      showToast('Validation par le caissier requise');
      resultat = CashResult.pendingAtCashier;
    }
    await _quiet(_refreshProducts);
    onResult(resultat);
  }

  static void _ignoreCash(CashResult _) {}

  /// Regarde si le caissier a validé ou refusé la demande en cours (base locale, mise à jour par la synchro).
  Future<void> _pollCurrentPayment() async {
    final demande = currentRequest;
    if (demande == null || demande.status != RequestStatus.pending) return;
    final paiementUuid = _uuidParIdUi[demande.id];
    if (paiementUuid == null) return;
    final p = (await _paiementsRepo.tous()).where((x) => x.uuid == paiementUuid).firstOrNull;
    if (p == null) return;
    if (p.statut == StatutPaiement.valide.db) {
      paymentRequests = paymentRequests
          .map((r) => r.id == demande.id ? r.copyWith(status: RequestStatus.validated) : r)
          .toList();
      notifyListeners();
      showToast('Paiement validé');
    } else if (p.statut == StatutPaiement.rejete.db) {
      final uid = _userUuid;
      if (uid != null) {
        await _quiet(() async {
          await _commandesRepo.annuler(p.commandeUuid, 'Paiement refusé par le caissier', uid);
        });
      }
      paymentRequests = paymentRequests.where((r) => r.id != demande.id).toList();
      currentRequestId = null;
      paymentRejected = true;
      notifyListeners();
      showToast('Paiement refusé par le caissier');
      await _refreshProducts();
    }
  }

  void validatePayment(String id) {
    final uid = _userUuid;
    final paiementUuid = _uuidParIdUi[id];
    final demande = paymentRequests.where((r) => r.id == id).firstOrNull;
    if (uid == null || paiementUuid == null || demande == null || demande.status != RequestStatus.pending) return;
    _launchDb(() async {
      try {
        if (demande.method == PaymentMethod.mobile) {
          try {
            await _paiementsRepo.rapprocherEtValider(paiementUuid, uid);
          } on ErrNonTrouve {
            await _paiementsRepo.valider(paiementUuid, uid);
            showToast('Validé sans SMS de confirmation');
          }
        } else {
          await _paiementsRepo.valider(paiementUuid, uid);
        }
      } finally {
        await _quiet(_refreshPayments);
        await _quiet(_refreshProducts);
      }
    });
  }

  // ---------- Décaissements ----------
  List<DisbursementRequest> disbursements = [];

  Future<void> submitDisbursement(int amount, String reason, [void Function(bool) onResult = _ignore]) async {
    final uid = _userUuid;
    if (uid == null || amount <= 0 || reason.trim().isEmpty) {
      showToast('Indiquez un montant et un motif');
      onResult(false);
      return;
    }
    final u = _currentUser;
    final nom = u == null ? '' : '${u.prenom} ${u.nom}'.trim();
    final beneficiaire = nom.isEmpty ? 'Caisse' : nom;
    var ok = false;
    try {
      await _sortiesRepo.enregistrer(
        NouvelleSortie(
          categorie: 'Divers', montant: Decimal.fromInt(amount), beneficiaire: beneficiaire,
          motif: reason.trim(), justificatif: reason.trim(),
        ),
        uid,
      );
      ok = true;
      await _quiet(_refreshDisbursements);
    } catch (e) {
      showToast(_messageOf(e));
    }
    onResult(ok);
  }

  void validateDisbursement(String id) {
    final uid = _userUuid;
    final sortieUuid = _uuidParIdUi[id];
    if (uid == null || sortieUuid == null) return;
    _launchDb(() async {
      try {
        await _sortiesRepo.valider(sortieUuid, uid);
      } finally {
        await _quiet(_refreshDisbursements);
      }
    });
  }

  // ---------- Gestion des produits ----------
  void registerProduct(String name, int price, int stock, [void Function(String) onDone = _ignoreStr]) {
    final uid = _userUuid;
    if (uid == null || name.trim().isEmpty || price <= 0) {
      showToast('Indiquez un nom et un prix');
      return;
    }
    final code = 'PRD-${Random().nextInt(1000000).toString().padLeft(6, '0')}';
    _launchDb(() async {
      await _produitsRepo.creer(NouveauProduit(name.trim(), Decimal.fromInt(price), stock, code), uid);
      await _refreshProducts();
      showToast('Produit enregistré');
      onDone(code);
    });
  }

  static void _ignoreStr(String _) {}

  // ---------- Ajout par scan, stock, seuils d'alerte, confirmation ----------

  /// Produits vendables avec leur seuil d'alerte (onglet Stock).
  List<StockItem> stockItems = [];

  /// Produits dont le stock est au seuil d'alerte ou en dessous.
  List<StockItem> lowStock = [];

  /// Produits ajoutés par l'équipe et pas encore confirmés.
  List<PendingProduct> pendingProducts = [];

  /// Écran « Ajouter un produit » ouvert (accessible aux 4 rôles).
  bool addProductOpen = false;

  void openAddProduct() {
    addProductOpen = true;
    notifyListeners();
  }

  void closeAddProduct() {
    addProductOpen = false;
    notifyListeners();
  }

  /// Seuls le gérant et le boss confirment ; leurs propres ajouts sont confirmés tout de suite.
  bool get canConfirmProducts => authenticatedRole == UiRole.manager || authenticatedRole == UiRole.boss;

  /// Le code scanné existe-t-il déjà (même en attente) ? Le callback reçoit le nom du produit, ou null si le code est libre.
  Future<void> checkNewBarcode(String code, void Function(String?) onResult) async {
    final cle = cleCode(code);
    String? nom;
    try {
      if (cle.isNotEmpty) {
        nom = (await _produitsRepo.tous()).where((p) => cleCode(p.codeBarre) == cle).firstOrNull?.nom;
      }
    } catch (_) {
      nom = null;
    }
    onResult(nom);
  }

  /// Ajoute un produit dont le code vient du scan, avec stock initial et seuil d'alerte.
  Future<void> addScannedProductToCatalog(
    String code, String name, int price, int stock, int threshold, [void Function(bool) onResult = _ignore,],
  ) async {
    final uid = _userUuid;
    if (uid == null || code.trim().isEmpty || name.trim().isEmpty || price <= 0) {
      showToast('Scannez le code, indiquez un nom et un prix');
      onResult(false);
      return;
    }
    var ok = false;
    try {
      await _produitsRepo.creer(NouveauProduit(name.trim(), Decimal.fromInt(price), stock, code.trim()), uid,
          seuilAlerte: threshold);
      ok = true;
      showToast(canConfirmProducts ? 'Produit enregistré' : 'Produit envoyé pour confirmation');
    } catch (e) {
      showToast(_messageOf(e));
    }
    await _quiet(_refreshProducts);
    onResult(ok);
  }

  void setThreshold(String uuid, int threshold) {
    final uid = _userUuid;
    if (uid == null) return;
    _launchDb(() async {
      try {
        await _produitsRepo.definirSeuil(uuid, threshold, uid);
        showToast('Seuil d’alerte mis à jour');
      } finally {
        await _quiet(_refreshProducts);
      }
    });
  }


  /// Confirmation EN MASSE des produits sélectionnés.
  void confirmProducts(List<String> uuids) {
    final uid = _userUuid;
    if (uid == null) return;
    if (!canConfirmProducts) {
      showToast('Réservé au gérant et au boss');
      return;
    }
    _launchDb(() async {
      try {
        final n = await _produitsRepo.validerLot(uuids, uid);
        showToast('$n produit${n > 1 ? 's' : ''} confirmé${n > 1 ? 's' : ''}');
      } finally {
        await _quiet(_refreshProducts);
      }
    });
  }

  /// Refus EN MASSE des produits sélectionnés.
  void rejectProducts(List<String> uuids) {
    final uid = _userUuid;
    if (uid == null) return;
    if (!canConfirmProducts) {
      showToast('Réservé au gérant et au boss');
      return;
    }
    _launchDb(() async {
      try {
        final n = await _produitsRepo.refuserLot(uuids, uid);
        showToast('$n produit${n > 1 ? 's' : ''} refusé${n > 1 ? 's' : ''}');
      } finally {
        await _quiet(_refreshProducts);
      }
    });
  }

  void addBulkStock(Map<int, int> entries) {
    final uid = _userUuid;
    final lignes = entries.entries.where((e) => e.value > 0).toList();
    if (uid == null || lignes.isEmpty) return;
    _launchDb(() async {
      try {
        for (final e in lignes) {
          final produitUuid = _produitUuidParId[e.key] ?? (throw const ErrNonTrouve('Produit introuvable : rechargez la liste'));
          final mouvement = await _mouvementsRepo.demander(produitUuid, TypeMouvement.entree, e.value, uid);
          await _mouvementsRepo.valider(mouvement.uuid, uid);
        }
        showToast('Stock mis à jour');
      } finally {
        await _quiet(_refreshProducts);
      }
    });
  }

  // ---------- Rapports ----------
  List<int> weeklyBars = List.filled(7, 0);

  // ---------- Message temporaire (toast) ----------
  String toast = '';
  Timer? _toastTimer;

  void showToast(String message) {
    toast = message;
    notifyListeners();
    _toastTimer?.cancel();
    _toastTimer = Timer(const Duration(milliseconds: 1800), () {
      toast = '';
      notifyListeners();
    });
  }
}
