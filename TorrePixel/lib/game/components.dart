import 'dart:math';
import 'dart:ui' hide TextStyle;

import 'package:flame/components.dart';
import 'package:flutter/painting.dart' show TextStyle;

import 'sprites.dart';
import 'torre_game.dart';

// ---------------------------------------------------------------------------
// Jugador
// ---------------------------------------------------------------------------

/// El jugador. La física la calcula [TorreGame]; aquí solo se guarda el estado
/// y se dibuja.
class Player extends PositionComponent with HasGameReference<TorreGame> {
  Player() : super(size: Vector2(12, 14), priority: 10);

  double vx = 0;
  double vy = 0;
  bool facingLeft = false;
  bool dead = false;

  double get left => x;
  double get right => x + width;
  double get top => y;
  double get bottom => y + height;
  double get centerX => x + width / 2;
  double get centerY => y + height / 2;

  @override
  void render(Canvas canvas) {
    final frames = game.sprites.skins[game.selectedSkin.value]!;
    final sprite = vy < -60 ? frames[1] : frames[0];
    canvas.save();
    if (dead) {
      // Cae de cabeza al morir.
      canvas.translate(width / 2, height / 2);
      canvas.rotate(pi);
      canvas.translate(-width / 2, -height / 2);
    }
    if (facingLeft) {
      canvas.translate(width, 0);
      canvas.scale(-1, 1);
    }
    sprite.render(canvas, size: size, overridePaint: pixelPaint);
    canvas.restore();
  }
}

// ---------------------------------------------------------------------------
// Plataformas
// ---------------------------------------------------------------------------

enum PlatformKind { ground, normal, moving, breaking, spring }

class Platform extends PositionComponent with HasGameReference<TorreGame> {
  Platform({
    required this.kind,
    required Vector2 position,
    required double width,
    this.speed = 0,
  }) : super(position: position, size: Vector2(width, kind == PlatformKind.ground ? 40 : 6));

  final PlatformKind kind;
  double speed;
  bool broken = false;
  double _fallSpeed = 0;
  double _brokenTime = 0;
  double _springTimer = 0;
  double _squash = 0;

  /// Posición horizontal del resorte dentro de la plataforma.
  late final double springX = (width - 10) / 2;

  double get top => y;
  double get left => x;
  double get right => x + width;

  void onBounce() => _squash = 0.12;

  void triggerSpring() => _springTimer = 0.25;

  void breakApart() {
    if (broken) return;
    broken = true;
  }

  @override
  void update(double dt) {
    super.update(dt);
    if (kind == PlatformKind.moving && !broken) {
      x += speed * dt;
      if (x < 0) {
        x = 0;
        speed = speed.abs();
      } else if (x + width > TorreGame.viewW) {
        x = TorreGame.viewW - width;
        speed = -speed.abs();
      }
    }
    if (broken) {
      _brokenTime += dt;
      _fallSpeed += 500 * dt;
      y += _fallSpeed * dt;
      if (_brokenTime > 1.2) removeFromParent();
    }
    if (_springTimer > 0) _springTimer -= dt;
    if (_squash > 0) _squash -= dt;
  }

  @override
  void render(Canvas canvas) {
    final sink = _squash > 0 ? 1.0 : 0.0;
    canvas.save();
    canvas.translate(0, sink);
    switch (kind) {
      case PlatformKind.ground:
        _drawGround(canvas);
      case PlatformKind.normal:
      case PlatformKind.spring:
        _drawGrass(canvas);
      case PlatformKind.moving:
        _drawMetal(canvas);
      case PlatformKind.breaking:
        _drawWood(canvas);
    }
    canvas.restore();
    if (kind == PlatformKind.spring) {
      final sprite = _springTimer > 0 ? game.sprites.springUp : game.sprites.springDown;
      sprite.render(
        canvas,
        position: Vector2(springX, -7 + sink),
        size: Vector2(10, 7),
        overridePaint: pixelPaint,
      );
    }
  }

