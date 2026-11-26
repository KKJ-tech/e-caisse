import 'package:flutter/material.dart';
import 'package:path_drawing/path_drawing.dart';

import 'theme.dart';

/// Icônes de la maquette (style trait 1,9 px), construites depuis les mêmes tracés SVG que la version Android.
/// Utilisation : AppIcon(AppIcons.scan, size: 22, color: green)
class AppIcons {
  static const arrow = ['M19 12H5', 'm12 19-7-7 7-7'];
  static const bag = ['M6 8h12l-1 12H7L6 8Z', 'M9 8a3 3 0 0 1 6 0'];
  static const box = ['m4 7 8-4 8 4-8 4-8-4Z', 'm4 7 8 4 8-4v10l-8 4-8-4V7Z', 'M12 11v10'];
  static const camera = [
    'M14.5 5 13 3h-2L9.5 5H5a2 2 0 0 0-2 2v11a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V7a2 2 0 0 0-2-2h-4.5Z',
    'M8 13a4 4 0 1 0 8 0a4 4 0 1 0 -8 0',
  ];
  static const chart = ['M4 20V10M10 20V4M16 20v-7M22 20H2'];
  static const check = ['m5 12 4 4L19 6'];
  static const chevron = ['m9 18 6-6-6-6'];
  static const minus = ['M5 12h14'];
  static const plus = ['M12 5v14', 'M5 12h14'];
  static const receipt = ['M6 3v18l3-2 3 2 3-2 3 2V3l-3 2-3-2-3 2-3-2Z', 'M9 10h6M9 14h6'];
  static const scan = ['M4 8V4h4M16 4h4v4M20 16v4h-4M8 20H4v-4', 'M7 12h10'];
  static const search = ['M4 11a7 7 0 1 0 14 0a7 7 0 1 0 -14 0', 'm20 20-4-4'];
  static const shield = ['M12 3 5 6v5c0 4.6 2.8 8 7 10 4.2-2 7-5.4 7-10V6l-7-3Z', 'm9 12 2 2 4-4'];
  static const signal = ['M5 16.5a10 10 0 0 1 14 0', 'M8.5 13a5 5 0 0 1 7 0', 'M11.3 18a0.7 0.7 0 1 0 1.4 0a0.7 0.7 0 1 0 -1.4 0'];
  static const trash = ['M4 7h16M9 7V4h6v3M7 7l1 13h8l1-13', 'M10 11v5M14 11v5'];
  static const user = ['M8 8a4 4 0 1 0 8 0a4 4 0 1 0 -8 0', 'M4 21a8 8 0 0 1 16 0'];
  static const users = ['M6 8a3 3 0 1 0 6 0a3 3 0 1 0 -6 0', 'M3 20a6 6 0 0 1 12 0M16 4a3 3 0 0 1 0 6M17 14a5 5 0 0 1 4 5'];
  static const wallet = ['M4 6h15a2 2 0 0 1 2 2v11H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h12', 'M16 11h5v4h-5a2 2 0 0 1 0-4Z'];
}

final Map<String, Path> _cache = {};
Path _path(String d) => _cache.putIfAbsent(d, () => parseSvgPathData(d));

class AppIcon extends StatelessWidget {
  final List<String> paths;
  final double size;
  final Color color;
  const AppIcon(this.paths, {super.key, this.size = 24, this.color = ink});

  @override
  Widget build(BuildContext context) =>
      SizedBox(width: size, height: size, child: CustomPaint(painter: _IconPainter(paths, color)));
}

class _IconPainter extends CustomPainter {
  final List<String> paths;
  final Color color;
  _IconPainter(this.paths, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    for (final d in paths) {
      canvas.drawPath(_path(d), paint);
    }
  }

  @override
  bool shouldRepaint(_IconPainter old) => old.color != color || old.paths != paths;
}
