/// Configuración inyectada en tiempo de compilación con --dart-define.
class AppConfig {
  const AppConfig({
    required this.apiBaseUrl,
    this.renovacionCada = const Duration(minutes: 60),
  });

  /// Ejemplo con Tailscale: https://mi-maquina.mi-tailnet.ts.net/api/v1
  /// Por defecto apunta al emulador de Android; en iOS simulador usa
  /// http://localhost:8080/api/v1 y en iPhone físico mejor usa el túnel.
  static const String defaultApiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8080/api/v1',
  );

  /// Override opcional: renovación periódica fija. Por defecto 0 = se programa
  /// desde el `expiresAt` del token (al 90 % de su vida).
  static const int defaultRenovacionMinutos = int.fromEnvironment(
    'GPS_RENOVACION_MINUTOS',
    defaultValue: 0,
  );

  final String apiBaseUrl;
  final Duration renovacionCada;

  factory AppConfig.fromEnvironment() {
    return const AppConfig(
      apiBaseUrl: defaultApiBaseUrl,
      renovacionCada: Duration(minutes: defaultRenovacionMinutos),
    );
  }

  /// Quita el sufijo /api/v1 para construir la URL base del WebSocket.
  String get baseUrlSinApi {
    final uri = Uri.parse(apiBaseUrl);
    final segmentos = uri.pathSegments.where((s) => s != 'api' && s != 'v1');
    final path = segmentos.isEmpty ? '' : '/${segmentos.join('/')}';
    return '${uri.scheme}://${uri.authority}$path';
  }

  /// Convierte el esquema HTTP(S) al WebSocket equivalente.
  String get wsUrl {
    final uri = Uri.parse(baseUrlSinApi);
    final esquema = uri.scheme == 'https' ? 'wss' : 'ws';
    final path = uri.path.endsWith('/')
        ? uri.path.substring(0, uri.path.length - 1)
        : uri.path;
    return '$esquema://${uri.authority}$path/ws';
  }

  /// Prefiere la URL pública que reporta el backend, pero descarta valores
  /// que apuntan a localhost (por defecto, o con Funnel sin configurar) y
  /// usa la derivada de [apiBaseUrl] en su lugar.
  String resolverWsUrl(String publica) {
    final candidata = publica.trim();
    if (candidata.isNotEmpty) {
      final uri = Uri.tryParse(candidata);
      final local = <String>{'localhost', '127.0.0.1', '::1', '[::1]'};
      if (uri != null &&
          (uri.scheme == 'ws' || uri.scheme == 'wss') &&
          !local.contains(uri.host)) {
        return candidata;
      }
    }
    return wsUrl;
  }
}
