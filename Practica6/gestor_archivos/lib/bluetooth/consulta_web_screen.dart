import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:p6_core/p6_core.dart';
import 'package:p6_plataforma/p6_plataforma.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'transferencia_screen.dart' show formatoBytes;

String _fecha(DateTime t) =>
    '${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')}/${t.year} '
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

/// Convierte HTML en texto plano: sin scripts, estilos ni ejecución.
String textoSeguro(String html) => html
    .replaceAll(RegExp(r'<(script|style)[^>]*>[\s\S]*?</\1>', caseSensitive: false), '')
    .replaceAll(RegExp(r'<[^>]+>'), ' ')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll(RegExp(r'[ \t]+'), ' ')
    .replaceAll(RegExp(r'\n\s*\n+'), '\n\n')
    .trim();

class ConsultaWebScreen extends StatefulWidget {
  const ConsultaWebScreen({super.key});

  @override
  State<ConsultaWebScreen> createState() => _ConsultaWebScreenState();
}

class _ConsultaWebScreenState extends State<ConsultaWebScreen> {
  static const _claveEstado = 'p6_consulta_web_cliente';

  EnlaceTramas? enlace;
  IntermediarioWeb? intermediario;
  ClienteHttpIo? http;
  ClienteWebRemoto? cliente;
  EstadoEnlace? problema;
  StreamSubscription<EstadoEnlace>? _sub;
  final TextEditingController url = TextEditingController(text: catalogoPruebas.first.url);
  (ResultadoConsulta, ResultadoConsulta?)? resultado;
  String? pruebaInternet;
  bool cargando = false;

  RolEnlace? get rol => enlace?.rol;

  @override
  void dispose() {
    _sub?.cancel();
    intermediario?.dispose();
    cliente?.dispose();
    http?.cerrar();
    enlace?.cerrar();
    url.dispose();
    super.dispose();
  }

  void _refrescar() {
    if (mounted) setState(() {});
  }

  Future<void> _iniciar(RolEnlace nuevoRol) async {
    if (nuevoRol == RolEnlace.anfitrion) {
      final e = EnlaceBleAnfitrion(uuidServicio: UuidsBle.servicioWeb);
      http = ClienteHttpIo();
      intermediario = IntermediarioWeb(enlace: e, http: http!, alCambiar: _refrescar);
      enlace = e;
      _sub = e.estados.listen((_) => _refrescar());
      problema = await e.iniciar();
    } else {
      final e = EnlaceBleCliente(uuidServicio: UuidsBle.servicioWeb);
      cliente = ClienteWebRemoto(enlace: e, alCambiar: _refrescar);
      final prefs = await SharedPreferences.getInstance();
      cliente!.restaurar(prefs.getString(_claveEstado));
      enlace = e;
      _sub = e.estados.listen((_) => _refrescar());
      problema = await e.buscar();
    }
    _refrescar();
  }

  Future<void> _terminar() async {
    await _sub?.cancel();
    await intermediario?.dispose();
    await cliente?.dispose();
    http?.cerrar();
    await enlace?.cerrar();
    setState(() {
      enlace = null;
      intermediario = null;
      cliente = null;
      http = null;
      resultado = null;
      problema = null;
    });
  }

  Future<void> _guardarCliente() async {
    final c = cliente;
    if (c == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_claveEstado, c.serializar());
  }

  Future<void> _mostrar(Future<(ResultadoConsulta, ResultadoConsulta?)?> f) async {
    setState(() => cargando = true);
    final r = await f;
    if (!mounted) return;
    setState(() {
      cargando = false;
      if (r != null) {
        resultado = r;
        url.text = r.$1.url;
      }
    });
    await _guardarCliente();
  }

