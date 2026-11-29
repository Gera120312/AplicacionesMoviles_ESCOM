import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:p6_core/p6_core.dart';
import 'package:p6_plataforma/p6_plataforma.dart';

import 'transferencia_controller.dart';

String formatoBytes(int b) => b < 1024
    ? '$b B'
    : b < 1024 * 1024
    ? '${(b / 1024).toStringAsFixed(1)} KB'
    : '${(b / 1024 / 1024).toStringAsFixed(2)} MB';

String _fecha(DateTime t) =>
    '${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')} '
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

class TransferenciaScreen extends StatefulWidget {
  const TransferenciaScreen({required this.carpetaPrivada, this.enlacePrueba, super.key});

  final Directory carpetaPrivada;
  final Enlace? enlacePrueba;

  @override
  State<TransferenciaScreen> createState() => _TransferenciaScreenState();
}

class _TransferenciaScreenState extends State<TransferenciaScreen> {
  late final TransferenciaController c;
  bool corromper = false;

  @override
  void initState() {
    super.initState();
    c = TransferenciaController(carpetaPrivada: widget.carpetaPrivada, enlacePrueba: widget.enlacePrueba)
      ..decidir = _decidir
      ..addListener(() {
        if (mounted) setState(() {});
      });
    c.cargar().then((_) {
      if (mounted && c.temporalesLimpiados > 0) {
        _aviso('Se descartaron ${c.temporalesLimpiados} recepciones incompletas de una sesión anterior.');
      }
    });
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  void _aviso(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  /// Aceptación explícita del receptor con los metadatos de la oferta.
  Future<bool> _decidir(MetadatosArchivo m, String? dispositivo) async {
    if (!mounted) return false;
    final r = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Archivo entrante'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('De: ${dispositivo ?? 'dispositivo desconocido'}'),
            Text('Nombre: ${ValidadorArchivo.nombreSeguro(m.nombre, m.tipo)}'),
            Text('Tipo: ${m.tipo.toUpperCase()} (${m.mime})'),
            Text('Tamaño: ${formatoBytes(m.longitud)} en ${m.bloques} bloques'),
            Text('SHA-256: ${m.sha256.substring(0, 16)}…', style: const TextStyle(fontFamily: 'monospace')),
            const SizedBox(height: 8),
            const Text('Se guardará primero en un temporal privado y sólo se conservará si la suma coincide.'),
          ],
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Rechazar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Aceptar')),
        ],
      ),
    );
    return r ?? false;
  }

  Future<void> _elegirArchivo() async {
    final origen = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Wrap(
          children: <Widget>[
            ListTile(
              leading: const Icon(Icons.folder_special),
              title: const Text('De mis archivos (almacenamiento privado)'),
              onTap: () => Navigator.pop(context, 'propio'),
            ),
            ListTile(
              leading: const Icon(Icons.file_open),
              title: const Text('Elegir con el selector del sistema'),
              subtitle: const Text('Sólo el archivo que autorices'),
              onTap: () => Navigator.pop(context, 'sistema'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || origen == null) return;
    final (String, Uint8List)? archivo = origen == 'propio' ? await _propio() : await _sistema();
    if (!mounted || archivo == null) return;
    await _confirmarEnvio(archivo.$1, archivo.$2);
  }

  Future<(String, Uint8List)?> _propio() async {
    final archivos = <File>[];
    await for (final e in widget.carpetaPrivada.list(recursive: true, followLinks: false)) {
      if (e is File && !e.path.contains('.recepcion_tmp') && FormatosTransferencia.tipoDesdeNombre(e.path) != null) {
        archivos.add(e);
      }
    }
    if (!mounted) return null;
    if (archivos.isEmpty) {
      _aviso('No hay archivos TXT, JSON, XML o JPG en el almacenamiento privado.');
      return null;
    }
    final elegido = await showDialog<File>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Archivo a enviar'),
        children: <Widget>[
          for (final f in archivos)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, f),
              child: Text(f.path.substring(widget.carpetaPrivada.path.length + 1)),
            ),
        ],
      ),
    );
    if (elegido == null) return null;
    return (elegido.uri.pathSegments.last, await elegido.readAsBytes());
  }

  Future<(String, Uint8List)?> _sistema() async {
    try {
      final r = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const <String>['txt', 'json', 'xml', 'jpg', 'jpeg'],
        withData: true,
      );
      final f = r?.files.single;
      if (f == null) return null; // cancelado
      final bytes = f.bytes ?? (f.path == null ? null : await File(f.path!).readAsBytes());
      if (bytes == null) return null;
      return (f.name, bytes);
    } on Object catch (e) {
      if (mounted) _aviso('No se pudo abrir el archivo: $e');
      return null;
    }
  }

  Future<void> _confirmarEnvio(String nombre, Uint8List datos) async {
    final tipo = FormatosTransferencia.tipoDesdeNombre(nombre);
    if (tipo == null) {
      _aviso('Formato no admitido. Sólo TXT, JSON, XML o JPG.');
      return;
    }
    if (datos.length > limiteTransferenciaBytes) {
      _aviso('El archivo pesa ${formatoBytes(datos.length)}; el límite didáctico es 1 MB.');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmar envío'),
        content: Text(
          'Dispositivo: ${c.enlace?.nombreRemoto ?? '-'}\n'
          'Archivo: $nombre\nTamaño: ${formatoBytes(datos.length)}'
          '${corromper ? '\n\n⚠ Prueba: se alterará un byte para verificar la detección de integridad.' : ''}',
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Enviar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final agregado = c.sesion!.encolar(ArchivoSaliente(nombre: nombre, datos: datos, corromperParaPrueba: corromper));
      if (!agregado) _aviso('La cola está llena (máximo 5). Espera a que termine un envío.');
    } on ValidacionException catch (e) {
      _aviso(e.mensaje);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sesion = c.sesion;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Transferencia Bluetooth'),
        actions: <Widget>[
          if (c.enlace != null)
            IconButton(tooltip: 'Terminar sesión', onPressed: c.detener, icon: const Icon(Icons.link_off)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          if (c.enlace == null) ..._roles(context) else ..._sesion(context, sesion!),
          const Divider(height: 32),
          Row(
            children: <Widget>[
              Expanded(child: Text('Historial', style: Theme.of(context).textTheme.titleMedium)),
              TextButton(onPressed: c.limpiarHistorial, child: const Text('Limpiar terminados')),
            ],
          ),
          if (c.historial.registros.isEmpty) const Text('Sin transferencias.'),
          for (final r in c.historial.registros) _registro(context, r),
          const SizedBox(height: 16),
          Text(
            'Límite didáctico: 1 MB por archivo, bloques de 4 KB con confirmación. '
            'La velocidad BLE es mucho menor que Wi-Fi. La suma SHA-256 detecta alteraciones, '
            'pero no autentica al emisor ni cifra: la protección real es la del enlace BLE.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  List<Widget> _roles(BuildContext context) => <Widget>[
    const Text('Ambos dispositivos pueden enviar y recibir una vez conectados.'),
    const SizedBox(height: 12),
    FilledButton.icon(
      onPressed: () => c.iniciar(RolEnlace.anfitrion),
      icon: const Icon(Icons.wifi_tethering),
      label: const Text('Hacerse visible (anfitrión)'),
    ),
    const SizedBox(height: 8),
    FilledButton.tonalIcon(
      onPressed: () => c.iniciar(RolEnlace.cliente),
      icon: const Icon(Icons.bluetooth_searching),
      label: const Text('Buscar dispositivo (cliente)'),
    ),
  ];

  List<Widget> _sesion(BuildContext context, SesionTransferencia sesion) {
    final a = c.anfitrion;
    final cl = c.cliente;
    final saliente = sesion.registroSaliente;
    final entrante = sesion.registroEntrante;
    return <Widget>[
      IndicadorEnlace(estado: c.estado, rol: c.enlace!.rol, remoto: c.enlace!.nombreRemoto),
      if (c.problema != null)
        Card(
          color: Theme.of(context).colorScheme.errorContainer,
          child: ListTile(
            title: Text(c.problema!.etiqueta),
            subtitle: const Text('Concede el permiso o enciende Bluetooth y reintenta.'),
            trailing: TextButton(
              onPressed: () => c.iniciar(c.enlace!.rol),
              child: const Text('Reintentar'),
            ),
          ),
        ),
      if (a != null && !c.estado.conectado && c.problema == null)
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text('Visible como sala ${a.codigoSala}', textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall),
        ),
      if (cl != null && !c.estado.conectado) _busqueda(context, cl),
      if (c.estado.conectado) ...<Widget>[
        const SizedBox(height: 8),
        FilledButton.icon(onPressed: _elegirArchivo, icon: const Icon(Icons.upload_file), label: const Text('Enviar archivo')),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Simular alteración (prueba de integridad)'),
          value: corromper,
          onChanged: (v) => setState(() => corromper = v),
        ),
      ],
      if (saliente != null) _progreso(context, 'Enviando', saliente, () => sesion.cancelar(saliente.id)),
      if (entrante != null && entrante.estado == EstadoTransferencia.enCurso)
        _progreso(context, 'Recibiendo', entrante, () => sesion.cancelar(entrante.id)),
      if (!sesion.cola.vacia) ...<Widget>[
        Text('En cola (${sesion.cola.longitud}/${sesion.cola.capacidad})', style: Theme.of(context).textTheme.titleSmall),
        for (final p in sesion.cola.elementos)
          ListTile(
            dense: true,
            leading: const Icon(Icons.schedule),
            title: Text(p.nombre),
            subtitle: Text(formatoBytes(p.datos.length)),
            trailing: IconButton(
              tooltip: 'Quitar de la cola',
              icon: const Icon(Icons.remove_circle_outline),
              onPressed: () => sesion.quitarDeCola(p),
            ),
          ),
      ],
    ];
  }

  Widget _busqueda(BuildContext context, EnlaceBleCliente cl) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      Row(
        children: <Widget>[
          Expanded(child: Text('Dispositivos', style: Theme.of(context).textTheme.titleMedium)),
          TextButton(
            onPressed: c.estado == EstadoEnlace.buscando ? cl.detenerBusqueda : cl.buscar,
            child: Text(c.estado == EstadoEnlace.buscando ? 'Detener' : 'Buscar'),
          ),
        ],
      ),
      StreamBuilder<List<DispositivoEncontrado>>(
        stream: cl.resultados,
        initialData: cl.encontrados,
        builder: (context, s) => Column(
          children: <Widget>[
            if ((s.data ?? const []).isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('Sin dispositivos todavía.')),
            for (final d in s.data ?? const <DispositivoEncontrado>[])
              ListTile(
                leading: const Icon(Icons.phone_android),
                title: Text(d.etiqueta),
                subtitle: Text('${d.rssi} dBm'),
                onTap: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('Conectar'),
                      content: Text('¿Conectar con ${d.etiqueta}?'),
                      actions: <Widget>[
                        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
                        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Conectar')),
                      ],
                    ),
                  );
                  if (ok != true) return;
                  try {
                    await c.conectar(d);
                  } on Object catch (e) {
                    if (mounted) _aviso('No se pudo conectar: $e');
                  }
                },
              ),
          ],
        ),
      ),
    ],
  );

  Widget _progreso(BuildContext context, String verbo, RegistroTransferencia r, VoidCallback cancelar) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('$verbo ${r.nombre}', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 6),
          Semantics(
            label: '$verbo ${(r.progreso * 100).round()} por ciento',
            child: LinearProgressIndicator(value: r.progreso),
          ),
          Text('${formatoBytes(r.bytesTransferidos)} de ${formatoBytes(r.longitud)} · ${r.estado.etiqueta}'
              '${r.detalle != null ? ' · ${r.detalle}' : ''}'),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(onPressed: cancelar, icon: const Icon(Icons.cancel), label: const Text('Cancelar')),
          ),
        ],
      ),
    ),
  );

  Widget _registro(BuildContext context, RegistroTransferencia r) {
    final (IconData icono, Color color) = switch (r.estado) {
      EstadoTransferencia.completado => (Icons.check_circle, Colors.green.shade700),
      EstadoTransferencia.fallido => (Icons.error, Theme.of(context).colorScheme.error),
      EstadoTransferencia.cancelado => (Icons.cancel, Colors.orange.shade800),
      EstadoTransferencia.enCurso => (Icons.sync, Theme.of(context).colorScheme.primary),
      EstadoTransferencia.pendiente => (Icons.schedule, Theme.of(context).colorScheme.outline),
    };
    return ListTile(
      leading: Icon(r.direccion == DireccionTransferencia.enviado ? Icons.north_east : Icons.south_west),
      title: Text(r.nombre),
      subtitle: Text(
        '${r.direccion == DireccionTransferencia.enviado ? 'Enviado' : 'Recibido'} · ${formatoBytes(r.longitud)} · '
        '${_fecha(r.actualizado)}${r.detalle != null ? '\n${r.detalle}' : ''}',
      ),
      isThreeLine: r.detalle != null,
      trailing: Tooltip(message: r.estado.etiqueta, child: Icon(icono, color: color, semanticLabel: r.estado.etiqueta)),
    );
  }
}