  static final Paint _p = Paint()..isAntiAlias = false;

  void _rect(Canvas c, double x, double y, double w, double h, int color) {
    _p.color = Color(color);
    c.drawRect(Rect.fromLTWH(x, y, w, h), _p);
  }

  void _drawGrass(Canvas c) {
    final w = width;
    _rect(c, 0, 0, w, 6, 0xFF7A4A24); // tierra
    _rect(c, 0, 5, w, 1, 0xFF4E2E14); // sombra
    _rect(c, 0, 0, w, 2, 0xFF5BBF4A); // pasto
    _rect(c, 0, 0, w, 1, 0xFF8EE36F); // brillo
    for (var i = 2.0; i < w - 2; i += 5) {
      _rect(c, i, 2, 1, 1, 0xFF3F8F33); // pasto colgando
      _rect(c, i + 2, 4, 1, 1, 0xFF5E381A); // piedritas
    }
  }

  void _drawMetal(Canvas c) {
    final w = width;
    _rect(c, 0, 0, w, 6, 0xFF5C6B8A);
    _rect(c, 0, 0, w, 1, 0xFFB6C4E0);
    _rect(c, 0, 5, w, 1, 0xFF333D52);
    for (var i = 3.0; i < w - 2; i += 7) {
      _rect(c, i, 3, 1, 1, 0xFF262E3E); // remaches
    }
    _rect(c, 0, 0, 1, 6, 0xFF333D52);
    _rect(c, w - 1, 0, 1, 6, 0xFF333D52);
  }

  void _drawWood(Canvas c) {
    final opacity = broken ? (1 - _brokenTime / 1.2).clamp(0.0, 1.0) : 1.0;
    c.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, opacity));
    final w = width;
    if (!broken) {
      _woodPiece(c, 0, w);
    } else {
      // Se parte en dos mitades que se separan.
      final spread = _brokenTime * 18;
      c.save();
      c.translate(-spread, 0);
      c.rotate(-_brokenTime * 0.6);
      _woodPiece(c, 0, w / 2);
      c.restore();
      c.save();
      c.translate(spread, 0);
      c.rotate(_brokenTime * 0.6);
      _woodPiece(c, w / 2, w / 2);
      c.restore();
    }
    c.restore();
  }

  void _woodPiece(Canvas c, double x0, double w) {
    _rect(c, x0, 0, w, 6, 0xFFB07A42);
    _rect(c, x0, 0, w, 1, 0xFFD9A066);
    _rect(c, x0, 5, w, 1, 0xFF6E4520);
    _rect(c, x0, 3, w, 1, 0xFF8F5E30); // veta
    // Grietas
    for (var i = x0 + 5; i < x0 + w - 3; i += 9) {
      _rect(c, i, 1, 1, 2, 0xFF4A2C12);
      _rect(c, i + 1, 3, 1, 2, 0xFF4A2C12);
    }
  }

  void _drawGround(Canvas c) {
    final w = width;
    _rect(c, 0, 0, w, height, 0xFF6B3F1D);
    _rect(c, 0, 0, w, 4, 0xFF5BBF4A);
    _rect(c, 0, 0, w, 1, 0xFF8EE36F);
    final rng = Random(7);
    for (var i = 0; i < 60; i++) {
      _rect(c, rng.nextInt(w.toInt()).toDouble(), 6 + rng.nextInt(32).toDouble(), 2, 1, 0xFF54301A);
    }
  }
}

// ---------------------------------------------------------------------------
// Monedas
// ---------------------------------------------------------------------------

class Coin extends PositionComponent with HasGameReference<TorreGame> {
  Coin({required Vector2 position}) : super(position: position, size: Vector2.all(8));

  double _t = Random().nextDouble();
  static const _order = [0, 1, 2, 1];

  @override
  void update(double dt) {
    super.update(dt);
    _t += dt;
  }

  @override
  void render(Canvas canvas) {
    final frame = _order[(_t * 8).floor() % _order.length];
    final bob = sin(_t * 4).roundToDouble();
    game.sprites.coin[frame].render(
      canvas,
      position: Vector2(0, bob),
      size: size,
      overridePaint: pixelPaint,
    );
  }
}

