import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SesionGuardada {
  const SesionGuardada({
    required this.token,
    required this.refreshToken,
    required this.expiresAtMillis,
    required this.placa,
    required this.wsUrl,
    required this.nombre,
    required this.rol,
  });

  final String token;
  final String refreshToken;
  /// epoch millis en que vence el access token (0 en sesiones antiguas).
  final int expiresAtMillis;
  final String placa;
  final String wsUrl;
  final String nombre;
  final String rol;

  SesionGuardada copyWith({
    String? token,
    String? refreshToken,
    int? expiresAtMillis,
  }) {
    return SesionGuardada(
      token: token ?? this.token,
      refreshToken: refreshToken ?? this.refreshToken,
      expiresAtMillis: expiresAtMillis ?? this.expiresAtMillis,
      placa: placa,
      wsUrl: wsUrl,
      nombre: nombre,
      rol: rol,
    );
  }

  bool tokenExpirado({
    DateTime? ahora,
    Duration margen = const Duration(seconds: 30),
  }) {
    if (expiresAtMillis <= 0) return true;
    final instante = ahora ?? DateTime.now();
    final vence = DateTime.fromMillisecondsSinceEpoch(expiresAtMillis);
    return !instante.add(margen).isBefore(vence);
  }
}

/// Keychain (iOS) / Keystore (Android): nunca guardamos los tokens en texto plano.
class SecureStore {
  const SecureStore();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _kToken = 'auth_token';
  static const String _kRefresh = 'refresh_token';
  static const String _kExpira = 'token_expira_en';
  static const String _kPlaca = 'gps_placa';
  static const String _kWsUrl = 'gps_ws_url';
  static const String _kNombre = 'gps_nombre';
  static const String _kRol = 'gps_rol';

  Future<void> guardar(SesionGuardada sesion) async {
    await _storage.write(key: _kToken, value: sesion.token);
    await _storage.write(key: _kRefresh, value: sesion.refreshToken);
    await _storage.write(key: _kExpira, value: sesion.expiresAtMillis.toString());
    await _storage.write(key: _kPlaca, value: sesion.placa);
    await _storage.write(key: _kWsUrl, value: sesion.wsUrl);
    await _storage.write(key: _kNombre, value: sesion.nombre);
    await _storage.write(key: _kRol, value: sesion.rol);
  }

  Future<SesionGuardada?> leer() async {
    final token = await _storage.read(key: _kToken);
    if (token == null || token.isEmpty) return null;

    return SesionGuardada(
      token: token,
      refreshToken: await _storage.read(key: _kRefresh) ?? '',
      expiresAtMillis:
          int.tryParse(await _storage.read(key: _kExpira) ?? '') ?? 0,
      placa: await _storage.read(key: _kPlaca) ?? '',
      wsUrl: await _storage.read(key: _kWsUrl) ?? '',
      nombre: await _storage.read(key: _kNombre) ?? 'Conductor',
      rol: await _storage.read(key: _kRol) ?? 'CONDUCTOR',
    );
  }

  Future<void> borrar() async {
    for (final clave in [
      _kToken,
      _kRefresh,
      _kExpira,
      _kPlaca,
      _kWsUrl,
      _kNombre,
      _kRol,
    ]) {
      await _storage.delete(key: clave);
    }
  }
}
