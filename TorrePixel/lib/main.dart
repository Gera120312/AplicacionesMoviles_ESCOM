import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'game/torre_game.dart';
import 'ui/overlays.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // El acelerómetro se interpreta en vertical, así que se bloquea la rotación.
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const TorrePixelApp());
}

class TorrePixelApp extends StatefulWidget {
  const TorrePixelApp({super.key});

  @override
  State<TorrePixelApp> createState() => _TorrePixelAppState();
}

class _TorrePixelAppState extends State<TorrePixelApp> {
  final TorreGame _game = TorreGame();
  final Map<int, double> _pointers = {};

  /// Control alternativo por toque (para emuladores sin acelerómetro):
  /// mantener presionada la mitad izquierda o derecha de la pantalla.
  void _updateTouch(double width) {
    if (_pointers.isEmpty) {
      _game.touchInput = 0;
      return;
    }
    final x = _pointers.values.last;
    _game.touchInput = x < width / 2 ? -1 : 1;
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Torre Pixel',
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: Colors.black,
        body: LayoutBuilder(
          builder: (context, constraints) => Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (e) {
              if (_game.state != GameState.playing) return;
              _pointers[e.pointer] = e.localPosition.dx;
              _updateTouch(constraints.maxWidth);
            },
            onPointerMove: (e) {
              if (!_pointers.containsKey(e.pointer)) return;
              _pointers[e.pointer] = e.localPosition.dx;
              _updateTouch(constraints.maxWidth);
            },
            onPointerUp: (e) {
              _pointers.remove(e.pointer);
              _updateTouch(constraints.maxWidth);
            },
            onPointerCancel: (e) {
              _pointers.remove(e.pointer);
              _updateTouch(constraints.maxWidth);
            },
            child: GameWidget<TorreGame>(
              game: _game,
              overlayBuilderMap: {
                'menu': (_, g) => MainMenu(game: g),
                'hud': (_, g) => Hud(game: g),
                'pause': (_, g) => PauseMenu(game: g),
                'gameOver': (_, g) => GameOverMenu(game: g),
                'shop': (_, g) => ShopMenu(game: g),
              },
            ),
          ),
        ),
      ),
    );
  }
}
