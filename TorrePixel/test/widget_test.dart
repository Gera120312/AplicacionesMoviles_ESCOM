import 'package:flutter_test/flutter_test.dart';
import 'package:torre_pixel/game/skins.dart';
import 'package:torre_pixel/game/sprites.dart';

void main() {
  testWidgets('Los sprites pixel art se generan con el tamaño correcto', (tester) async {
    await tester.runAsync(() async {
      final sprites = await GameSprites.load();
      for (final skin in allSkins) {
        final idle = sprites.skins[skin.id]!.first;
        expect(idle.srcSize.x, 12, reason: skin.id);
        expect(idle.srcSize.y, 14, reason: skin.id);
      }
      expect(sprites.coin.length, 3);
      expect(sprites.bat.first.srcSize.x, 14);
    });
  });
}
