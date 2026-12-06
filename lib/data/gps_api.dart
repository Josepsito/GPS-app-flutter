import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/app_error.dart';
import '../core/config.dart';
import '../core/gps_posicion.dart';

class LoginResult {
  const LoginResult({
    required this.token,
    required this.refreshToken,
    required this.expiresAt,
    required this.rol,
    required this.nombre,
  });

  final String token;
  final String refreshToken;
  /// epoch millis en que vence el access token.
  final int expiresAt;
  final String rol;
  final String nombre;
}

class SesionRenovada {
  const SesionRenovada({
    required this.token,
    required this.refreshToken,
    required this.expiresAt,
  });

  final String token;
  final String refreshToken;
  final int expiresAt;
}

class MiConfig {
  const MiConfig({
    required this.wsUrl,
    required this.placa,
    required this.idConductor,
    required this.nombre,
  });

  final String wsUrl;
  final String placa;
  final int? idConductor;
  final String nombre;
}

/// Cliente HTTP de /api/v1/auth y /api/v1/gps.
/// El access token viaja en Authorization: Bearer; el refresh token se envía
/// una sola vez a /auth/refresh para obtener un access nuevo.
class GpsApi {
  GpsApi(this._config);

  final AppConfig _config;
  final http.Client _client = http.Client();

  Uri _uri(String camino) => Uri.parse('${_config.apiBaseUrl}$camino');

  Map<String, String> _headers(String token) => <String, String>{
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
      };

  Future<LoginResult> login(String dni, String password) async {
    http.Response respuesta;
    try {
      respuesta = await _client
          .post(
            _uri('/auth/login'),
            headers: <String, String>{
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(<String, String>{
              'dni': dni.trim(),
              'password': password,
            }),
          )
          .timeout(const Duration(seconds: 20));
    } catch (error) {
      throw Errores.deExcepcion(error, titulo: 'No se pudo iniciar sesión');
    }

    if (respuesta.statusCode < 200 || respuesta.statusCode >= 300) {
      throw Errores.deRespuesta(respuesta, titulo: 'No se pudo iniciar sesión');
    }

    try {
      final datos = jsonDecode(respuesta.body) as Map<String, dynamic>;
      final token = datos['token']?.toString() ?? '';
      if (token.isEmpty) {
        throw AppError(
          'El servidor no devolvió un token de acceso.',
          titulo: 'Inicio de sesión',
          codigo: 'RESPUESTA',
        );
      }
      return LoginResult(
        token: token,
        refreshToken: datos['refreshToken']?.toString() ?? '',
        expiresAt: (datos['expiresAt'] as num?)?.toInt() ?? 0,
        rol: datos['rol']?.toString() ?? '',
        nombre: datos['nombreCompleto']?.toString() ?? 'Conductor',
      );
    } on AppError {
      rethrow;
    } catch (error) {
      throw AppError(
        'Respuesta inesperada del servidor: $error',
        titulo: 'Inicio de sesión',
        codigo: 'FORMATO',
      );
    }
  }

  /// Envía el refresh token y devuelve un access token nuevo. El refresh no se
  /// rota al renovar y por defecto no vence (REFRESH_TOKEN_DIAS=36500).
  Future<SesionRenovada> renovarSesion(String refreshToken) async {
    http.Response respuesta;
    try {
      respuesta = await _client
          .post(
            _uri('/auth/refresh'),
            headers: <String, String>{
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(<String, String>{'refreshToken': refreshToken}),
          )
          .timeout(const Duration(seconds: 20));
    } catch (error) {
      throw Errores.deExcepcion(error, titulo: 'Renovación de sesión');
    }

    if (respuesta.statusCode < 200 || respuesta.statusCode >= 300) {
      throw Errores.deRespuesta(respuesta, titulo: 'Renovación de sesión');
    }

    try {
      final datos = jsonDecode(respuesta.body) as Map<String, dynamic>;
      final token = datos['token']?.toString() ?? '';
      if (token.isEmpty) {
        throw AppError(
          'El servidor no devolvió un token válido.',
          titulo: 'Renovación de sesión',
          codigo: 'RESPUESTA',
        );
      }
      return SesionRenovada(
        token: token,
        refreshToken: datos['refreshToken']?.toString() ?? refreshToken,
        expiresAt: (datos['expiresAt'] as num?)?.toInt() ?? 0,
      );
    } on AppError {
      rethrow;
    } catch (error) {
      throw AppError(
        'Respuesta inesperada del servidor: $error',
        titulo: 'Renovación de sesión',
        codigo: 'FORMATO',
      );
    }
  }

  /// Devuelve la placa asignada y la URL del WS; el backend valida el rol.
  Future<MiConfig> miConfig(String token) async {
    http.Response respuesta;
    try {
      respuesta = await _client
          .get(_uri('/gps/mi-config'), headers: _headers(token))
          .timeout(const Duration(seconds: 20));
    } catch (error) {
      throw Errores.deExcepcion(error, titulo: 'Configuración del conductor');
    }

    if (respuesta.statusCode < 200 || respuesta.statusCode >= 300) {
      throw Errores.deRespuesta(respuesta, titulo: 'Configuración del conductor');
    }

    try {
      final datos = jsonDecode(respuesta.body) as Map<String, dynamic>;
      return MiConfig(
        wsUrl: datos['wsUrl']?.toString() ?? '',
        placa: datos['placa']?.toString() ?? '',
        idConductor: (datos['idConductor'] as num?)?.toInt(),
        nombre: datos['nombreCompleto']?.toString() ?? 'Conductor',
      );
    } catch (error) {
      throw AppError(
        'No se pudo leer la configuración del conductor: $error',
        titulo: 'Configuración del conductor',
        codigo: 'FORMATO',
      );
    }
  }

  /// Envío HTTPS de respaldo (mientras el WS está caído o la app está en background).
  Future<void> enviarPosicion(String token, GpsPosicion posicion) async {
    http.Response respuesta;
    try {
      respuesta = await _client
          .post(
            _uri('/gps/posicion'),
            headers: _headers(token),
            body: jsonEncode(posicion.toJson()),
          )
          .timeout(const Duration(seconds: 15));
    } catch (error) {
      if (error is AppError) rethrow;
      throw Errores.deExcepcion(error, titulo: 'Envío de posición');
    }

    if (respuesta.statusCode < 200 || respuesta.statusCode >= 300) {
      throw Errores.deRespuesta(respuesta, titulo: 'Envío de posición');
    }
  }

  void cerrar() => _client.close();
}
