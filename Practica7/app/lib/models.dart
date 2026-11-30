/// Producto del inventario del usuario.
class Product {
  Product({
    required this.id,
    required this.name,
    required this.quantity,
    required this.price,
  });

  /// Los ids negativos son temporales: el producto se creó sin conexión.
  final int id;
  final String name;
  final int quantity;
  final double price;

  bool get isPending => id < 0;

  factory Product.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final name = json['name'];
    final quantity = json['quantity'];
    final price = json['price'];
    if (id is! int || name is! String || quantity is! int || price is! num) {
      throw const FormatException('Producto con datos malformados');
    }
    return Product(id: id, name: name, quantity: quantity, price: price.toDouble());
  }
}

/// Obra de la API pública de Open Library (libro o autor).
/// El mismo formato sirve para favoritos, caché y recomendaciones.
class Work {
  Work({
    required this.key,
    required this.title,
    this.author = '',
    this.year,
    this.coverId,
  });

  final String key;
  final String title;
  final String author;
  final int? year;
  final int? coverId;

  String? get coverUrl =>
      coverId == null ? null : 'https://covers.openlibrary.org/b/id/$coverId-M.jpg';

  factory Work.fromJson(Map<String, dynamic> json) {
    final key = json['key'];
    final title = json['title'];
    if (key is! String || key.isEmpty || title is! String || title.isEmpty) {
      throw const FormatException('Obra con datos malformados');
    }
    final names = json['author_name'];
    final year = json['first_publish_year'];
    final cover = json['cover_i'];
    return Work(
      key: key,
      title: title,
      author: names is List ? names.whereType<String>().join(', ') : '',
      year: year is int ? year : null,
      coverId: cover is int ? cover : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'key': key,
        'title': title,
        'author_name': author.isEmpty ? <String>[] : author.split(', '),
        'first_publish_year': year,
        'cover_i': coverId,
      };
}

/// Detalle de una obra (`GET https://openlibrary.org/works/<id>.json`).
class WorkDetail {
  WorkDetail({this.description = '', this.subjects = const []});

  final String description;
  final List<String> subjects;

  /// "description" puede venir como texto o como {"type": ..., "value": "..."}.
  factory WorkDetail.fromJson(Map<String, dynamic> json) {
    final raw = json['description'];
    final description = raw is String
        ? raw
        : (raw is Map && raw['value'] is String ? raw['value'] as String : '');
    final subjects = json['subjects'];
    return WorkDetail(
      description: description.trim(),
      subjects: subjects is List ? subjects.whereType<String>().take(12).toList() : const [],
    );
  }

  Map<String, dynamic> toJson() => {'description': description, 'subjects': subjects};
}
