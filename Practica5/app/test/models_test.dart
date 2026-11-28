import 'package:flutter_test/flutter_test.dart';
import 'package:inventario_multiplataforma/models.dart';

void main() {
  group('Work.fromJson', () {
    test('lee un documento real de Open Library', () {
      final w = Work.fromJson({
        'key': '/works/OL893415W',
        'title': 'Dune',
        'author_name': ['Frank Herbert'],
        'first_publish_year': 1965,
        'cover_i': 11481354,
      });
      expect(w.author, 'Frank Herbert');
      expect(w.year, 1965);
      expect(w.coverUrl, contains('11481354'));
    });

    test('rechaza datos malformados con FormatException (no cierra la app)', () {
      expect(() => Work.fromJson({'title': 'Sin clave'}), throwsFormatException);
      expect(() => Work.fromJson({'key': '/works/OL1W', 'title': 42}), throwsFormatException);
    });

    test('tolera campos opcionales con tipo incorrecto', () {
      final w = Work.fromJson({
        'key': '/works/OL1W',
        'title': 'X',
        'author_name': 'no es lista',
        'first_publish_year': '1999',
      });
      expect(w.author, '');
      expect(w.year, isNull);
    });
  });

  group('WorkDetail.fromJson', () {
    test('description como texto o como objeto {value}', () {
      expect(WorkDetail.fromJson({'description': 'Hola'}).description, 'Hola');
      expect(
        WorkDetail.fromJson({
          'description': {'type': '/type/text', 'value': 'Mundo'},
        }).description,
        'Mundo',
      );
    });

    test('ida y vuelta por JSON (caché offline)', () {
      final d = WorkDetail(description: 'D', subjects: ['Ciencia ficción', 'Desierto']);
      final back = WorkDetail.fromJson(d.toJson());
      expect(back.description, 'D');
      expect(back.subjects, ['Ciencia ficción', 'Desierto']);
    });

    test('sin campos devuelve valores vacíos', () {
      final d = WorkDetail.fromJson({'subjects': 'x'});
      expect(d.description, '');
      expect(d.subjects, isEmpty);
    });
  });
}
