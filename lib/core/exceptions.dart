/// Toutes les erreurs métier / base remontées par la couche de données.
sealed class GestionException implements Exception {
  final String message;
  final Object? cause;
  const GestionException(this.message, [this.cause]);
  @override
  String toString() => message;
}

class ErrNonTrouve extends GestionException {
  const ErrNonTrouve(super.message);
}

class ErrValidation extends GestionException {
  const ErrValidation(super.message, [super.cause]);
}

class ErrConflit extends GestionException {
  const ErrConflit(super.message, [super.cause]);
}

class ErrEtatInvalide extends GestionException {
  const ErrEtatInvalide(super.message);
}

class ErrStockInsuffisant extends GestionException {
  const ErrStockInsuffisant(super.message);
}

class ErrAuthentification extends GestionException {
  const ErrAuthentification(super.message);
}

class ErrConnexion extends GestionException {
  const ErrConnexion(super.message, [super.cause]);
}
