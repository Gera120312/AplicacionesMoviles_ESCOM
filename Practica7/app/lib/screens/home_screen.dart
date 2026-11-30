import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../nube/apertura.dart';
import '../nube/bandeja_screen.dart';
import '../nube/perfil_screen.dart';
import '../nube/temas.dart';
import 'admin_screen.dart';
import 'favorites_tab.dart';
import 'products_tab.dart';
import 'recommendations_tab.dart';
import 'search_tab.dart';

/// Pantalla principal. Pestañas de la Práctica 5 + "Avisos" (Práctica 7).
/// Aquí se atienden los mensajes push: en primer plano se muestra un aviso dentro de la app; al
/// tocar una notificación se valida el ID y la sesión antes de navegar.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller, required this.tema});

  final AppController controller;
  final TemaController tema;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _tabAvisos = 4;
  int _index = 0;
  final List<StreamSubscription<RemoteMessage>> _subs = [];

  AppController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _subs.add(_c.push.entrantes.listen(_enPrimerPlano));
    _subs.add(_c.push.aperturas.listen((_) => _atenderApertura()));
    // Notificación que abrió la app (detenida) o que se tocó sin sesión iniciada.
    WidgetsBinding.instance.addPostFrameCallback((_) => _atenderApertura());
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  void _avisar(String texto, {SnackBarAction? accion, int segundos = 6}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(texto), action: accion, duration: Duration(seconds: segundos)));
  }

  /// App en primer plano: Android no muestra la notificación del sistema, así que se avisa en
  /// la interfaz. El título se lee de la bandeja (Firestore), no de la carga del mensaje.
  Future<void> _enPrimerPlano(RemoteMessage m) async {
    final a = decidirApertura(m.data, _c.uid);
    if (a.tipo != TipoApertura.abrir) {
      if (a.tipo == TipoApertura.otraCuenta) _avisar(a.mensaje);
      return;
    }
    String titulo = 'Aviso nuevo';
    try {
      final doc = await FirebaseFirestore.instance.collection('users').doc(_c.uid).collection('inbox').doc(a.nid).get();
      titulo = '${doc.data()?['title'] ?? titulo}';
    } catch (_) {}
    _avisar('Nuevo aviso: $titulo', accion: SnackBarAction(label: 'Ver', onPressed: () => _abrir(a.nid!)));
  }

  void _atenderApertura() {
    final m = _c.push.tomarMensajeInicial();
    if (m == null || !mounted) return;
    final a = decidirApertura(m.data, _c.uid);
    switch (a.tipo) {
      case TipoApertura.abrir:
        _abrir(a.nid!);
      case TipoApertura.otraCuenta:
      case TipoApertura.invalida:
      case TipoApertura.sinSesion:
        setState(() => _index = _tabAvisos);
        _avisar(a.mensaje, segundos: 10);
    }
  }

  void _abrir(String nid) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() => _index = _tabAvisos);
    abrirAviso(context, _c.uid!, nid);
  }

  Future<void> _confirmLogout() async {
    final pending = _c.pending;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cerrar sesión'),
        content: Text(
          pending > 0
              ? 'Tienes $pending cambio(s) sin sincronizar. Se subirán la próxima vez '
                  'que inicies sesión con esta cuenta. Este teléfono dejará de recibir tus avisos. ¿Continuar?'
              : 'Este teléfono dejará de recibir tus avisos. ¿Cerrar sesión?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Cerrar sesión')),
        ],
      ),
    );
    if (ok == true) await _c.logout();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: Text('Hola, ${_c.username ?? ""}', overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(
              tooltip: 'Sincronizar',
              onPressed: _c.syncing ? null : () => _c.sync(),
              icon: _c.syncing
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.sync),
            ),
            if (_c.isAdmin)
              IconButton(
                tooltip: 'Administración',
                icon: const Icon(Icons.admin_panel_settings),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => AdminScreen(controller: _c)),
                ),
              ),
            IconButton(
              tooltip: 'Perfil',
              icon: const Icon(Icons.account_circle),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => PerfilScreen(controller: _c, tema: widget.tema)),
              ),
            ),
            IconButton(tooltip: 'Cerrar sesión', icon: const Icon(Icons.logout), onPressed: _confirmLogout),
          ],
        ),
        body: Column(
          children: [
            _StatusBanner(controller: _c),
            Expanded(
              child: IndexedStack(
                index: _index,
                children: [
                  ProductsTab(controller: _c),
                  SearchTab(controller: _c),
                  FavoritesTab(controller: _c),
                  RecommendationsTab(controller: _c),
                  BandejaTab(controller: _c),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: (i) => setState(() => _index = i),
          destinations: [
            const NavigationDestination(icon: Icon(Icons.inventory_2_outlined), label: 'Inventario'),
            const NavigationDestination(icon: Icon(Icons.search), label: 'Buscar'),
            const NavigationDestination(icon: Icon(Icons.favorite_border), label: 'Favoritos'),
            const NavigationDestination(icon: Icon(Icons.auto_awesome), label: 'Para ti'),
            NavigationDestination(icon: _IconoAvisos(uid: _c.uid!), label: 'Avisos'),
          ],
        ),
      ),
    );
  }
}

/// Icono con el número de avisos sin leer (desde la caché/servidor de Firestore).
class _IconoAvisos extends StatelessWidget {
  const _IconoAvisos({required this.uid});

  final String uid;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('inbox')
          .where('readAt', isNull: true)
          .snapshots(),
      builder: (context, snap) {
        final n = snap.data?.size ?? 0;
        return Badge(
          isLabelVisible: n > 0,
          label: Text('$n'),
          child: Icon(Icons.notifications_outlined, semanticLabel: n > 0 ? '$n avisos sin leer' : null),
        );
      },
    );
  }
}

/// Indica conexión, cambios pendientes y última sincronización (Práctica 5).
class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final scheme = Theme.of(context).colorScheme;
        final c = controller;
        final color = c.online ? scheme.secondaryContainer : scheme.errorContainer;
        final net = c.online ? 'En línea' : 'Sin conexión: mostrando datos guardados';
        final last = c.lastSync == null ? 'Sin sincronizar' : 'Última sincronización: ${_fmt(c.lastSync!)}';
        final msg = (c.lastMessage ?? '').isEmpty ? '' : '\n${c.lastMessage}';
        return Container(
          width: double.infinity,
          color: color,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            '$net · ${c.pending} pendiente(s) · $last$msg',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: c.online ? scheme.onSecondaryContainer : scheme.onErrorContainer,
                ),
          ),
        );
      },
    );
  }

  static String _fmt(String iso) {
    final d = DateTime.tryParse(iso)?.toLocal();
    if (d == null) return iso;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)} ${two(d.hour)}:${two(d.minute)}';
  }
}
