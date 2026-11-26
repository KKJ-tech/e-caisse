import 'package:decimal/decimal.dart';
import 'package:uuid/uuid.dart';

const _uuid = Uuid();

String nouvelUuid() => _uuid.v4();

int maintenant() => DateTime.now().millisecondsSinceEpoch;

/// Montant exact depuis le texte stocké (équivalent de BigDecimal(String)).
Decimal dec(String s) => Decimal.parse(s);

Decimal decOf(Object? v) => Decimal.parse(v.toString());

/// Équivalent de BigDecimal.toPlainString().
String plain(Decimal d) => d.toString();

/// Équivalent de BigDecimal.toInt() (tronque).
int decToInt(Decimal d) => d.toBigInt().toInt();

int asInt(Object? v) => v is int ? v : int.parse(v.toString());
int? asIntN(Object? v) => v == null ? null : asInt(v);
String? asStrN(Object? v) => v?.toString();
