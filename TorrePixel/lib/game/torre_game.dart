import 'dart:async';
import 'dart:math';
import 'dart:ui';

import 'package:flame/components.dart';
import 'package:flame/events.dart';
import 'package:flame/game.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show KeyEventResult;
import 'package:sensors_plus/sensors_plus.dart';

import '../services/save_data.dart';
import 'components.dart';
import 'skins.dart';
import 'sprites.dart';

enum GameState { menu, playing, paused, gameOver }

/// Juego principal: un personaje que salta solo y se mueve inclinando el
/// celular (acelerómetro). Hay que subir lo más alto posible.
class TorreGame extends FlameGame with KeyboardEvents {
  /// Resolución "virtual" en píxeles de arte; Flame la escala a la pantalla.
  static const double viewW = 180;
  static const double viewH = 320;

  // Física (unidades = píxeles de arte por segundo).
  static const double gravity = 620;
  static const double jumpVelocity = -330; // altura máx ≈ 88 px
  static const double springVelocity = -560; // altura máx ≈ 250 px
  static const double maxSpeedX = 130;

  TorreGame()
      : super(camera: CameraComponent.withFixedResolution(width: viewW, height: viewH));

  late GameSprites sprites;
  final Random rng = Random();
  final SaveData save = SaveData();

  GameState state = GameState.menu;
  double time = 0;

  // Datos para la interfaz (Flutter escucha estos valores).
  final ValueNotifier<int> score = ValueNotifier(0);
  final ValueNotifier<int> coins = ValueNotifier(0);
  final ValueNotifier<int> heightMeters = ValueNotifier(0);
  final ValueNotifier<bool> tiltAvailable = ValueNotifier(false);
  bool newRecord = false;

  /// Monedas acumuladas entre partidas (para la tienda).
  final ValueNotifier<int> wallet = ValueNotifier(0);
  final ValueNotifier<String> selectedSkin = ValueNotifier('clasico');

  /// Monedas ganadas en la última partida (para mostrar en el fin de juego).
  int lastEarned = 0;

  int get highScore => save.highScore;

  // Entradas.
  double _tilt = 0;
  double touchInput = 0;
  double _keyInput = 0;
  StreamSubscription<AccelerometerEvent>? _accelSub;

  // Mundo.
  late Player player;
  final List<Platform> _platforms = [];
  final List<Coin> _coins = [];
  final List<Bat> _bats = [];
  double _nextRowY = 0;
  double _lastBatY = 0;
  double _maxHeight = 0;
  int _bonus = 0;
  double _cameraY = 0;

  double get _difficulty => (_maxHeight / 6000).clamp(0.0, 1.0);

  @override
  Color backgroundColor() => const Color(0xFF000000);

  @override
  Future<void> onLoad() async {
    sprites = await GameSprites.load();
    await save.load();
    wallet.value = save.wallet;
    selectedSkin.value = save.selected;
    world.add(Background());
    _startSensors();
    _resetWorld();
    overlays.add('menu');
  }

  // -------------------------------------------------------------------------
  // Sensores y controles
  // -------------------------------------------------------------------------

