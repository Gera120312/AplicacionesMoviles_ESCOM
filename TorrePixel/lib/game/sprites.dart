import 'dart:math';
import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flutter/painting.dart';

import 'skins.dart';

/// Pinta que no suaviza los píxeles al escalar (look pixel art).
final Paint pixelPaint = Paint()
  ..filterQuality = FilterQuality.none
  ..isAntiAlias = false;

/// Convierte una matriz de caracteres en una imagen (1 carácter = 1 píxel).
/// Los caracteres que no están en la paleta son transparentes.
Future<ui.Image> buildPixelImage(List<String> rows, Map<String, Color> palette) {
  final h = rows.length;
  final w = rows.map((r) => r.length).reduce(max);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final paint = Paint()..isAntiAlias = false;
  for (var y = 0; y < h; y++) {
    final row = rows[y].padRight(w, '.');
    for (var x = 0; x < w; x++) {
      final color = palette[row[x]];
      if (color == null) continue;
      paint.color = color;
      canvas.drawRect(ui.Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1), paint);
    }
  }
  return recorder.endRecording().toImage(w, h);
}

/// Todos los sprites del juego, dibujados a mano como matrices de píxeles.
class GameSprites {
  /// Por cada aspecto: [quieto, saltando].
  final Map<String, List<Sprite>> skins = {};
  late final List<Sprite> coin;
  late final List<Sprite> bat;
  late final Sprite springUp;
  late final Sprite springDown;

  static const _coinPalette = {
    'O': Color(0xFFB8650A),
    'Y': Color(0xFFF7C331),
    'y': Color(0xFFFFF3A0),
  };

  static const _coinFrames = [
    [
      '..OOOO..',
      '.OYYYYO.',
      'OYyYYYYO',
      'OYyYOYYO',
      'OYyYOYYO',
      'OYYYYYYO',
      '.OYYYYO.',
      '..OOOO..',
    ],
    [
      '...OO...',
      '..OYYO..',
      '..OyYO..',
      '..OyYO..',
      '..OyYO..',
      '..OYYO..',
      '..OYYO..',
      '...OO...',
    ],
    [
      '...OO...',
      '...OO...',
      '...yO...',
      '...yO...',
      '...yO...',
      '...OO...',
      '...OO...',
      '...OO...',
    ],
  ];

  static const _batPalette = {
    'P': Color(0xFF6B3FA0),
    'p': Color(0xFF3D2266),
    'R': Color(0xFFFF4D4D),
    'W': Color(0xFFFFFFFF),
  };

  static const _batFrames = [
    [
      'p............p',
      'Pp..........pP',
      'PPp.PPPPPP.pPP',
      '.PPPPPPPPPPPP.',
      '..PPRPPPPRPP..',
      '....PPPPPP....',
      '.....W..W.....',
      '..............',
    ],
    [
      '..............',
      '..............',
      '....PPPPPP....',
      '..PPPPPPPPPP..',
      '.PPPRPPPPRPPP.',
      'PPp.PPPPPP.pPP',
      'Pp...W..W...pP',
      'p............p',
    ],
  ];

  static const _springPalette = {
    'L': Color(0xFFE0E0E0),
    'G': Color(0xFF8E959C),
    'S': Color(0xFFFFC72C),
    'M': Color(0xFF4A4A4A),
  };

  static const _springUp = [
    'LLLLLLLLLL',
    'LGGGGGGGGL',
    '...S..S...',
    '..S..S....',
    '...S..S...',
    '..S..S....',
    'MMMMMMMMMM',
  ];

  static const _springDown = [
    '..........',
    '..........',
    '..........',
    'LLLLLLLLLL',
    'LGGGGGGGGL',
    '..SSSSSS..',
    'MMMMMMMMMM',
  ];

  static Future<GameSprites> load() async {
    final s = GameSprites();
    Future<Sprite> make(List<String> rows, Map<String, Color> pal) async =>
        Sprite(await buildPixelImage(rows, pal));

    for (final skin in allSkins) {
      s.skins[skin.id] = [
        await make(skin.idleRows, skin.palette),
        await make(skin.jumpRows, skin.palette),
      ];
    }
    s.coin = [for (final f in _coinFrames) await make(f, _coinPalette)];
    s.bat = [for (final f in _batFrames) await make(f, _batPalette)];
    s.springUp = await make(_springUp, _springPalette);
    s.springDown = await make(_springDown, _springPalette);
    return s;
  }
}
