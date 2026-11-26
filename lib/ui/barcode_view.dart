import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_icons.dart';
import 'components.dart';
import 'theme.dart';

/// Flux caméra + lecture en direct des codes-barres et QR codes (remplace CameraX + ML Kit).
/// Seule la valeur décodée est transmise ([onCode]) : aucune image ne quitte l'appareil.
///  - [enabled] = false met la lecture en pause (feuille produit ouverte, recherche en cours) ;
///  - un même code n'est signalé qu'une fois toutes les 2,5 s, pour ne pas relancer la recherche
///    (et le message « produit non trouvé ») à chaque image.
class BarcodeCameraView extends StatefulWidget {
  final bool enabled;
  final ValueChanged<String> onCode;
  const BarcodeCameraView({super.key, required this.enabled, required this.onCode});

  @override
  State<BarcodeCameraView> createState() => _BarcodeCameraViewState();
}

class _BarcodeCameraViewState extends State<BarcodeCameraView> with WidgetsBindingObserver {
  static const _delaiMemeCodeMs = 2500;

  late final MobileScannerController _controller = MobileScannerController(
    facing: CameraFacing.back,
    formats: const [
      BarcodeFormat.ean13, BarcodeFormat.ean8, BarcodeFormat.upcA, BarcodeFormat.upcE,
      BarcodeFormat.code128, BarcodeFormat.code39, BarcodeFormat.qrCode,
    ],
  );

  String? _dernierCode;
  int _dernierInstant = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Au retour des réglages iOS (autorisation caméra), on relance la caméra.
    if (state == AppLifecycleState.resumed) {
      _controller.start().catchError((_) {});
    } else if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      _controller.stop().catchError((_) {});
    }
  }

  void _onDetect(BarcodeCapture capture) {
    if (!widget.enabled) return;
    for (final b in capture.barcodes) {
      final code = b.rawValue?.trim();
      if (code == null || code.isEmpty) continue;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (code != _dernierCode || now - _dernierInstant > _delaiMemeCodeMs) {
        _dernierCode = code;
        _dernierInstant = now;
        widget.onCode(code);
      }
      return;
    }
  }

  @override
  Widget build(BuildContext context) => MobileScanner(
        controller: _controller,
        onDetect: _onDetect,
        fit: BoxFit.cover,
        errorBuilder: (context, error, child) => Container(
          color: cameraBg,
          alignment: Alignment.center,
          child: SingleChildScrollView(
            child: CameraPermissionPanel(
              permissionDenied: error.errorCode == MobileScannerErrorCode.permissionDenied,
              onRetry: () => _controller.start().catchError((_) {}),
            ),
          ),
        ),
      );
}

/// Ouvre les réglages de l'application (iOS) pour autoriser la caméra.
Future<void> ouvrirReglages() => launchUrl(Uri.parse('app-settings:'));

class CameraPermissionPanel extends StatelessWidget {
  final bool permissionDenied;
  final VoidCallback onRetry;
  const CameraPermissionPanel({super.key, required this.permissionDenied, required this.onRetry});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 72, height: 72, alignment: Alignment.center,
            decoration: BoxDecoration(color: Colors.white.withOpacity(0.1), borderRadius: BorderRadius.circular(22)),
            child: const AppIcon(AppIcons.camera, size: 34, color: lime),
          ),
          const SizedBox(height: 18),
          Text('Autorisez l’accès à la caméra',
              style: Txt.titleMedium.copyWith(color: Colors.white), textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text(
            permissionDenied
                ? 'L’autorisation a été refusée. Activez la caméra dans les réglages de l’application pour scanner.'
                : 'La caméra sert uniquement à lire les codes-barres et QR codes des produits.',
            style: Txt.bodySmall.copyWith(color: const Color(0xFFB8C4C0)), textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          PrimaryButton(permissionDenied ? 'Ouvrir les réglages' : 'Autoriser la caméra',
              permissionDenied ? ouvrirReglages : onRetry,
              container: lime, content: greenDark),
        ]),
      );
}

/// Cadre de visée : 4 coins + ligne de balayage animée.
class ScannerFrame extends StatefulWidget {
  const ScannerFrame({super.key});
  @override
  State<ScannerFrame> createState() => _ScannerFrameState();
}

class _ScannerFrameState extends State<ScannerFrame> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2300))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 270, height: 270,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final t = Curves.fastOutSlowIn.transform(_c.value);
            return Stack(children: [
              CustomPaint(size: const Size(270, 270), painter: _CornersPainter()),
              Positioned(
                left: 12, right: 12, top: 135 + (-80 + 160 * t) - 1,
                child: Opacity(opacity: 0.45 + 0.55 * t, child: Container(height: 2, color: lime)),
              ),
            ]);
          },
        ),
      );
}

class _CornersPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const len = 41.0, radius = 13.0, w = 4.0, half = w / 2;
    final paint = Paint()..color = lime..style = PaintingStyle.stroke..strokeWidth = w;
    final corner = Path()
      ..moveTo(0, len)
      ..lineTo(0, radius)
      ..quadraticBezierTo(0, 0, radius, 0)
      ..lineTo(len, 0);
    void draw(double x, double y, double sx, double sy) {
      canvas.save();
      canvas.translate(x + sx * half, y + sy * half);
      canvas.scale(sx, sy);
      canvas.drawPath(corner, paint);
      canvas.restore();
    }
    draw(0, 0, 1, 1);
    draw(size.width, 0, -1, 1);
    draw(0, size.height, 1, -1);
    draw(size.width, size.height, -1, -1);
  }

  @override
  bool shouldRepaint(_CornersPainter old) => false;
}
