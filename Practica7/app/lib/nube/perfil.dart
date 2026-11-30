import 'package:cloud_firestore/cloud_firestore.dart';

/// Perfil del usuario en Firestore (`users/{uid}`). Sólo contiene los campos que el usuario
/// puede editar; el rol NO está aquí (es un custom claim que asigna el backend).
class Perfil {
  const Perfil({required this.displayName, this.career = '', this.bio = ''});

  final String displayName;
  final String career;
  final String bio;

  static const maxNombre = 40;
  static const maxCarrera = 60;
  static const maxBio = 200;

  factory Perfil.desdeMapa(Map<String, dynamic>? m) => Perfil(
        displayName: (m?['displayName'] as String?) ?? '',
        career: (m?['career'] as String?) ?? '',
        bio: (m?['bio'] as String?) ?? '',
      );

  /// Valida igual que las reglas de Firestore, para avisar antes de enviar.
  String? validar() {
    if (displayName.trim().isEmpty) return 'El nombre es obligatorio.';
    if (displayName.length > maxNombre) return 'El nombre admite máximo $maxNombre caracteres.';
    if (career.length > maxCarrera) return 'La carrera admite máximo $maxCarrera caracteres.';
    if (bio.length > maxBio) return 'La descripción admite máximo $maxBio caracteres.';
    return null;
  }

  Map<String, dynamic> camposEditables() => {
        'displayName': displayName.trim(),
        'career': career.trim(),
        'bio': bio.trim(),
      };
}

class PerfilRepositorio {
  PerfilRepositorio({FirebaseFirestore? db}) : _db = db ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> _ref(String uid) => _db.collection('users').doc(uid);

  Stream<DocumentSnapshot<Map<String, dynamic>>> observar(String uid) =>
      _ref(uid).snapshots(includeMetadataChanges: true);

  /// Crea el perfil la primera vez que la cuenta inicia sesión.
  Future<void> asegurar(String uid, String nombre) async {
    final ref = _ref(uid);
    final snap = await ref.get();
    if (snap.exists) return;
    final limpio = nombre.trim().isEmpty ? 'Usuario' : nombre.trim();
    await ref.set({
      'displayName': limpio.length > Perfil.maxNombre ? limpio.substring(0, Perfil.maxNombre) : limpio,
      'career': '',
      'bio': '',
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Nombre visible guardado en el perfil (o null si no se pudo leer).
  Future<String?> nombre(String uid) async {
    try {
      final n = (await _ref(uid).get()).data()?['displayName'];
      return n is String && n.trim().isNotEmpty ? n : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> guardar(String uid, Perfil p) =>
      _ref(uid).update({...p.camposEditables(), 'updatedAt': FieldValue.serverTimestamp()});
}
