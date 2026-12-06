import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Error con texto pensado para que el conductor pueda leerlo en pantalla.
class AppError implements Exception {
  AppError(
    this.mensaje, {
    this.titulo = 'Error',
    this.codigo,
    DateTime? hora,
  }) : hora = hora ?? DateTime.now();

  final String mensaje;
  final String titulo;
  final String? codigo;
  final DateTime hora;

  bool get sesionExpirada =>
      (codigo?.contains('401') ?? false) || (codigo?.contains('403') ?? false);

  @override
  String toString() =>
      '[${hora.toLocal()}] $titulo${codigo == null ? '' : ' ($codigo)'}: $mensaje';

  String get lineaLegible =>
      '${hora.toLocal().toString().substring(0, 19)} · $titulo'
      '${codigo == null ? '' : ' · $codigo'}\n$mensaje';
}

/// Convierte respuestas HTTP y excepciones de red en mensajes legibles.
class Errores {
  Errores._();

  static String cuerpoLegible(http.Response respuesta) {
    try {
      final dynamic decodificado = jsonDecode(respuesta.body);
      if (decodificado is Map) {
        final mensaje = decodificado['message'] ?? decodificado['mensaje'];
        if (mensaje is String && mensaje.isNotEmpty) return mensaje;
      }
    } catch (_) {
      // El cuerpo no es JSON; se muestra tal cual.
    }
    final cuerpo = respuesta.body.trim();
    if (cuerpo.isEmpty) {
      return 'El servidor devolvió ${respuesta.statusCode} sin explicación.';
    }
    return cuerpo.length > 300 ? '${cuerpo.substring(0, 300)}…' : cuerpo;
  }

  static AppError deRespuesta(http.Response respuesta, {String titulo = 'Error'}) {
    return AppError(
      cuerpoLegible(respuesta),
      titulo: titulo,
      codigo: 'HTTP ${respuesta.statusCode}',
    );
  }

  static AppError deExcepcion(Object error, {String titulo = 'Error'}) {
    if (error is SocketException) {
      return AppError(
        'Sin conexión con el servidor. Revisa el internet del celular.',
        titulo: titulo,
        codigo: 'RED',
      );
    }
    if (error is TimeoutException) {
      return AppError(
        'El servidor tardó demasiado en responder. Inténtalo de nuevo.',
        titulo: titulo,
        codigo: 'TIMEOUT',
      );
    }
    if (error is HandshakeException) {
      return AppError(
        'No se pudo validar el certificado HTTPS del servidor.',
        titulo: titulo,
        codigo: 'TLS',
      );
    }
    if (error is FormatException) {
      return AppError(
        'El servidor devolvió una respuesta inesperada.',
        titulo: titulo,
        codigo: 'FORMATO',
      );
    }
    return AppError(
      error.toString(),
      titulo: titulo,
      codigo: 'LOCAL',
    );
  }
}