/// Texto flotante (+10, +25) que sube y desaparece.
class FloatingText extends TextComponent {
  FloatingText(String text, Vector2 position)
      : super(
          text: text,
          position: position,
          anchor: Anchor.center,
          priority: 20,
          textRenderer: TextPaint(
            style: const TextStyle(
              fontSize: 8,
              fontFamily: 'monospace',
              fontWeight: FontWeight.bold,
              color: Color(0xFFFFF3A0),
              shadows: [Shadow(color: Color(0xFF000000), offset: Offset(1, 1))],
            ),
          ),
        );

  double _life = 0;

  @override
  void update(double dt) {
    super.update(dt);
    _life += dt;
    y -= 20 * dt;
    if (_life > 0.7) removeFromParent();
  }
}

// ---------------------------------------------------------------------------
// Enemigos
// ---------------------------------------------------------------------------

class Bat extends PositionComponent with HasGameReference<TorreGame> {
  Bat({required Vector2 position, required this.speed})
      : super(position: position, size: Vector2(14, 8));

  double speed;
  bool dead = false;
  double _t = 0;
  double _fall = 0;
  late final double _baseY = y;

  double get centerY => y + height / 2;

  void kill() {
    dead = true;
    _fall = -60;
  }

  @override
  void update(double dt) {
    super.update(dt);
    _t += dt;
    if (dead) {
      _fall += 400 * dt;
      y += _fall * dt;
      if (_t > 3) removeFromParent();
      return;
    }
    x += speed * dt;
    if (x < 0) {
      x = 0;
      speed = speed.abs();
    } else if (x + width > TorreGame.viewW) {
      x = TorreGame.viewW - width;
      speed = -speed.abs();
    }
    y = _baseY + sin(_t * 3) * 6;
  }

  @override
  void render(Canvas canvas) {
    final frame = dead ? 0 : (_t * 8).floor() % 2;
    canvas.save();
    if (dead) {
      canvas.translate(width / 2, height / 2);
      canvas.scale(1, -1);
      canvas.translate(-width / 2, -height / 2);
    }
    game.sprites.bat[frame].render(canvas, size: size, overridePaint: pixelPaint);
    canvas.restore();
  }
}

// ---------------------------------------------------------------------------
// Fondo: cielo que se oscurece con la altura, nubes, estrellas y la torre.
// ---------------------------------------------------------------------------

class Background extends PositionComponent with HasGameReference<TorreGame> {
  Background() : super(size: Vector2(TorreGame.viewW, TorreGame.viewH), priority: -100);

  final List<Offset> _stars = [];
  final List<Offset> _clouds = [];
  static final Paint _p = Paint()..isAntiAlias = false;

  @override
  Future<void> onLoad() async {
    final rng = Random(42);
    for (var i = 0; i < 45; i++) {
      _stars.add(Offset(rng.nextInt(180).toDouble(), rng.nextInt(320).toDouble()));
    }
    for (var i = 0; i < 6; i++) {
      _clouds.add(Offset(rng.nextInt(200).toDouble() - 20, i * 55.0 + rng.nextInt(20)));
    }
  }

  @override
  void update(double dt) {
    super.update(dt);
    final cam = game.camera.viewfinder.position;
    position = Vector2(cam.x - TorreGame.viewW / 2, cam.y - TorreGame.viewH / 2);
  }

  void _rect(Canvas c, double x, double y, double w, double h, Color color) {
    _p.color = color;
    c.drawRect(Rect.fromLTWH(x, y, w, h), _p);
  }

