import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../core/app_error.dart';
import '../../core/config.dart';
import '../../core/gps_posicion.dart';
import '../../data/secure_store.dart';
import '../login/login_screen.dart';
import 'tracking_controller.dart';

class TrackingScreen extends StatefulWidget {
  const TrackingScreen({
    super.key,
    required this.config,
    required this.sesion,
  });

  final AppConfig config;
  final SesionGuardada sesion;

  @override
  State<TrackingScreen> createState() => _TrackingScreenState();
}

class _TrackingScreenState extends State<TrackingScreen> {
  late final TrackingController _control;

  @override
  void initState() {
    super.initState();
    _control = TrackingController(
      config: widget.config,
      sesion: widget.sesion,
      onSesionExpirada: _sesionExpirada,
    );
    _control.addListener(_alCambiar);
    WidgetsBinding.instance.addPostFrameCallback((_) => _control.iniciar());
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _control.removeListener(_alCambiar);
    _control.dispose();
    super.dispose();
  }

  Future<void> _cerrarSesion() async {
    await _control.cerrarSesion();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
    );
  }

  /// El refresh token también venció o fue revocado: hay que volver a loguearse.
  Future<void> _sesionExpirada() async {
    await _control.cerrarSesion();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Tu sesión venció. Inicia sesión de nuevo.')),
    );
  }

  Future<void> _copiarDiagnostico() async {
    await Clipboard.setData(ClipboardData(text: _control.diagnostico()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Diagnóstico copiado al portapapeles')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Rastreo en vivo'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Copiar diagnóstico',
            icon: const Icon(Icons.content_copy),
            onPressed: _copiarDiagnostico,
          ),
          IconButton(
            tooltip: 'Cerrar sesión',
            icon: const Icon(Icons.logout),
            onPressed: _cerrarSesion,
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: _control,
        builder: (context, _) {
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _TarjetaEstado(control: _control),
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Última lectura',
                            style: tema.textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 12),
                          _Fila(
                            icono: Icons.pin_drop_outlined,
                            etiqueta: 'Coordenadas',
                            valor: _formatoCoordenadas(_control.ultima),
                          ),
                          _Fila(
                            icono: Icons.speed_outlined,
                            etiqueta: 'Velocidad',
                            valor: _control.ultima?.velocidad == null
                                ? '—'
                                : '${_control.ultima!.velocidad!.toStringAsFixed(0)} km/h',
                          ),
                          _Fila(
                            icono: Icons.gps_fixed,
                            etiqueta: 'Precisión',
                            valor: _control.ultima?.precision == null
                                ? '—'
                                : '±${_control.ultima!.precision!.toStringAsFixed(0)} m',
                          ),
                          _Fila(
                            icono: Icons.send_outlined,
                            etiqueta: 'Enviadas / en cola',
                            valor: '${_control.enviados} / ${_control.pendientes}',
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: FilledButton.icon(
                          onPressed:
                              _control.rastreando ? null : _control.iniciar,
                          icon: const Icon(Icons.play_arrow),
                          label: const Text('Iniciar'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed:
                              _control.rastreando ? _control.detener : null,
                          icon: const Icon(Icons.stop),
                          label: const Text('Detener'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'El rastreo continúa en segundo plano. En Android verás '
                    'una notificación persistente; en iOS aparecerá la barra '
                    'azul de ubicación.',
                    style: tema.textTheme.bodySmall
                        ?.copyWith(color: Colors.grey.shade600),
                  ),
                  const SizedBox(height: 20),
                  if (_control.errores.isNotEmpty)
                    _PanelErrores(
                      errores: _control.errores,
                      onLimpiar: _control.limpiarErrores,
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  String _formatoCoordenadas(GpsPosicion? posicion) {
    if (posicion == null) return 'Esperando GPS…';
    return '${posicion.lat.toStringAsFixed(6)}, ${posicion.lng.toStringAsFixed(6)}';
  }
}

class _TarjetaEstado extends StatelessWidget {
  const _TarjetaEstado({required this.control});

  final TrackingController control;

  @override
  Widget build(BuildContext context) {
    final activo = control.rastreando;
    final enVivo = control.wsConectado;

    return Card(
      color: activo ? Colors.green.shade50 : Colors.grey.shade100,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  activo ? Icons.radio_button_checked : Icons.radio_button_off,
                  color: activo ? Colors.green.shade700 : Colors.grey,
                ),
                const SizedBox(width: 10),
                Text(
                  activo ? 'RASTREANDO' : 'DETENIDO',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: activo ? Colors.green.shade800 : Colors.grey.shade700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _Fila(
              icono: Icons.local_shipping_outlined,
              etiqueta: 'Placa',
              valor: control.sesion.placa,
            ),
            _Fila(
              icono: Icons.wifi,
              etiqueta: 'Canal',
              valor: enVivo
                  ? 'WebSocket en vivo'
                  : 'HTTPS de respaldo / sin conexión',
            ),
            _Fila(
              icono: Icons.person_outline,
              etiqueta: 'Conductor',
              valor: control.sesion.nombre,
            ),
          ],
        ),
      ),
    );
  }
}

class _Fila extends StatelessWidget {
  const _Fila({
    required this.icono,
    required this.etiqueta,
    required this.valor,
  });

  final IconData icono;
  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: <Widget>[
          Icon(icono, size: 18, color: Colors.grey.shade600),
          const SizedBox(width: 10),
          Text('$etiqueta: ', style: TextStyle(color: Colors.grey.shade600)),
          Expanded(
            child: Text(
              valor,
              textAlign: TextAlign.end,
              style: const TextStyle(fontWeight: FontWeight.w600),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _PanelErrores extends StatelessWidget {
  const _PanelErrores({required this.errores, required this.onLimpiar});

  final List<AppError> errores;
  final VoidCallback onLimpiar;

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
              Expanded(
                child: Text(
                  'Problemas detectados (${errores.length})',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Colors.red.shade800,
                  ),
                ),
              ),
              TextButton(onPressed: onLimpiar, child: const Text('Limpiar')),
            ],
          ),
          for (final error in errores.take(6))
            Padding(
              padding: const EdgeInsets.only(top: 8),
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
