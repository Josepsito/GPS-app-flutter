import 'package:cliente_gps/core/config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppConfig', () {
    test('deriva la URL base y el WebSocket desde /api/v1', () {
      const config = AppConfig(
        apiBaseUrl: 'https://mi-maquina.mi-tailnet.ts.net/api/v1',
      );

      expect(
        config.baseUrlSinApi,
        'https://mi-maquina.mi-tailnet.ts.net',
      );
      expect(
        config.wsUrl,
        'wss://mi-maquina.mi-tailnet.ts.net/ws',
      );
    });

    test('conserva un prefijo de ruta cuando existe', () {
      const config = AppConfig(
        apiBaseUrl: 'https://ejemplo.com/gps/api/v1',
      );

      expect(config.baseUrlSinApi, 'https://ejemplo.com/gps');
      expect(config.wsUrl, 'wss://ejemplo.com/gps/ws');
    });

    test('acepta http del emulador y genera ws', () {
      const config = AppConfig(apiBaseUrl: 'http://10.0.2.2:8080/api/v1');

      expect(config.wsUrl, 'ws://10.0.2.2:8080/ws');
    });

    test('descarta el ws://localhost que reporta el backend sin Funnel', () {
      const config = AppConfig(
        apiBaseUrl: 'https://cachyos-x8664.feist-agama.ts.net/api/v1',
      );

      expect(
        config.resolverWsUrl('ws://localhost:8080/ws'),
        'wss://cachyos-x8664.feist-agama.ts.net/ws',
      );
      expect(
        config.resolverWsUrl(''),
        'wss://cachyos-x8664.feist-agama.ts.net/ws',
      );
    });

    test('respeta la URL pública del backend cuando es remota', () {
      const config = AppConfig(apiBaseUrl: 'http://10.0.2.2:8080/api/v1');

      expect(
        config.resolverWsUrl('wss://otro.ts.net/ws'),
        'wss://otro.ts.net/ws',
      );
    });
  });
}
