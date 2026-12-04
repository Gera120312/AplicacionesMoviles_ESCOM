import 'package:flutter/material.dart';

import '../game/skins.dart';
import '../game/torre_game.dart';

// Estilo "pixel": letra monoespaciada, bordes gruesos y sin esquinas redondas.
const _ink = Color(0xFF1B1530);
const _gold = Color(0xFFFFD34E);
const _cream = Color(0xFFFFF6E0);

TextStyle pixelText(double size, {Color color = _cream}) => TextStyle(
      fontFamily: 'monospace',
      fontWeight: FontWeight.w900,
      fontSize: size,
      color: color,
      letterSpacing: 1.5,
      shadows: const [Shadow(color: Colors.black, offset: Offset(2, 2))],
    );

/// Texto con un ícono de moneda dorada al inicio.
class CoinText extends StatelessWidget {
  const CoinText(this.text, {super.key, required this.size, this.color = _gold});
  final String text;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.monetization_on, size: size + 2, color: color),
        SizedBox(width: size / 3),
        Text(text, style: pixelText(size, color: color)),
      ],
    );
  }
}

class PixelPanel extends StatelessWidget {
  const PixelPanel({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 28),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      decoration: BoxDecoration(
        color: _ink.withValues(alpha: 0.92),
        border: Border.all(color: _cream, width: 4),
        boxShadow: const [BoxShadow(color: Colors.black54, offset: Offset(6, 6))],
      ),
      child: child,
    );
  }
}

class PixelButton extends StatelessWidget {
  const PixelButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.color = const Color(0xFFE63946),
  });

  final String label;
  final VoidCallback onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onPressed,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 12),
        margin: const EdgeInsets.only(top: 10),
        decoration: BoxDecoration(
          color: color,
          border: Border.all(color: Colors.black, width: 3),
          boxShadow: const [BoxShadow(color: Colors.black, offset: Offset(0, 4))],
        ),
        alignment: Alignment.center,
        child: Text(label, style: pixelText(18)),
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class MainMenu extends StatelessWidget {
  const MainMenu({super.key, required this.game});
  final TorreGame game;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: PixelPanel(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('TORRE', style: pixelText(40, color: _gold)),
            Text('PIXEL', style: pixelText(40, color: _gold)),
            const SizedBox(height: 14),
            Text('RÉCORD: ${game.highScore}', style: pixelText(14)),
            const SizedBox(height: 4),
            ValueListenableBuilder<int>(
              valueListenable: game.wallet,
              builder: (_, v, _) => CoinText('$v MONEDAS', size: 14),
            ),
            const SizedBox(height: 16),
            _Tip(icon: Icons.screen_rotation, text: 'Inclina el celular para moverte'),
            _Tip(icon: Icons.unfold_more, text: 'Saltas solo: ¡sube lo más alto!'),
            _Tip(icon: Icons.warning_amber, text: 'La madera aguanta un solo salto'),
            _Tip(icon: Icons.pest_control, text: 'Pisa a los murciélagos'),
            const SizedBox(height: 8),
            PixelButton(label: 'JUGAR', onPressed: game.startGame),
            PixelButton(
              label: 'TIENDA',
              color: const Color(0xFFE09F1F),
              onPressed: game.openShop,
            ),
          ],
        ),
      ),
    );
  }
}