  /// Evidencia para el video: B intenta resolver un dominio directamente.
  Future<void> _probarInternetDirecto() async {
    setState(() => pruebaInternet = 'Comprobando…');
    try {
      await InternetAddress.lookup('example.com').timeout(const Duration(seconds: 4));
      pruebaInternet = 'ATENCIÓN: este dispositivo SÍ tiene Internet directo. Desactiva Wi-Fi y datos para la demostración.';
    } on Object {
      pruebaInternet = 'Sin conectividad directa (DNS falló). Toda consulta nueva pasa por Bluetooth.';
    }
    _refrescar();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(switch (rol) {
          RolEnlace.anfitrion => 'Consulta web · Intermediario (A)',
          RolEnlace.cliente => 'Consulta web · Cliente (B)',
          null => 'Consulta web por Bluetooth',
        }),
        actions: <Widget>[
          if (enlace != null) IconButton(tooltip: 'Terminar', onPressed: _terminar, icon: const Icon(Icons.link_off)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          if (enlace == null) ..._roles(context),
          if (enlace != null) IndicadorEnlace(estado: enlace!.estado, rol: rol, remoto: enlace!.nombreRemoto),
          if (problema != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: ListTile(title: Text(problema!.etiqueta), subtitle: const Text('Revisa permisos o enciende Bluetooth.')),
            ),
          if (rol == RolEnlace.anfitrion) ..._intermediario(context),
          if (rol == RolEnlace.cliente) ..._cliente(context),
        ],
      ),
    );
  }

  List<Widget> _roles(BuildContext context) => <Widget>[
    const Text(
      'A tiene Internet y hace las peticiones HTTPS. B no tiene Wi-Fi ni datos: pide el recurso '
      'a A por Bluetooth y muestra la respuesta. No es un navegador general ni comparte la conexión del sistema.',
    ),
    const SizedBox(height: 12),
    FilledButton.icon(
      onPressed: () => _iniciar(RolEnlace.anfitrion),
      icon: const Icon(Icons.cloud),
      label: const Text('Ser intermediario A (con Internet)'),
    ),
    const SizedBox(height: 8),
    FilledButton.tonalIcon(
      onPressed: () => _iniciar(RolEnlace.cliente),
      icon: const Icon(Icons.cloud_off),
      label: const Text('Ser cliente B (sin Internet)'),
    ),
    const SizedBox(height: 16),
    Text('Recursos de prueba autorizados', style: Theme.of(context).textTheme.titleMedium),
    for (final r in catalogoPruebas)
      ListTile(dense: true, title: Text(r.titulo), subtitle: Text('${r.url}\n${r.formato} · ${r.proposito}'), isThreeLine: true),
  ];

  List<Widget> _intermediario(BuildContext context) {
    final i = intermediario!;
    final a = enlace! as EnlaceBleAnfitrion;
    return <Widget>[
      if (!enlace!.estado.conectado && problema == null)
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text('Visible como sala ${a.codigoSala}', textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall),
        ),
      Text(
        'Política: sólo HTTPS a ${const PoliticaWeb().dominios.join(', ')}; sin IP, puertos ni redes privadas; '
        'máx. ${const PoliticaWeb().maxRedirecciones} redirecciones validadas, '
        '${const PoliticaWeb().tiempoMaximo.inSeconds} s, ${formatoBytes(const PoliticaWeb().maxBytes)} y '
        '${const PoliticaWeb().maxPorMinuto} solicitudes/min.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      const SizedBox(height: 8),
      Text('Solicitudes atendidas (consultas de red: ${i.consultasDeRed})', style: Theme.of(context).textTheme.titleMedium),
      if (i.registros.isEmpty) const Text('Ninguna todavía.'),
      for (final r in i.registros)
        ListTile(
          dense: true,
          leading: Icon(r.duplicado ? Icons.content_copy : Icons.http),
          title: Text(r.url, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text('${r.resultado}${r.milisegundos != null ? ' · ${r.milisegundos} ms' : ''} · id ${r.id.substring(0, 6)} · '
              '${r.instante.hour.toString().padLeft(2, '0')}:${r.instante.minute.toString().padLeft(2, '0')}:${r.instante.second.toString().padLeft(2, '0')}'),
        ),
    ];
  }

  List<Widget> _cliente(BuildContext context) {
    final c = cliente!;
    final e = enlace! as EnlaceBleCliente;
    final conectado = e.estado.conectado;
    return <Widget>[
      OutlinedButton.icon(
        onPressed: _probarInternetDirecto,
        icon: const Icon(Icons.network_check),
        label: const Text('Comprobar Internet directo en este dispositivo'),
      ),
      if (pruebaInternet != null) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(pruebaInternet!)),
      if (!conectado) ...<Widget>[
        Row(
          children: <Widget>[
            Expanded(child: Text('Intermediarios cercanos', style: Theme.of(context).textTheme.titleMedium)),
            TextButton(onPressed: e.estado == EstadoEnlace.buscando ? e.detenerBusqueda : e.buscar, child: Text(e.estado == EstadoEnlace.buscando ? 'Detener' : 'Buscar')),
            if (e.ultimo != null) TextButton(onPressed: e.reconectar, child: const Text('Reconectar')),
          ],
        ),
        StreamBuilder<List<DispositivoEncontrado>>(
          stream: e.resultados,
          initialData: e.encontrados,
          builder: (context, s) => Column(
            children: <Widget>[
              for (final d in s.data ?? const <DispositivoEncontrado>[])
                ListTile(
                  leading: const Icon(Icons.cloud),
                  title: Text(d.etiqueta),
                  subtitle: Text('${d.rssi} dBm'),
                  onTap: () async {
                    try {
                      await e.conectar(d);
                    } on Object catch (error) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo conectar: $error')));
                      }
                    }
                    _refrescar();
                  },
                ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 8),
      Row(
        children: <Widget>[
          IconButton(
            tooltip: 'Atrás',
            onPressed: c.puedeAtras && !cargando ? () => _mostrar(c.atras()) : null,
            icon: const Icon(Icons.arrow_back),
          ),
          IconButton(
            tooltip: 'Adelante',
            onPressed: c.puedeAdelante && !cargando ? () => _mostrar(c.adelante()) : null,
            icon: const Icon(Icons.arrow_forward),
          ),
          Expanded(
            child: TextField(
              controller: url,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(labelText: 'Dirección HTTPS', isDense: true),
              onSubmitted: (_) => _mostrar(c.consultar(url.text)),
            ),
          ),
          IconButton(
            tooltip: c.favoritos.contains(url.text) ? 'Quitar de favoritos' : 'Agregar a favoritos',
            onPressed: () {
              c.alternarFavorito(url.text.trim());
              _guardarCliente();
            },
            icon: Icon(c.favoritos.contains(url.text.trim()) ? Icons.star : Icons.star_border),
          ),
        ],
      ),
      Wrap(
        spacing: 8,
        children: <Widget>[
          FilledButton.icon(
            onPressed: cargando ? null : () => _mostrar(c.consultar(url.text)),
            icon: const Icon(Icons.send),
            label: const Text('Consultar'),
          ),
          PopupMenuButton<String>(
            tooltip: 'Recursos de prueba',
            onSelected: (v) => setState(() => url.text = v),
            itemBuilder: (_) => <PopupMenuEntry<String>>[
              for (final r in catalogoPruebas) PopupMenuItem(value: r.url, child: Text(r.titulo)),
            ],
            child: const Chip(avatar: Icon(Icons.list), label: Text('Catálogo')),
          ),
          if (c.favoritos.isNotEmpty)
            PopupMenuButton<String>(
              tooltip: 'Favoritos',
              onSelected: (v) => setState(() => url.text = v),
              itemBuilder: (_) => <PopupMenuEntry<String>>[
                for (final f in c.favoritos) PopupMenuItem(value: f, child: Text(f, overflow: TextOverflow.ellipsis)),
              ],
              child: const Chip(avatar: Icon(Icons.star), label: Text('Favoritos')),
            ),
          if (c.cache.isNotEmpty)
            PopupMenuButton<String>(
              tooltip: 'Caché',
              onSelected: (v) => setState(() => resultado = (c.cache[v]!.comoCache(), null)),
              itemBuilder: (_) => <PopupMenuEntry<String>>[
                for (final r in c.cache.values.toList().reversed)
                  PopupMenuItem(value: r.url, child: Text('${_fecha(r.fecha)} · ${r.url}', overflow: TextOverflow.ellipsis)),
              ],
              child: Chip(avatar: const Icon(Icons.inventory_2), label: Text('Caché (${c.cache.length})')),
            ),
        ],
      ),
      if (cargando) const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator()),
      if (resultado != null) ..._resultado(context, resultado!.$1, resultado!.$2),
    ];
  }

  List<Widget> _resultado(BuildContext context, ResultadoConsulta r, ResultadoConsulta? copia) {
    final esquema = Theme.of(context).colorScheme;
    final esCache = r.origen == OrigenRespuesta.cache;
    return <Widget>[
      const SizedBox(height: 12),
      Card(
        color: r.ok ? (esCache ? Colors.amber.shade100 : esquema.secondaryContainer) : esquema.errorContainer,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: r.ok && esCache ? Colors.black87 : null),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  r.ok
                      ? (esCache ? 'COPIA DE CACHÉ del ${_fecha(r.fecha)} (no es una consulta nueva)' : 'RESPUESTA DE RED vía Bluetooth')
                      : 'ERROR ${r.codigoError}: ${r.mensajeError}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                Text('Dirección: ${r.url}'),
                if (r.urlFinal != null && r.urlFinal != r.url) Text('Final: ${r.urlFinal} (${r.redirecciones} redirecciones)'),
                if (r.ok) Text('HTTP ${r.http} · ${r.tipo} · ${formatoBytes(r.bytes)}'),
                if (r.milisegundos != null && !esCache) Text('Tiempo total: ${r.milisegundos} ms · obtenida ${_fecha(r.fecha)}'),
                Text('Petición ${r.id.substring(0, 8)}', style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ),
      ),
      if (copia != null) ...<Widget>[
        const SizedBox(height: 8),
        Text('Copia disponible en caché del ${_fecha(copia.fecha)}:', style: Theme.of(context).textTheme.titleSmall),
        ..._resultado(context, copia, null),
      ] else if (r.ok)
        _contenido(context, r),
    ];
  }

  Widget _contenido(BuildContext context, ResultadoConsulta r) {
    if (r.imagen != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Image.memory(
          r.imagen!,
          semanticLabel: 'Imagen recibida de ${r.url}',
          errorBuilder: (_, _, _) => const Text('La imagen no se pudo decodificar.'),
        ),
      );
    }
    var texto = r.texto ?? '';
    if (r.tipo == 'application/json' || r.tipo == 'application/problem+json') {
      try {
        texto = const JsonEncoder.withIndent('  ').convert(jsonDecode(texto));
      } on FormatException {
        // Se muestra tal cual.
      }
    } else if (r.tipo == 'text/html') {
      texto = textoSeguro(texto);
    }
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: SelectableText(texto, style: const TextStyle(fontFamily: 'monospace', fontSize: 13)),
    );
  }
}
