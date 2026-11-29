import 'package:flutter/material.dart';
import 'package:p6_plataforma/p6_plataforma.dart';

/// Protege una acción sensible con la autenticación del sistema.
///
/// * Biometría o, como alternativa del propio sistema, PIN/patrón/contraseña.
/// * Si el equipo no tiene ningún bloqueo configurado, la app ofrece su
///   alternativa: escribir el nombre exacto del elemento. Esto confirma la
///   intención, no la identidad, y así se documenta.
/// * La app nunca recibe datos biométricos y la biometría no cifra archivos.
Future<bool> confirmarAccionSensible(
  BuildContext context,
  AutenticadorSistema autenticador, {
  required String motivo,
  required String textoAlternativo,
}) async {
  final resultado = await autenticador.autenticar(motivo);
  if (!context.mounted) return false;
  void avisar(String texto) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
  switch (resultado) {
    case ResultadoAutenticacion.autorizado:
      return true;
    case ResultadoAutenticacion.cancelado:
      avisar('Autenticación cancelada. No se eliminó nada.');
      return false;
    case ResultadoAutenticacion.bloqueado:
      avisar('Autenticación bloqueada por intentos fallidos. Intenta más tarde.');
      return false;
    case ResultadoAutenticacion.error:
      avisar('No se pudo autenticar (${autenticador.ultimoDetalle ?? 'error del sistema'}).');
      return false;
    case ResultadoAutenticacion.sinCredenciales:
      return _alternativa(context, textoAlternativo);
  }
}

Future<bool> _alternativa(BuildContext context, String esperado) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => _DialogoAlternativo(esperado: esperado),
  );
  return ok ?? false;
}

/// El diálogo es dueño de su controlador para liberarlo sólo cuando el
/// diálogo desaparece (después de la animación de cierre).
class _DialogoAlternativo extends StatefulWidget {
  const _DialogoAlternativo({required this.esperado});

  final String esperado;

  @override
  State<_DialogoAlternativo> createState() => _DialogoAlternativoState();
}

class _DialogoAlternativoState extends State<_DialogoAlternativo> {
  final TextEditingController controlador = TextEditingController();

  @override
  void dispose() {
    controlador.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Confirmación alternativa'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Text(
          'Este dispositivo no tiene biometría ni bloqueo de pantalla. '
          'Para confirmar, escribe el nombre exacto:',
        ),
        const SizedBox(height: 8),
        SelectableText(widget.esperado, style: const TextStyle(fontWeight: FontWeight.bold)),
        TextField(
          controller: controlador,
          autofocus: true,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: 'Nombre del elemento'),
        ),
      ],
    ),
    actions: <Widget>[
      TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
      FilledButton(
        onPressed: controlador.text == widget.esperado ? () => Navigator.pop(context, true) : null,
        child: const Text('Confirmar'),
      ),
    ],
  );
}