  void _startSensors() {
    try {
      _accelSub = accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval)
          .listen(_onAccel, onError: (_) {}, cancelOnError: true);
    } catch (_) {
      // Sin acelerómetro (emulador/web): se usan toques o teclado.
    }
  }

  void _onAccel(AccelerometerEvent e) {
    tiltAvailable.value = true;
    // En vertical, inclinar a la derecha da x negativo.
    var target = (-e.x / 3.5).clamp(-1.0, 1.0);
    if (target.abs() < 0.06) target = 0;
    _tilt += (target - _tilt) * 0.35; // filtro paso bajo
  }

  @override
  KeyEventResult onKeyEvent(KeyEvent event, Set<LogicalKeyboardKey> keysPressed) {
    final left = keysPressed.contains(LogicalKeyboardKey.arrowLeft) ||
        keysPressed.contains(LogicalKeyboardKey.keyA);
    final right = keysPressed.contains(LogicalKeyboardKey.arrowRight) ||
        keysPressed.contains(LogicalKeyboardKey.keyD);
    _keyInput = (right ? 1.0 : 0.0) - (left ? 1.0 : 0.0);
    return KeyEventResult.handled;
  }

  double get _input {
    if (_keyInput != 0) return _keyInput;
    if (touchInput != 0) return touchInput;
    return _tilt;
  }

  // -------------------------------------------------------------------------
  // Flujo del juego
  // -------------------------------------------------------------------------

  void startGame() {
    _resetWorld();
    state = GameState.playing;
    newRecord = false;
    overlays
      ..remove('menu')
      ..remove('gameOver')
      ..remove('pause')
      ..add('hud');
    resumeEngine();
  }

  void pauseGame() {
    if (state != GameState.playing) return;
    state = GameState.paused;
    overlays.add('pause');
    pauseEngine();
  }

  void resumeGame() {
    if (state != GameState.paused) return;
    state = GameState.playing;
    overlays.remove('pause');
    resumeEngine();
  }

  void goToMenu() {
    // Si sale a mitad de partida, igual se queda con las monedas que juntó.
    if (state == GameState.paused || state == GameState.playing) _bankCoins();
    _resetWorld();
    state = GameState.menu;
    overlays
      ..remove('hud')
      ..remove('pause')
      ..remove('gameOver')
      ..add('menu');
    resumeEngine();
  }

  Future<void> _gameOver() async {
    state = GameState.gameOver;
    HapticFeedback.heavyImpact();
    if (score.value > save.highScore) {
      save.highScore = score.value;
      newRecord = true;
    }
    await _bankCoins();
    overlays
      ..remove('hud')
      ..add('gameOver');
  }

  /// Pasa las monedas de la partida al monedero y guarda el progreso.
  Future<void> _bankCoins() {
    lastEarned = coins.value;
    save.wallet += coins.value;
    wallet.value = save.wallet;
    return save.save();
  }

  // -------------------------------------------------------------------------
  // Tienda
  // -------------------------------------------------------------------------

  void openShop() {
    overlays
      ..remove('menu')
      ..add('shop');
  }

  void closeShop() {
    overlays
      ..remove('shop')
      ..add('menu');
  }

  bool owns(Skin skin) => save.owned.contains(skin.id);

  /// Compra el aspecto si alcanza el dinero. Devuelve true si se compró.
  bool buySkin(Skin skin) {
    if (owns(skin) || save.wallet < skin.price) return false;
    save.wallet -= skin.price;
    save.owned.add(skin.id);
    wallet.value = save.wallet;
    selectSkin(skin);
    HapticFeedback.mediumImpact();
    return true;
  }

  void selectSkin(Skin skin) {
    if (!owns(skin)) return;
    save.selected = skin.id;
    selectedSkin.value = skin.id;
    save.save();
  }

  @override
  void lifecycleStateChange(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) pauseGame();
    super.lifecycleStateChange(state);
  }

  // -------------------------------------------------------------------------
  // Construcción del nivel
  // -------------------------------------------------------------------------

  void _resetWorld() {
    for (final c in [..._platforms, ..._coins, ..._bats]) {
      c.removeFromParent();
    }
    world.children.whereType<Player>().forEach((p) => p.removeFromParent());
    world.children.whereType<FloatingText>().forEach((t) => t.removeFromParent());
    _platforms.clear();
    _coins.clear();
    _bats.clear();

    _maxHeight = 0;
    _bonus = 0;
    score.value = 0;
    coins.value = 0;
    heightMeters.value = 0;
    touchInput = 0;

    // Suelo inicial.
    _addPlatform(Platform(kind: PlatformKind.ground, position: Vector2(0, 0), width: viewW));

    player = Player()..position = Vector2(viewW / 2 - 6, -14);
    player.vy = jumpVelocity;
    world.add(player);

    _cameraY = -viewH / 2 + 60;
    camera.viewfinder.position = Vector2(viewW / 2, _cameraY);

    _nextRowY = 0;
    _lastBatY = 0;
    _generateUpTo(_cameraY - viewH);
  }

  void _addPlatform(Platform p) {
    _platforms.add(p);
    world.add(p);
  }

  void _generateUpTo(double targetY) {
    while (_nextRowY > targetY) {
      _spawnRow();
    }
  }

  double _lerp(double a, double b, double t) => a + (b - a) * t;

  void _spawnRow() {
    final d = _difficulty;
    final gap = min(82.0, _lerp(30, 72, d) * (0.8 + rng.nextDouble() * 0.35));
    _nextRowY -= gap;
    final y = _nextRowY;
    final width = _lerp(38, 26, d).roundToDouble();
    final x = (rng.nextDouble() * (viewW - width)).roundToDouble();

    // Plataforma principal: siempre se puede usar (nunca se rompe).
    final r = rng.nextDouble();
    PlatformKind kind;
    if (r < 0.06 + 0.02 * d) {
      kind = PlatformKind.spring;
    } else if (r < 0.06 + 0.1 + 0.3 * d) {
      kind = PlatformKind.moving;
    } else {
      kind = PlatformKind.normal;
    }
    final speed = kind == PlatformKind.moving
        ? (_lerp(30, 70, d) * (rng.nextBool() ? 1 : -1))
        : 0.0;
    _addPlatform(Platform(kind: kind, position: Vector2(x, y), width: width, speed: speed));

    // Moneda sobre la plataforma.
    if (kind == PlatformKind.normal && rng.nextDouble() < 0.3) {
      _addCoin(Vector2(x + width / 2 - 4, y - 14));
    }

    // Plataforma de madera extra: aguanta un salto y se rompe.
    if (gap > 36 && rng.nextDouble() < 0.18 + 0.3 * d) {
      final bw = 30.0;
      final bx = (rng.nextDouble() * (viewW - bw)).roundToDouble();
      _addPlatform(Platform(
        kind: PlatformKind.breaking,
        position: Vector2(bx, (y + gap / 2).roundToDouble()),
        width: bw,
      ));
    }

    // Fila de monedas flotantes de vez en cuando.
    if (rng.nextDouble() < 0.06) {
      final cx = rng.nextDouble() * (viewW - 40);
      for (var i = 0; i < 4; i++) {
        _addCoin(Vector2(cx + i * 10, y + gap / 2 - 4));
      }
    }

    // Murciélagos a partir de ~150 m.
    if (_maxHeight > 1500 &&
        _lastBatY - y > 260 &&
        rng.nextDouble() < 0.08 + 0.15 * d) {
      _lastBatY = y;
      final bat = Bat(
        position: Vector2(rng.nextDouble() * (viewW - 14), y + gap / 2),
        speed: _lerp(25, 60, d) * (rng.nextBool() ? 1 : -1),
      );
      _bats.add(bat);
      world.add(bat);
    }
  }

  void _addCoin(Vector2 pos) {
    final c = Coin(position: pos);
    _coins.add(c);
    world.add(c);
  }

  // -------------------------------------------------------------------------
  // Ciclo principal
  // -------------------------------------------------------------------------

  @override
  void update(double dt) {
    dt = min(dt, 1 / 30);
    time += dt;
    if (state == GameState.playing) _step(dt);
    super.update(dt);
  }

  void _step(double dt) {
    final p = player;

    // Movimiento horizontal suave hacia la velocidad deseada.
    final targetVx = p.dead ? 0.0 : _input.clamp(-1.0, 1.0) * maxSpeedX;
    p.vx += (targetVx - p.vx) * min(1.0, dt * 12);
    if (p.vx.abs() > 5) p.facingLeft = p.vx < 0;

    p.vy += gravity * dt;
    final prevBottom = p.bottom;
    p.x += p.vx * dt;
    p.y += p.vy * dt;

    // Salir por un lado = entrar por el otro.
    if (p.centerX < 0) p.x += viewW;
    if (p.centerX > viewW) p.x -= viewW;

    if (!p.dead) {
      _checkPlatforms(prevBottom);
      _checkCoins();
      _checkBats();
    }

    // Cámara: solo sube, el jugador queda un poco abajo del centro.
    if (!p.dead) {
      final target = p.centerY - 30;
      if (target < _cameraY) _cameraY = target;
    }
    camera.viewfinder.position = Vector2(viewW / 2, _cameraY.roundToDouble());

    // Puntaje.
    _maxHeight = max(_maxHeight, -p.y);
    heightMeters.value = (_maxHeight / 10).floor();
    score.value = heightMeters.value + _bonus;

    // Generar arriba y limpiar abajo.
    final camTop = _cameraY - viewH / 2;
    final camBottom = _cameraY + viewH / 2;
    _generateUpTo(camTop - 80);
    _cleanup(camBottom + 60);

    // Caer fuera de la pantalla = fin.
    if (p.top > camBottom + 10) _gameOver();
  }

  void _checkPlatforms(double prevBottom) {
    final p = player;
    if (p.vy <= 0) return;
    for (final plat in _platforms) {
      if (plat.broken) continue;
      final withinX = p.right - 3 > plat.left && p.left + 3 < plat.right;
      final crossed = prevBottom <= plat.top + 1 && p.bottom >= plat.top;
      if (!withinX || !crossed) continue;

      p.y = plat.top - p.height;

      if (plat.kind == PlatformKind.breaking) {
        // La madera aguanta un solo salto y luego se rompe.
        p.vy = jumpVelocity;
        plat.breakApart();
        HapticFeedback.selectionClick();
        return;
      }

      if (plat.kind == PlatformKind.spring) {
        final sl = plat.left + plat.springX;
        final onSpring = p.right - 2 > sl && p.left + 2 < sl + 10;
        if (onSpring) {
          p.vy = springVelocity;
          plat.triggerSpring();
          HapticFeedback.mediumImpact();
          return;
        }
      }
      p.vy = jumpVelocity;
      plat.onBounce();
      return;
    }
  }

  void _checkCoins() {
    final p = player;
    for (final c in List.of(_coins)) {
      if (p.right > c.x && p.left < c.x + c.width && p.bottom > c.y && p.top < c.y + c.height) {
        _coins.remove(c);
        c.removeFromParent();
        coins.value++;
        _bonus += 1;
        world.add(FloatingText('+1', Vector2(c.x + 4, c.y)));
        HapticFeedback.selectionClick();
      }
    }
  }

  void _checkBats() {
    final p = player;
    for (final b in _bats) {
      if (b.dead) continue;
      // Cajas un poco más chicas que el sprite para ser justos.
      final hit = p.right - 2 > b.x + 2 &&
          p.left + 2 < b.x + b.width - 2 &&
          p.bottom > b.y + 1 &&
          p.top + 2 < b.y + b.height - 1;
      if (!hit) continue;
      if (p.vy > 0 && p.bottom < b.centerY + 3) {
        // Caer encima lo derrota.
        b.kill();
        p.vy = jumpVelocity * 1.1;
        _bonus += 25;
        world.add(FloatingText('+25', Vector2(b.x + 7, b.y)));
        HapticFeedback.mediumImpact();
      } else {
        p.dead = true;
        p.vy = -120;
        HapticFeedback.heavyImpact();
      }
      return;
    }
  }

  void _cleanup(double belowY) {
    bool gone(PositionComponent c) => c.y > belowY || c.isRemoved;
    _platforms.removeWhere((pl) {
      if (gone(pl)) {
        pl.removeFromParent();
        return true;
      }
      return false;
    });
    _coins.removeWhere((c) {
      if (gone(c)) {
        c.removeFromParent();
        return true;
      }
      return false;
    });
    _bats.removeWhere((b) {
      if (gone(b)) {
        b.removeFromParent();
        return true;
      }
      return false;
    });
  }

  @override
  void onRemove() {
    _accelSub?.cancel();
    super.onRemove();
  }
}
