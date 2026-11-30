/// Decide qué hacer cuando llega o se abre una notificación push (lógica pura, probada).
///
/// La carga de datos sólo trae `tipo`, `nid` (ID estable del aviso) y `uid` (destinatario).
/// Antes de navegar se valida el formato del ID y que la sesión actual sea la del destinatario;
/// después la pantalla de detalle lee el aviso de Firestore, donde las reglas vuelven a exigir
/// que el documento pertenezca al usuario.
enum TipoApertura { abrir, sinSesion, otraCuenta, invalida }

class Apertura {
  const Apertura(this.tipo, {this.nid, this.uid});

  final TipoApertura tipo;
  final String? nid;
  final String? uid;

  String get mensaje => switch (tipo) {
        TipoApertura.abrir => 'Abriendo aviso',
        TipoApertura.sinSesion => 'Inicia sesión para ver el aviso.',
        TipoApertura.otraCuenta =>
          'El aviso es para otra cuenta. No se muestra en esta sesión.',
        TipoApertura.invalida => 'La notificación no tiene un aviso válido.',
      };
}

final _idValido = RegExp(r'^[A-Za-z0-9_-]{8,64}$');

Apertura decidirApertura(Map<String, dynamic> datos, String? uidActual) {
  final tipo = datos['tipo'];
  final nid = datos['nid'];
  final uid = datos['uid'];
  if (tipo != 'aviso' || nid is! String || !_idValido.hasMatch(nid) || uid is! String || uid.isEmpty) {
    return const Apertura(TipoApertura.invalida);
  }
  if (uidActual == null) return Apertura(TipoApertura.sinSesion, nid: nid, uid: uid);
  if (uid != uidActual) return Apertura(TipoApertura.otraCuenta, nid: nid, uid: uid);
  return Apertura(TipoApertura.abrir, nid: nid, uid: uid);
}
