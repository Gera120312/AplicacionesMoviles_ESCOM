import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../app_controller.dart';

/// Registro, ingreso y restablecimiento con Firebase Authentication (Práctica 7).
/// Conserva el botón de Google de la Práctica 5, ahora como proveedor de Firebase.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _correo = TextEditingController();
  final _contrasena = TextEditingController();
  final _nombre = TextEditingController();
  bool _registro = false;
  bool _ocultar = true;
  bool _ocupado = false;
  String? _error;
  String? _info;

  @override
  void dispose() {
    _correo.dispose();
    _contrasena.dispose();
    _nombre.dispose();
    super.dispose();
  }

  Future<void> _ejecutar(Future<void> Function() accion) async {
    setState(() {
      _ocupado = true;
      _error = null;
      _info = null;
    });
    try {
      await accion();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _enviar() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final c = widget.controller;
    await _ejecutar(() => _registro
        ? c.register(_correo.text.trim(), _contrasena.text, _nombre.text.trim())
        : c.login(_correo.text.trim(), _contrasena.text));
  }

  Future<void> _restablecer() async {
    final correo = _correo.text.trim();
    if (!correo.contains('@')) {
      setState(() => _error = 'Escribe tu correo para enviarte el enlace.');
      return;
    }
    await _ejecutar(() async {
      await widget.controller.auth.enviarRestablecimiento(correo);
      if (mounted) setState(() => _info = 'Si el correo está registrado, recibirás un enlace para cambiar la contraseña.');
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final c = widget.controller;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(Icons.inventory_2, size: 56, color: scheme.primary, semanticLabel: 'Inventario'),
                      const SizedBox(height: 8),
                      Text('Inventario P7', style: Theme.of(context).textTheme.headlineMedium, textAlign: TextAlign.center),
                      Text(
                        _registro ? 'Crea tu cuenta' : 'Inicia sesión con tu cuenta',
                        textAlign: TextAlign.center,
                      ),
                      if (c.avisoSesion != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Card(
                            color: scheme.errorContainer,
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Semantics(liveRegion: true, child: Text(c.avisoSesion!)),
                            ),
                          ),
                        ),
                      ListenableBuilder(
                        listenable: c.push,
                        builder: (context, _) => c.push.hayAperturaPendiente
                            ? Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: Card(
                                  color: scheme.tertiaryContainer,
                                  child: const Padding(
                                    padding: EdgeInsets.all(12),
                                    child: Text('Abriste un aviso. Inicia sesión con la cuenta destinataria para verlo.'),
                                  ),
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                      const SizedBox(height: 24),
                      if (_registro) ...[
                        TextFormField(
                          controller: _nombre,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.name],
                          decoration: const InputDecoration(labelText: 'Nombre visible', border: OutlineInputBorder()),
                          validator: (v) {
                            final t = v?.trim() ?? '';
                            if (t.isEmpty) return 'Escribe tu nombre';
                            if (t.length > 40) return 'Máximo 40 caracteres';
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextFormField(
                        controller: _correo,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.email],
                        decoration: const InputDecoration(labelText: 'Correo', border: OutlineInputBorder()),
                        validator: (v) => (v == null || !v.contains('@')) ? 'Correo inválido' : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _contrasena,
                        obscureText: _ocultar,
                        autofillHints: [_registro ? AutofillHints.newPassword : AutofillHints.password],
                        onFieldSubmitted: (_) => _enviar(),
                        decoration: InputDecoration(
                          labelText: 'Contraseña',
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            tooltip: _ocultar ? 'Mostrar contraseña' : 'Ocultar contraseña',
                            icon: Icon(_ocultar ? Icons.visibility : Icons.visibility_off),
                            onPressed: () => setState(() => _ocultar = !_ocultar),
                          ),
                        ),
                        validator: (v) => (v == null || v.length < 6) ? 'Mínimo 6 caracteres' : null,
                      ),
                      const SizedBox(height: 12),
                      if (_error != null)
                        Semantics(
                          liveRegion: true,
                          child: Text(_error!, style: TextStyle(color: scheme.error), textAlign: TextAlign.center),
                        ),
                      if (_info != null)
                        Semantics(liveRegion: true, child: Text(_info!, textAlign: TextAlign.center)),
                      const SizedBox(height: 8),
                      FilledButton(
                        onPressed: _ocupado ? null : _enviar,
                        child: _ocupado
                            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                            : Text(_registro ? 'Crear cuenta' : 'Iniciar sesión'),
                      ),
                      if (!_registro)
                        TextButton(
                          onPressed: _ocupado ? null : _restablecer,
                          child: const Text('¿Olvidaste tu contraseña?'),
                        ),
                      TextButton(
                        onPressed: _ocupado
                            ? null
                            : () => setState(() {
                                  _registro = !_registro;
                                  _error = null;
                                  _info = null;
                                }),
                        child: Text(_registro ? '¿Ya tienes cuenta? Inicia sesión' : 'Crear cuenta nueva'),
                      ),
                      const SizedBox(height: 8),
                      const Row(children: [
                        Expanded(child: Divider()),
                        Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('o')),
                        Expanded(child: Divider()),
                      ]),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _ocupado ? null : () => _ejecutar(c.loginWithGoogle),
                        icon: const Icon(Icons.account_circle_outlined),
                        label: const Text('Continuar con Google'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
