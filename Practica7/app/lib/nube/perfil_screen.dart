import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../api/api_client.dart';
import '../app_controller.dart';
import 'perfil.dart';
import 'push_service.dart';
import 'seguridad_screen.dart';
import 'temas.dart';

/// Perfil (Firestore), rol (custom claim), notificaciones, dispositivos y tema.
class PerfilScreen extends StatefulWidget {
  const PerfilScreen({super.key, required this.controller, required this.tema});

  final AppController controller;
  final TemaController tema;

  @override
  State<PerfilScreen> createState() => _PerfilScreenState();
}

class _PerfilScreenState extends State<PerfilScreen> with WidgetsBindingObserver {
  final _formKey = GlobalKey<FormState>();
  final _nombre = TextEditingController();
  final _carrera = TextEditingController();
  final _bio = TextEditingController();
  bool _cargado = false;
  bool _guardando = false;
  String? _mensaje;
  Future<List<dynamic>>? _dispositivos;

  AppController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _dispositivos = _cargarDispositivos();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _nombre.dispose();
    _carrera.dispose();
    _bio.dispose();
    super.dispose();
  }

  /// Al volver de Ajustes se relee el permiso (pudo concederse o revocarse).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _c.push.actualizarPermiso();
  }

  Future<List<dynamic>> _cargarDispositivos() async {
    final data = await _c.api.request('GET', '/devices');
    return data is Map && data['devices'] is List ? data['devices'] as List : const [];
  }

  Future<void> _guardar() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final p = Perfil(displayName: _nombre.text, career: _carrera.text, bio: _bio.text);
    final error = p.validar();
    if (error != null) {
      setState(() => _mensaje = error);
      return;
    }
    setState(() {
      _guardando = true;
      _mensaje = null;
    });
    try {
      // Sin red, Firestore guarda el cambio localmente y lo sube al reconectar.
      await _c.perfiles.guardar(_c.uid!, p).timeout(const Duration(seconds: 8), onTimeout: () {});
      _c.actualizarNombre(p.displayName.trim());
      setState(() => _mensaje = 'Perfil guardado.');
    } on FirebaseException catch (e) {
      setState(() => _mensaje = 'Firestore rechazó el cambio (${e.code}).');
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  Future<void> _refrescarRol() async {
    try {
      final admin = await _c.refrescarRol();
      if (mounted) setState(() => _mensaje = admin ? 'Rol actualizado: administrador.' : 'Rol actualizado: usuario.');
    } on ApiException catch (e) {
      if (mounted) setState(() => _mensaje = e.message);
    }
  }

  Future<void> _activarNotificaciones() async {
    final push = _c.push;
    final estado = await push.solicitarPermiso();
    if (estado == EstadoPermiso.concedido || estado == EstadoPermiso.provisional) {
      await push.alIniciarSesion();
      setState(() => _dispositivos = _cargarDispositivos());
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = _c.uid!;
    return Scaffold(
      appBar: AppBar(title: const Text('Perfil')),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _c.perfiles.observar(uid),
        builder: (context, snap) {
          if (snap.hasData && !_cargado && snap.data!.exists) {
            final p = Perfil.desdeMapa(snap.data!.data());
            _nombre.text = p.displayName;
            _carrera.text = p.career;
            _bio.text = p.bio;
            _cargado = true;
          }
          final cache = snap.data?.metadata.isFromCache ?? false;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _seccion(context, 'Cuenta'),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(_c.isAdmin ? Icons.shield : Icons.person),
                title: Text(_c.email ?? '(sin correo)'),
                subtitle: SelectableText('UID: $uid\nRol: ${_c.isAdmin ? 'Administrador' : 'Usuario'} · '
                    'Acceso: ${_c.provider == 'google' ? 'Google' : 'Correo y contraseña'}'),
                isThreeLine: true,
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _refrescarRol,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Actualizar rol'),
                ),
              ),
              const SizedBox(height: 16),
              _seccion(context, 'Datos del perfil'),
              if (cache) const Text('Sin conexión: datos guardados en el teléfono.'),
              Form(
                key: _formKey,
                child: Column(children: [
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _nombre,
                    maxLength: Perfil.maxNombre,
                    decoration: const InputDecoration(labelText: 'Nombre visible', border: OutlineInputBorder()),
                    validator: (v) => (v ?? '').trim().isEmpty ? 'Obligatorio' : null,
                  ),
                  TextFormField(
                    controller: _carrera,
                    maxLength: Perfil.maxCarrera,
                    decoration: const InputDecoration(labelText: 'Carrera', border: OutlineInputBorder()),
                  ),
                  TextFormField(
                    controller: _bio,
                    maxLength: Perfil.maxBio,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Descripción', border: OutlineInputBorder()),
                  ),
                ]),
              ),
              Row(children: [
                FilledButton(
                  onPressed: _guardando || !_cargado ? null : _guardar,
                  child: const Text('Guardar perfil'),
                ),
                const SizedBox(width: 12),
                if (_mensaje != null)
                  Expanded(child: Semantics(liveRegion: true, child: Text(_mensaje!))),
              ]),
              const SizedBox(height: 24),
              _seccion(context, 'Notificaciones'),
              _Notificaciones(push: _c.push, onActivar: _activarNotificaciones, onRenovar: () async {
                await _c.push.renovarToken();
                setState(() => _dispositivos = _cargarDispositivos());
              }),
              const SizedBox(height: 8),
              Text('Dispositivos registrados en esta cuenta', style: Theme.of(context).textTheme.titleSmall),
              FutureBuilder<List<dynamic>>(
                future: _dispositivos,
                builder: (context, s) {
                  if (s.hasError) return Text('No se pudo consultar: ${s.error}');
                  if (!s.hasData) return const LinearProgressIndicator();
                  if (s.data!.isEmpty) return const Text('Ninguno.');
                  return Column(children: [
                    for (final d in s.data!)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(d['platform'] == 'ios' ? Icons.phone_iphone : Icons.phone_android),
                        title: Text('${d['platform']} · ${'${d['id']}'.substring(0, 8)}…'),
                        subtitle: Text('Actualizado: ${d['updatedAt'] ?? ''}'),
                      ),
                  ]);
                },
              ),
              const SizedBox(height: 24),
              _seccion(context, 'Apariencia'),
              ListenableBuilder(
                listenable: widget.tema,
                builder: (context, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SegmentedButton<Paleta>(
                      segments: [
                        for (final p in Paleta.values)
                          ButtonSegment(value: p, label: Text(p.nombre), icon: Icon(Icons.circle, color: p.color)),
                      ],
                      selected: {widget.tema.paleta},
                      onSelectionChanged: (s) => widget.tema.cambiarPaleta(s.first),
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<ThemeMode>(
                      segments: const [
                        ButtonSegment(value: ThemeMode.system, label: Text('Sistema'), icon: Icon(Icons.brightness_auto)),
                        ButtonSegment(value: ThemeMode.light, label: Text('Claro'), icon: Icon(Icons.light_mode)),
                        ButtonSegment(value: ThemeMode.dark, label: Text('Oscuro'), icon: Icon(Icons.dark_mode)),
                      ],
                      selected: {widget.tema.modo},
                      onSelectionChanged: (s) => widget.tema.cambiarModo(s.first),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              _seccion(context, 'Pruebas de autorización'),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.gpp_maybe),
                title: const Text('Intentar operaciones no autorizadas'),
                subtitle: const Text('Autoasignarse el rol, leer otro perfil, usar el panel de envío'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => SeguridadScreen(controller: _c)),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _seccion(BuildContext context, String t) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Semantics(
          header: true,
          child: Text(t, style: Theme.of(context).textTheme.titleMedium?.copyWith(color: Theme.of(context).colorScheme.primary)),
        ),
      );
}

class _Notificaciones extends StatelessWidget {
  const _Notificaciones({required this.push, required this.onActivar, required this.onRenovar});

  final PushService push;
  final Future<void> Function() onActivar;
  final Future<void> Function() onRenovar;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: push,
      builder: (context, _) {
        final estado = switch (push.permiso) {
          EstadoPermiso.concedido => 'Permitidas',
          EstadoPermiso.provisional => 'Permitidas (provisional)',
          EstadoPermiso.denegado => 'Denegadas por el usuario',
          EstadoPermiso.noDisponible => 'No disponibles (modo emuladores, FCM no tiene emulador)',
          EstadoPermiso.desconocido => 'Sin decidir',
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Permiso: $estado'),
            Text('Token FCM: ${push.tokenRegistrado == null ? 'sin registrar' : 'registrado (${push.tokenRegistrado!.substring(0, 12)}…)'}'),
            if (push.ultimaRenovacion != null) Text('Última renovación: ${push.ultimaRenovacion}'),
            if (push.ultimoError != null) Text(push.ultimoError!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (push.permiso == EstadoPermiso.desconocido)
                FilledButton.icon(onPressed: onActivar, icon: const Icon(Icons.notifications_active), label: const Text('Activar notificaciones')),
              if (push.permiso == EstadoPermiso.denegado)
                FilledButton.icon(
                  onPressed: () => openAppSettings(),
                  icon: const Icon(Icons.settings),
                  label: const Text('Abrir ajustes'),
                ),
              if (push.disponible)
                OutlinedButton.icon(onPressed: onRenovar, icon: const Icon(Icons.autorenew), label: const Text('Renovar token')),
            ]),
          ],
        );
      },
    );
  }
}