class _Tip extends StatelessWidget {
  const _Tip({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(icon, color: _gold, size: 18),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: pixelText(11))),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class Hud extends StatelessWidget {
  const Hud({super.key, required this.game});
  final TorreGame game;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ValueListenableBuilder<int>(
                        valueListenable: game.score,
                        builder: (_, v, _) => Text('$v', style: pixelText(30, color: _gold)),
                      ),
                      ValueListenableBuilder<int>(
                        valueListenable: game.heightMeters,
                        builder: (_, v, _) => Text('$v m', style: pixelText(13)),
                      ),
                      ValueListenableBuilder<int>(
                        valueListenable: game.coins,
                        builder: (_, v, _) => CoinText('$v', size: 13),
                      ),
                    ],
                  ),
                ),
                GestureDetector(
                  onTap: game.pauseGame,
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: _ink.withValues(alpha: 0.8),
                      border: Border.all(color: _cream, width: 3),
                    ),
                    child: const Icon(Icons.pause, color: _cream),
                  ),
                ),
              ],
            ),
            const Spacer(),
            ValueListenableBuilder<bool>(
              valueListenable: game.tiltAvailable,
              builder: (_, available, _) => available
                  ? const SizedBox.shrink()
                  : Text(
                      'Sin acelerómetro: toca izquierda / derecha',
                      textAlign: TextAlign.center,
                      style: pixelText(10),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class PauseMenu extends StatelessWidget {
  const PauseMenu({super.key, required this.game});
  final TorreGame game;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black45,
      alignment: Alignment.center,
      child: PixelPanel(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('PAUSA', style: pixelText(32, color: _gold)),
            const SizedBox(height: 10),
            PixelButton(
              label: 'CONTINUAR',
              color: const Color(0xFF2E9E5B),
              onPressed: game.resumeGame,
            ),
            PixelButton(
              label: 'MENÚ',
              color: const Color(0xFF5C6B8A),
              onPressed: game.goToMenu,
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class GameOverMenu extends StatelessWidget {
  const GameOverMenu({super.key, required this.game});
  final TorreGame game;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black45,
      alignment: Alignment.center,
      child: PixelPanel(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('¡TE CAÍSTE!', style: pixelText(28, color: const Color(0xFFFF6B6B))),
            const SizedBox(height: 14),
            if (game.newRecord)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text('★ NUEVO RÉCORD ★', style: pixelText(16, color: _gold)),
              ),
            _StatRow('PUNTOS', '${game.score.value}'),
            _StatRow('ALTURA', '${game.heightMeters.value} m'),
            _StatRow('MONEDAS GANADAS', '+${game.lastEarned}'),
            Row(
              children: [
                Text('TOTAL', style: pixelText(14)),
                const Spacer(),
                CoinText('${game.wallet.value}', size: 14),
              ],
            ),
            _StatRow('RÉCORD', '${game.highScore}'),
            const SizedBox(height: 8),
            PixelButton(label: 'REINTENTAR', onPressed: game.startGame),
            PixelButton(
              label: 'MENÚ',
              color: const Color(0xFF5C6B8A),
              onPressed: game.goToMenu,
            ),
          ],
        ),
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text(label, style: pixelText(14)),
          const Spacer(),
          Text(value, style: pixelText(14, color: _gold)),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class ShopMenu extends StatefulWidget {
  const ShopMenu({super.key, required this.game});
  final TorreGame game;

  @override
  State<ShopMenu> createState() => _ShopMenuState();
}

class _ShopMenuState extends State<ShopMenu> {
  String? _message;

  void _onTap(Skin skin) {
    final game = widget.game;
    setState(() {
      if (game.owns(skin)) {
        game.selectSkin(skin);
        _message = null;
      } else if (game.buySkin(skin)) {
        _message = '¡Compraste ${skin.name}!';
      } else {
        _message = 'Te faltan ${skin.price - game.wallet.value} monedas';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    return Container(
      color: Colors.black54,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: PixelPanel(
            child: Column(
              children: [
                Text('TIENDA', style: pixelText(30, color: _gold)),
                const SizedBox(height: 4),
                ValueListenableBuilder<int>(
                  valueListenable: game.wallet,
                  builder: (_, v, _) => CoinText('$v', size: 18),
                ),
                SizedBox(
                  height: 22,
                  child: _message == null
                      ? null
                      : Text(_message!, style: pixelText(11)),
                ),
                Expanded(
                  child: ValueListenableBuilder<String>(
                    valueListenable: game.selectedSkin,
                    builder: (_, selected, _) => GridView.count(
                      crossAxisCount: 2,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 0.82,
                      children: [
                        for (final skin in allSkins)
                          _SkinCard(
                            skin: skin,
                            owned: game.owns(skin),
                            selected: skin.id == selected,
                            affordable: game.wallet.value >= skin.price,
                            onTap: () => _onTap(skin),
                          ),
                      ],
                    ),
                  ),
                ),
                PixelButton(
                  label: 'VOLVER',
                  color: const Color(0xFF5C6B8A),
                  onPressed: game.closeShop,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SkinCard extends StatelessWidget {
  const _SkinCard({
    required this.skin,
    required this.owned,
    required this.selected,
    required this.affordable,
    required this.onTap,
  });

  final Skin skin;
  final bool owned;
  final bool selected;
  final bool affordable;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final String status;
    final Color statusColor;
    var showCoin = false;
    if (selected) {
      status = 'EN USO';
      statusColor = const Color(0xFF6EE07A);
    } else if (owned) {
      status = 'USAR';
      statusColor = _cream;
    } else {
      status = '${skin.price}';
      showCoin = true;
      statusColor = affordable ? _gold : const Color(0xFF8A8399);
    }
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF2E2650) : const Color(0xFF241D3D),
          border: Border.all(
            color: selected ? const Color(0xFF6EE07A) : const Color(0xFF4A4266),
            width: 3,
          ),
        ),
        child: Column(
          children: [
            Expanded(
              child: Opacity(
                opacity: owned || affordable ? 1 : 0.45,
                child: CustomPaint(
                  painter: SkinPainter(skin),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(skin.name.toUpperCase(), style: pixelText(11)),
            showCoin
                ? CoinText(status, size: 12, color: statusColor)
                : Text(status, style: pixelText(12, color: statusColor)),
          ],
        ),
      ),
    );
  }
}
