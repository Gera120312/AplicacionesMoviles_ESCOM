import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../app_controller.dart';

/// Intentos REALES de operaciones no autorizadas, ejecutados contra Firestore y el backend.
/// El resultado esperado es el rechazo del servidor; la app no oculta ni simula nada aquí.
class SeguridadScreen extends StatefulWidget {
  const SeguridadScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<SeguridadScreen> createState() => _SeguridadScreenState();
}

class _Resultado {
  _Resultado(this.prueba, this.rechazado, this.detalle);

  final String prueba;
  final bool rechazado;
  final String detalle;
}

class _SeguridadScreenState extends State<SeguridadScreen> {
  final _otroUid = TextEditingController();
  final List<_Resultado> _resultados = [];
  bool _ocupado = false;

  AppController get _c => widget.controller;

  @override
  void dispose() {
    _otroUid.dispose();
    super.dispose();
  }

  Future<void> _probar(String nombre, Future<void> Function() intento) async {
    setState(() => _ocupado = true);
    _Resultado r;
    try {
      await intento();
      r = _Resultado(nombre, false, 'El servidor ACEPTÓ la operación.');
    } on FirebaseException catch (e) {
      r = _Resultado(nombre, e.code == 'permission-denied', 'Firestore: ${e.code}');
    } on ApiException catch (e) {
      r = _Resultado(nombre, e.statusCode == 403 || e.statusCode == 401,
          'Backend: HTTP ${e.statusCode ?? '-'} · ${e.message}');
    } catch (e) {
      r = _Resultado(nombre, false, 'Error inesperado: $e');
    }
    if (mounted) {
      setState(() {
        _resultados.insert(0, r);
        _ocupado = false;
      });
    }
  }

  Future<void> _autoasignarRol() => _probar('Autoasignarse administrador en el perfil', () async {
        await FirebaseFirestore.instance.collection('users').doc(_c.uid).update({
          'role': 'admin',
          'admin': true,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });

  Future<void> _leerOtroPerfil() => _probar('Leer el perfil de otro usuario', () async {
        final uid = _otroUid.text.trim();
        if (uid.isEmpty || uid == _c.uid) throw ApiException('Escribe el UID de OTRA cuenta.');
        await FirebaseFirestore.instance.collection('users').doc(uid).get(const GetOptions(source: Source.server));
      });

  Future<void> _editarOtroPerfil() => _probar('Modificar el perfil de otro usuario', () async {
        final uid = _otroUid.text.trim();
        if (uid.isEmpty || uid == _c.uid) throw ApiException('Escribe el UID de OTRA cuenta.');
        await FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .update({'bio': 'modificado por otra cuenta', 'updatedAt': FieldValue.serverTimestamp()});
      });

  Future<void> _listarUsuarios() => _probar('Listar todos los perfiles', () async {
        await FirebaseFirestore.instance.collection('users').get(const GetOptions(source: Source.server));
      });

  Future<void> _enviarSinRol() => _probar('Enviar una notificación con el endpoint de administrador', () async {
        await _c.api.request('POST', '/admin/notifications', body: {
          'id': 'prueba-no-autorizada',
          'title': 'Intento',
          'body': 'Esto no debe enviarse',
          'mode': 'todos',
        });
      });

  Future<void> _leerHistorialEnvios() => _probar('Leer el historial de envíos (sólo admin)', () async {
        await FirebaseFirestore.instance.collection('notifications').get(const GetOptions(source: Source.server));
      });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Pruebas de autorización')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Cada botón intenta la operación contra el servidor real. Ocultar botones no es '
            'autorización: lo que cuenta es que Firestore o el backend la rechacen.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 8),
          Text('Sesión: ${_c.email} · Rol: ${_c.isAdmin ? 'Administrador' : 'Usuario'}'),
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.tonal(onPressed: _ocupado ? null : _autoasignarRol, child: const Text('Hacerme administrador')),
            FilledButton.tonal(onPressed: _ocupado ? null : _listarUsuarios, child: const Text('Listar perfiles')),
            if (!_c.isAdmin) ...[
              FilledButton.tonal(onPressed: _ocupado ? null : _enviarSinRol, child: const Text('Usar panel de envío')),
              FilledButton.tonal(onPressed: _ocupado ? null : _leerHistorialEnvios, child: const Text('Leer historial de envíos')),
            ],
          ]),
          const SizedBox(height: 16),
          TextField(
            controller: _otroUid,
            decoration: const InputDecoration(labelText: 'UID de otra cuenta', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.tonal(onPressed: _ocupado ? null : _leerOtroPerfil, child: const Text('Leer su perfil')),
            FilledButton.tonal(onPressed: _ocupado ? null : _editarOtroPerfil, child: const Text('Modificar su perfil')),
          ]),
          const SizedBox(height: 24),
          for (final r in _resultados)
            Card(
              color: r.rechazado ? scheme.secondaryContainer : scheme.errorContainer,
              child: ListTile(
                leading: Icon(r.rechazado ? Icons.block : Icons.warning_amber,
                    semanticLabel: r.rechazado ? 'Rechazado' : 'Aceptado'),
                title: Text(r.prueba),
                subtitle: Text('${r.rechazado ? 'RECHAZADO' : 'NO RECHAZADO'} · ${r.detalle}'),
              ),
            ),
        ],
      ),
    );
  }
}
