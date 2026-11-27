import 'models.dart';

/// Perfil de gustos del usuario, con pesos por autor y por término.
class TasteProfile {
  TasteProfile({required this.authors, required this.terms});

  /// Autores en minúsculas -> peso.
  final Map<String, int> authors;

  /// Palabras clave en minúsculas -> peso.
  final Map<String, int> terms;

  bool get isEmpty => authors.isEmpty && terms.isEmpty;

  List<String> topAuthors(int n) => _top(authors, n);

  List<String> topTerms(int n) => _top(terms, n);

  static List<String> _top(Map<String, int> weights, int n) {
    final keys = weights.keys.toList()
      ..sort((a, b) {
        final byWeight = weights[b]!.compareTo(weights[a]!);
        return byWeight != 0 ? byWeight : a.compareTo(b);
      });
    return keys.take(n).toList();
  }
}

/// Recomendaciones con reglas reproducibles (sin modelos de IA).
///
/// Criterio:
///   +3 por cada favorito del mismo autor
///   +2 por cada palabra del título de un favorito
///   +1 por cada palabra buscada anteriormente
class RecommendationEngine {
  static const favoriteAuthorWeight = 3;
  static const favoriteTitleWeight = 2;
  static const searchTermWeight = 1;

  static const _stopwords = {
    'para', 'como', 'este', 'esta', 'desde', 'sobre', 'entre', 'pero',
    'the', 'and', 'with', 'from', 'that', 'this', 'your', 'of', 'una',
  };

  static List<String> tokens(String text) => text
      .toLowerCase()
      .split(RegExp(r'[^a-záéíóúüñ0-9]+'))
      .where((t) => t.length > 3 && !_stopwords.contains(t))
      .toList();

  static TasteProfile buildProfile({
    required List<Work> favorites,
    required List<String> searches,
  }) {
    final authors = <String, int>{};
    final terms = <String, int>{};

    for (final work in favorites) {
      for (final name in work.author.split(', ')) {
        final key = name.trim().toLowerCase();
        if (key.isNotEmpty) {
          authors[key] = (authors[key] ?? 0) + favoriteAuthorWeight;
        }
      }
      for (final term in tokens(work.title)) {
        terms[term] = (terms[term] ?? 0) + favoriteTitleWeight;
      }
    }
    for (final search in searches) {
      for (final term in tokens(search)) {
        terms[term] = (terms[term] ?? 0) + searchTermWeight;
      }
    }
    return TasteProfile(authors: authors, terms: terms);
  }

  /// Puntúa candidatos según el perfil; excluye los ya guardados en favoritos.
  static List<Work> rank(
    List<Work> candidates,
    TasteProfile profile, {
    required Set<String> exclude,
    int limit = 10,
  }) {
    final seen = <String>{};
    final scored = <MapEntry<Work, int>>[];

    for (final work in candidates) {
      if (exclude.contains(work.key) || !seen.add(work.key)) continue;
      var score = 0;
      for (final name in work.author.split(', ')) {
        score += profile.authors[name.trim().toLowerCase()] ?? 0;
      }
      for (final term in tokens(work.title).toSet()) {
        score += profile.terms[term] ?? 0;
      }
      if (score > 0) scored.add(MapEntry(work, score));
    }

    scored.sort((a, b) {
      final byScore = b.value.compareTo(a.value);
      return byScore != 0 ? byScore : a.key.title.compareTo(b.key.title);
    });
    return scored.take(limit).map((e) => e.key).toList();
  }

  static String explain(TasteProfile profile) {
    final authors = profile.topAuthors(2);
    final terms = profile.topTerms(3);
    return 'Criterio: +$favoriteAuthorWeight por cada favorito del mismo autor, '
        '+$favoriteTitleWeight por cada palabra del título de un favorito y '
        '+$searchTermWeight por cada palabra buscada. '
        'Autores principales: ${authors.isEmpty ? "ninguno" : authors.join(", ")}. '
        'Términos principales: ${terms.isEmpty ? "ninguno" : terms.join(", ")}.';
  }
}
