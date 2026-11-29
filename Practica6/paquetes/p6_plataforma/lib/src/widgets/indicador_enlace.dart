import 'package:flutter/material.dart';
import 'package:p6_core/p6_core.dart';

/// Chip accesible con el estado del enlace Bluetooth.
class IndicadorEnlace extends StatelessWidget {
  const IndicadorEnlace({required this.estado, this.rol, this.remoto, super.key});

  final EstadoEnlace estado;
  final RolEnlace? rol;
  final String? remoto;

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    final (IconData icono, Color color) = switch (estado) {
      EstadoEnlace.conectado => (Icons.bluetooth_connected, Colors.green.shade700),
      EstadoEnlace.anunciando || EstadoEnlace.buscando || EstadoEnlace.conectando => (Icons.bluetooth_searching, esquema.primary),
      EstadoEnlace.sinPermiso || EstadoEnlace.error => (Icons.error_outline, esquema.error),
      EstadoEnlace.bluetoothApagado || EstadoEnlace.noDisponible => (Icons.bluetooth_disabled, esquema.error),
      _ => (Icons.bluetooth, esquema.outline),
    };
    final rolTexto = switch (rol) {
      RolEnlace.anfitrion => 'Anfitrión · ',
      RolEnlace.cliente => 'Cliente · ',
      null => '',
    };
    final texto = '$rolTexto${estado.etiqueta}${remoto != null && estado.conectado ? ' con $remoto' : ''}';
    return Semantics(
      liveRegion: true,
      label: 'Estado Bluetooth: $texto',
      child: ExcludeSemantics(
        child: Chip(
          avatar: Icon(icono, color: color, size: 20),
          label: Text(texto, overflow: TextOverflow.ellipsis),
          side: BorderSide(color: color.withValues(alpha: 0.6)),
        ),
      ),
    );
  }
}
