import 'package:material_ui/material_ui.dart';

import '../../core/app_error.dart';
import '../../core/config.dart';
import '../../data/gps_api.dart';
import '../../data/secure_store.dart';
import '../tracking/tracking_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formulario = GlobalKey<FormState>();
  final _dni = TextEditingController();
  final _clave = TextEditingController();
  final List<AppError> _errores = <AppError>[];
  bool _cargando = false;
  bool _verClave = false;

  @override
  void dispose() {
    _dni.dispose();
    _clave.dispose();
    super.dispose();
  }

  Future<void> _entrar() async {
    if (!_formulario.currentState!.validate()) return;

    setState(() {
      _cargando = true;
      _errores.clear();
    });

    final config = AppConfig.fromEnvironment();
    final api = GpsApi(config);
    try {
      final resultado = await api.login(_dni.text, _clave.text);

      if (resultado.rol.toUpperCase() != 'CONDUCTOR') {
        throw AppError(
          'Tu cuenta tiene el rol "${resultado.rol}". '
          'Sólo los conductores pueden usar el rastreo GPS.',
          titulo: 'Rol no permitido',
          codigo: 'ROL',
        );
      }

      final miConfig = await api.miConfig(resultado.token);
      if (miConfig.placa.isEmpty) {
        throw AppError(
          'Tu cuenta no tiene un vehículo asignado. '
          'Pide al administrador que te asigne uno.',
          titulo: 'Sin vehículo',
          codigo: 'VEHICULO',
        );
      }

      final sesion = SesionGuardada(
        token: resultado.token,
        refreshToken: resultado.refreshToken,
        expiresAtMillis: resultado.expiresAt,
        placa: miConfig.placa,
        wsUrl: miConfig.wsUrl.isNotEmpty ? miConfig.wsUrl : config.wsUrl,
        nombre: miConfig.nombre,
        rol: resultado.rol,
      );
      await const SecureStore().guardar(sesion);

      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => TrackingScreen(config: config, sesion: sesion),
        ),
      );
    } on AppError catch (error) {
      if (!mounted) return;
      setState(() => _errores.insert(0, error));
      debugPrint(error.toString());
    } catch (error) {
      final convertido = Errores.deExcepcion(error, titulo: 'Inicio de sesión');
      if (!mounted) return;
      setState(() => _errores.insert(0, convertido));
      debugPrint(convertido.toString());
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Form(
                key: _formulario,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Icon(Icons.directions_bus_rounded,
                        size: 64, color: tema.colorScheme.primary),
                    const SizedBox(height: 12),
                    Text(
                      'Rastreo de flota',
                      textAlign: TextAlign.center,
                      style: tema.textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Ingresa con tu DNI y contraseña de conductor',
                      textAlign: TextAlign.center,
                      style: tema.textTheme.bodyMedium
                          ?.copyWith(color: Colors.grey.shade600),
                    ),
                    const SizedBox(height: 28),
                    TextFormField(
                      controller: _dni,
                      keyboardType: TextInputType.text,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'DNI',
                        prefixIcon: Icon(Icons.badge_outlined),
                        border: OutlineInputBorder(),
                      ),
                      validator: (valor) => (valor == null || valor.trim().isEmpty)
                          ? 'Escribe tu DNI'
                          : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _clave,
                      obscureText: !_verClave,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _entrar(),
                      decoration: InputDecoration(
                        labelText: 'Contraseña',
                        prefixIcon: const Icon(Icons.lock_outline),
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          icon: Icon(_verClave
                              ? Icons.visibility_off
                              : Icons.visibility),
                          onPressed: () =>
                              setState(() => _verClave = !_verClave),
                        ),
                      ),
                      validator: (valor) => (valor == null || valor.isEmpty)
                          ? 'Escribe tu contraseña'
                          : null,
                    ),
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: _cargando ? null : _entrar,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                      ),
                      child: _cargando
                          ? const SizedBox(
                              height: 22,
                              width: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Ingresar y empezar a rastrear'),
                    ),
                    const SizedBox(height: 24),
                    if (_errores.isNotEmpty)
                      _PanelErrores(errores: _errores),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PanelErrores extends StatelessWidget {
  const _PanelErrores({required this.errores});

  final List<AppError> errores;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.red.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.error_outline, color: Colors.red.shade700),
              const SizedBox(width: 8),
              Text(
                'No se pudo continuar',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: Colors.red.shade800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final error in errores)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                error.lineaLegible,
                style: TextStyle(color: Colors.red.shade900, height: 1.4),
              ),
            ),
        ],
      ),
    );
  }
}
