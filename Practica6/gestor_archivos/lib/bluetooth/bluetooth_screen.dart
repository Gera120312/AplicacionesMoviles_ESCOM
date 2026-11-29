import 'dart:io';

import 'package:flutter/material.dart';

import '../providers/app_state.dart';
import 'consulta_web_screen.dart';
import 'transferencia_screen.dart';

/// Pestaña de funciones entre dispositivos.
class BluetoothScreen extends StatelessWidget {
  const BluetoothScreen({required this.appState, super.key});

  final AppState appState;

  Future<void> _abrirTransferencia(BuildContext context) async {
    final raiz = await appState.storage.privateRoot();
    if (!context.mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => TransferenciaScreen(carpetaPrivada: Directory(raiz.path))),
    );
    await appState.loadPrivateRoot();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Bluetooth')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Card(
            child: ListTile(
              leading: const Icon(Icons.swap_horiz, size: 36),
              title: const Text('Transferir archivos'),
              subtitle: const Text('TXT, JSON, XML y JPG por bloques con SHA-256, aceptación explícita e historial'),
              onTap: () => _abrirTransferencia(context),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: const Icon(Icons.travel_explore, size: 36),
              title: const Text('Consulta web a través de Bluetooth'),
              subtitle: const Text('B sin Internet pide recursos HTTPS a A, que sí tiene conexión'),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ConsultaWebScreen())),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Bluetooth sólo se solicita al usar estas funciones y trabaja en primer plano. '
            'Los avisos son locales (no hay notificaciones push).',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