  @override
  void render(Canvas canvas) {
    final camY = game.camera.viewfinder.position.y;
    // 0 en el suelo, 1 a ~800 m de altura.
    final t = (-camY / 8000).clamp(0.0, 1.0);

    // Cielo en franjas (degradado pixelado).
    const bands = 10;
    for (var i = 0; i < bands; i++) {
      final k = (t + i / bands * 0.25).clamp(0.0, 1.0);
      final color = _skyColor(k);
      _rect(canvas, 0, i * height / bands, width, height / bands + 1, color);
    }

    // Estrellas (aparecen al subir), con paralaje.
    if (t > 0.15) {
      final alpha = ((t - 0.15) / 0.4).clamp(0.0, 1.0);
      final offset = (-camY * 0.1) % height;
      for (var i = 0; i < _stars.length; i++) {
        final s = _stars[i];
        final y = (s.dy + offset) % height;
        final twinkle = (i + (game.time * 2).floor()) % 7 == 0 ? 0.4 : 1.0;
        _rect(canvas, s.dx, y, 1, 1, Color.fromRGBO(255, 255, 255, alpha * twinkle));
      }
    }

    // Torre de ladrillo al fondo (paralaje lento).
    _drawTower(canvas, camY, t);

    // Nubes (desaparecen al llegar al espacio).
    final cloudAlpha = (1 - t * 2.2).clamp(0.0, 1.0);
    if (cloudAlpha > 0) {
      final offset = (-camY * 0.35) % (height + 40);
      for (var i = 0; i < _clouds.length; i++) {
        final c = _clouds[i];
        final x = (c.dx + game.time * (4 + i)) % (width + 40) - 30;
        final y = (c.dy + offset) % (height + 40) - 20;
        _drawCloud(canvas, x, y, Color.fromRGBO(255, 255, 255, 0.85 * cloudAlpha));
      }
    }
  }

  Color _skyColor(double k) {
    const a = Color(0xFF7FD3FF); // día
    const b = Color(0xFF6A5ACD); // atardecer
    const c = Color(0xFF120B2E); // espacio
    if (k < 0.5) return Color.lerp(a, b, k / 0.5)!;
    return Color.lerp(b, c, (k - 0.5) / 0.5)!;
  }

  void _drawTower(Canvas canvas, double camY, double t) {
    const towerW = 100.0;
    const left = (TorreGame.viewW - towerW) / 2;
    const brickH = 6.0;
    const brickW = 12.0;
    final shade = Color.lerp(const Color(0xFF9C8A7A), const Color(0xFF3A3150), t)!
        .withValues(alpha: 0.45);
    final mortar = Color.lerp(const Color(0xFF7A6A5C), const Color(0xFF241E36), t)!
        .withValues(alpha: 0.45);
    final windowColor = Color.lerp(const Color(0xFF3B2F4A), const Color(0xFFFFD27A), t)!
        .withValues(alpha: 0.55);

    _rect(canvas, left, 0, towerW, height, mortar);
    // Fila n del muro está en y = n*brickH (mundo con paralaje 0.5).
    final parallaxTop = camY * 0.5 - height / 2;
    final firstRow = (parallaxTop / brickH).floor() - 1;
    final rows = (height / brickH).ceil() + 3;
    for (var r = 0; r < rows; r++) {
      final rowIndex = firstRow + r;
      final y = rowIndex * brickH - parallaxTop;
      final shift = rowIndex.isEven ? 0.0 : brickW / 2;
      for (var bx = -brickW; bx < towerW; bx += brickW) {
        final x0 = max(0.0, bx + shift);
        final x1 = min(towerW, bx + shift + brickW - 1);
        if (x1 <= x0) continue;
        _rect(canvas, left + x0, y, x1 - x0, brickH - 1, shade);
      }
      // Ventanas cada 9 filas.
      if (rowIndex % 9 == 0) {
        for (final wx in [20.0, 72.0]) {
          _rect(canvas, left + wx, y - brickH * 2, 8, brickH * 3 - 1, windowColor);
        }
      }
    }
  }

  void _drawCloud(Canvas c, double x, double y, Color color) {
    _rect(c, x + 6, y, 14, 4, color);
    _rect(c, x + 2, y + 3, 26, 5, color);
    _rect(c, x, y + 7, 32, 4, color);
  }
}
