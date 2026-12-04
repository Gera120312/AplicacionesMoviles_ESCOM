import 'package:flutter/widgets.dart';

/// Un aspecto del personaje que se puede comprar en la tienda.
///
/// Todos comparten la misma forma base ([baseIdle] y [baseJump]) y cambian la
/// paleta de colores; algunos también cambian la cabeza (por ejemplo, la
/// corona del Rey).
class Skin {
  const Skin({
    required this.id,
    required this.name,
    required this.price,
    required this.palette,
    this.head,
  });

  final String id;
  final String name;
  final int price;
  final Map<String, Color> palette;

  /// Si no es nulo, reemplaza las primeras 3 filas (la gorra).
  final List<String>? head;

  List<String> get idleRows => _withHead(baseIdle);
  List<String> get jumpRows => _withHead(baseJump);

  List<String> _withHead(List<String> rows) =>
      head == null ? rows : [...head!, ...rows.skip(head!.length)];

  // Letras: R gorra, r sombra de gorra, S piel, K ojos, B playera,
  // D pantalón, H zapatos, Y/J detalles extra.
  static const baseIdle = [
    '...RRRRR....',
    '..RRRRRRR...',
    '..rRRRRRRRR.',
    '..SSSSSS....',
    '..SKSSKS....',
    '..SSSSSS....',
    '...SSSS.....',
    '..BBBBBB....',
    '.SBBBBBBS...',
    '.SBBBBBBS...',
    '..DDDDDD....',
    '..DD..DD....',
    '..DD..DD....',
    '.HHH..HHH...',
  ];

  static const baseJump = [
    '...RRRRR....',
    '..RRRRRRR...',
    '..rRRRRRRRR.',
    '..SSSSSS....',
    '..SKSSKS....',
    'S.SSSSSS.S..',
    'S..SSSS..S..',
    'SBBBBBBBBS..',
    '..BBBBBB....',
    '..BBBBBB....',
    '..DDDDDD....',
    '.DD....DD...',
    '.HH....HH...',
    '............',
  ];
}

const List<Skin> allSkins = [
  Skin(
    id: 'clasico',
    name: 'Clásico',
    price: 0,
    palette: {
      'R': Color(0xFFE63946),
      'r': Color(0xFFA4161A),
      'S': Color(0xFFF4C49A),
      'K': Color(0xFF222034),
      'B': Color(0xFF3B82F6),
      'D': Color(0xFF1E3A8A),
      'H': Color(0xFF5A3A22),
    },
  ),
  Skin(
    id: 'ninja',
    name: 'Ninja',
    price: 20,
    palette: {
      'R': Color(0xFF26262E),
      'r': Color(0xFFD62828), // cinta roja
      'S': Color(0xFFE8B98A),
      'K': Color(0xFF111111),
      'B': Color(0xFF2B2B35),
      'D': Color(0xFF1A1A20),
      'H': Color(0xFF0C0C0F),
    },
  ),
  Skin(
    id: 'explorador',
    name: 'Explorador',
    price: 40,
    palette: {
      'R': Color(0xFFC9A56B),
      'r': Color(0xFF8C6F3E),
      'S': Color(0xFFD9A07A),
      'K': Color(0xFF2A1E14),
      'B': Color(0xFF4F7942),
      'D': Color(0xFF7A5634),
      'H': Color(0xFF3B2716),
    },
  ),
  Skin(
    id: 'robot',
    name: 'Robot',
    price: 75,
    palette: {
      'R': Color(0xFF9AA5B1),
      'r': Color(0xFF5F6B78),
      'S': Color(0xFFC7D0D9),
      'K': Color(0xFF00E5FF), // ojos brillantes
      'B': Color(0xFF6C7A89),
      'D': Color(0xFF3F4A56),
      'H': Color(0xFF2A3038),
    },
  ),
  Skin(
    id: 'rana',
    name: 'Rana',
    price: 100,
    palette: {
      'R': Color(0xFF4C9A2A),
      'r': Color(0xFF2F6B18),
      'S': Color(0xFF7BC74D),
      'K': Color(0xFF14260B),
      'B': Color(0xFFE9E58A),
      'D': Color(0xFF4C9A2A),
      'H': Color(0xFF2F6B18),
    },
  ),
  Skin(
    id: 'rey',
    name: 'Rey',
    price: 150,
    head: [
      '..Y.YY.Y....',
      '..YYYYYY....',
      '..YJYYJY....',
    ],
    palette: {
      'Y': Color(0xFFFFC300), // corona
      'J': Color(0xFFE63946), // joyas
      'S': Color(0xFFF4C49A),
      'K': Color(0xFF222034),
      'B': Color(0xFF7B2CBF), // capa morada
      'D': Color(0xFF3C096C),
      'H': Color(0xFF240046),
    },
  ),
  Skin(
    id: 'dorado',
    name: 'Dorado',
    price: 300,
    palette: {
      'R': Color(0xFFFFD34E),
      'r': Color(0xFFB8860B),
      'S': Color(0xFFFFE58A),
      'K': Color(0xFF7A4E00),
      'B': Color(0xFFF2B705),
      'D': Color(0xFFC98E04),
      'H': Color(0xFF8C5E00),
    },
  ),
];

Skin skinById(String id) =>
    allSkins.firstWhere((s) => s.id == id, orElse: () => allSkins.first);

/// Dibuja un aspecto en un widget de Flutter (vista previa en la tienda).
class SkinPainter extends CustomPainter {
  SkinPainter(this.skin);
  final Skin skin;

  @override
  void paint(Canvas canvas, Size size) {
    final rows = skin.idleRows;
    final w = rows.first.length;
    final h = rows.length;
    final px = (size.width / w < size.height / h ? size.width / w : size.height / h)
        .floorToDouble();
    final ox = (size.width - px * w) / 2;
    final oy = (size.height - px * h) / 2;
    final paint = Paint()..isAntiAlias = false;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final color = skin.palette[rows[y][x]];
        if (color == null) continue;
        paint.color = color;
        canvas.drawRect(Rect.fromLTWH(ox + x * px, oy + y * px, px, px), paint);
      }
    }
  }

  @override
  bool shouldRepaint(SkinPainter oldDelegate) => oldDelegate.skin.id != skin.id;
}
