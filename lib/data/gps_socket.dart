import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/io.dart';

import '../core/app_error.dart';
import '../core/gps_posicion.dart';

/// Canal WS nativo: el JWT se envía como parámetro ?token= porque el handshake
/// valida ese parámetro. Si el canal cae, el controlador usa HTTPS con el mismo
/// access token.
class GpsSocket {
  GpsSocket({
    required this.onEstado,
    required this.onError,
    required this.onPosicion,
  });

  final void Function(bool conectado) onEstado;
  final void Function(AppError error) onError;
  final void Function(GpsPosicion posicion) onPosicion;

  IOWebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  bool _conectando = false;
  bool _conectado = false;

  bool get estaConectado => _conectado;

  void conectar(String url, String token) {
    if (_channel != null || _conectando) return;

    Uri uri;
    try {
      uri = Uri.parse(url);
    } catch (error) {
      onError(AppError(
        'La URL del WebSocket no es válida: $url',
        titulo: 'WebSocket',
        codigo: 'URL',
      ));
      return;
    }

    final conToken = uri.replace(
      queryParameters: <String, String>{...uri.queryParameters, 'token': token},
    );

    _conectando = true;
    try {
      final canal = IOWebSocketChannel.connect(conToken);
      _channel = canal;
      _sub = canal.stream.listen(
        _onMensaje,
        onError: _fallo,
        onDone: () {
          _marcar(false);
          _limpiar();
        },
      );

      canal.ready.then(
        (_) {
          _conectando = false;
          _marcar(true);
        },
        onError: (Object error) {
          _conectando = false;
          _fallo(error);
        },
      );
    } catch (error) {
      _conectando = false;
      _fallo(error);
    }
  }

  /// Devuelve false si no se pudo enviar (el controlador hará fallback a HTTPS).
  bool enviar(GpsPosicion posicion) {
    if (!_conectado || _channel == null) return false;
    try {
      _channel!.sink.add(jsonEncode(posicion.toJson()));
      return true;
    } catch (error) {
      _fallo(error);
      return false;
    }
  }

  void desconectar() {
    _conectando = false;
    _marcar(false);
    _limpiar();
  }

  void _onMensaje(dynamic dato) {
    try {
      final json = jsonDecode(dato is String ? dato : dato.toString())
          as Map<String, dynamic>;

      if (json['tipo']?.toString() == 'error') {
        onError(AppError(
          json['mensaje']?.toString() ?? 'Error del servidor WebSocket',
          titulo: 'WebSocket',
          codigo: 'WS',
        ));
        return;
      }
      onPosicion(GpsPosicion.fromJson(json));
    } catch (error) {
      onError(AppError(
        'Mensaje WS no válido: $dato',
        titulo: 'WebSocket',
        codigo: 'WS',
      ));
    }
  }

  void _fallo(Object error) {
    _conectando = false;
    _marcar(false);
    final texto = error.toString();
    final rechazo = texto.contains('401');
    onError(rechazo
        ? AppError(
            'El servidor rechazó el token; se renovará automáticamente.',
            titulo: 'WebSocket',
            codigo: 'HTTP 401',
          )
        : Errores.deExcepcion(error, titulo: 'WebSocket'));
    _limpiar();
  }

  void _marcar(bool conectado) {
    if (_conectado == conectado) return;
    _conectado = conectado;
    onEstado(conectado);
  }

  Future<void> _limpiar() async {
    final sub = _sub;
    final canal = _channel;
    _sub = null;
    _channel = null;
    try {
      await sub?.cancel();
    } catch (_) {
      // Ya estaba cancelada.
    }
    try {
      await canal?.sink.close();
    } catch (_) {
      // Ya estaba cerrada.
    }
  }
}
