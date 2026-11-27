import 'package:flutter_test/flutter_test.dart';
import 'package:inventario_multiplataforma/models.dart';
import 'package:inventario_multiplataforma/recommender.dart';

void main() {
  test('sin favoritos ni búsquedas no hay perfil', () {
    final profile = RecommendationEngine.buildProfile(favorites: [], searches: []);
    expect(profile.isEmpty, isTrue);
  });

  test('prioriza autores de favoritos y excluye los ya guardados', () {
    final favorites = [
      Work(key: '/works/1', title: 'Dune', author: 'Frank Herbert'),
    ];
    final profile = RecommendationEngine.buildProfile(
      favorites: favorites,
      searches: ['espacio'],
    );
    final candidates = [
      Work(key: '/works/2', title: 'Children of Dune', author: 'Frank Herbert'),
      Work(key: '/works/3', title: 'Cocina mexicana', author: 'Alguien'),
      Work(key: '/works/1', title: 'Dune', author: 'Frank Herbert'),
    ];

    final ranked = RecommendationEngine.rank(
      candidates,
      profile,
      exclude: {'/works/1'},
    );

    expect(ranked.map((w) => w.key).toList(), ['/works/2']);
  });

  test('ordena por puntaje descendente', () {
    final profile = RecommendationEngine.buildProfile(
      favorites: [Work(key: '/works/1', title: 'Dune', author: 'Frank Herbert')],
      searches: ['marte'],
    );
    final candidates = [
      Work(key: '/works/5', title: 'Marte rojo', author: 'Kim Stanley Robinson'),
      Work(key: '/works/6', title: 'Hijos de Dune', author: 'Frank Herbert'),
    ];

    final ranked = RecommendationEngine.rank(candidates, profile, exclude: {});

    expect(ranked.first.key, '/works/6');
  });

  test('Work.fromJson rechaza datos malformados', () {
    expect(() => Work.fromJson({'key': 1, 'title': 'X'}), throwsFormatException);
  });
}
