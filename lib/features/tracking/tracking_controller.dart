import 'dart:async';
import 'dart:io';

import 'package:background_location/background_location.dart';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/app_error.dart';
import '../../core/config.dart';
import '../../core/gps_posicion.dart';
import '../../data/gps_api.dart';
import '../../data/gps_socket.dart';
import '../../data/outbox.dart';
import '../../data/secure_store.dart';

class TrackingController extends ChangeNotifier {
  TrackingController({
    required this.config,
    required SesionGuardada sesion,
    this.onSesionExpirada,
    GpsApi? api,
    GpsSocket? socket,
    Outbox? outbox,
    SecureStore? store,
  })  : _sesion = sesion,
        _api = api ?? GpsApi(config),
        _outbox = outbox ?? const Outbox(),
        _store = store ?? const SecureStore() {
    _socket = socket ?? GpsSocket(
          onEstado: (conectado) {
            _wsConectado = conectado;
            if (conectado) {
              _fallosWs = 0;
              _proximoIntentoWs = null;
            }
            notifyListeners();
          },
          onError: (error) {
            registrarError(error);
            if (error.sesionExpirada) _renovarYReconectarWs();
          },
          onPosicion: (_) {
            // El móvil no pinta la flota; sólo publica su posición.
          },
        );
  }

  final AppConfig config;
  SesionGuardada _sesion;
  final void Function()? onSesionExpirada;
  final GpsApi _api;
  late final GpsSocket _socket;
  final Outbox _outbox;
  final SecureStore _store;

  bool _rastreando = false;
  bool _wsConectado = false;
  bool _drenando = false;
  int _enviados = 0;
  int _pendientes = 0;
  GpsPosicion? _ultima;
  DateTime? _ultimoEnvio;
  final List<AppError> _errores = <AppError>[];
  Timer? _temporizador;
  Timer? _renovacionTimer;
  Future<bool>? _renovando;
  int _fallosRenovacion = 0;
  int _fallosWs = 0;
  DateTime? _proximoIntentoWs;

  SesionGuardada get sesion => _sesion;

  bool get rastreando => _rastreando;
  bool get wsConectado => _wsConectado;
  int get enviados => _enviados;
  int get pendientes => _pendientes;
  GpsPosicion? get ultima => _ultima;
  DateTime? get ultimoEnvio => _ultimoEnvio;
  List<AppError> get errores => List.unmodifiable(_errores);

  Future<void> iniciar() async {
    if (_rastreando) return;
    if (!await _asegurarToken()) return;
    _programarRenovacion();
    _rastreando = true;
    notifyListeners();

    _conectarWs();

    if (!await _pedirPermisos()) {
      _rastreando = false;
      notifyListeners();
      return;
    }

    try {
      await _iniciarServicioUbicacion();
    } catch (error) {
      registrarError(Errores.deExcepcion(error, titulo: 'Servicio de ubicación'));
      _rastreando = false;
      notifyListeners();
      return;
    }

    await _drenarOutbox();
    _temporizador ??= Timer.periodic(const Duration(seconds: 15), (_) async {
      if (!await _asegurarToken()) return;
      if (!_wsConectado) _conectarWs();
      await _drenarOutbox();
    });
    notifyListeners();
  }

  Future<void> detener() async {
    _temporizador?.cancel();
    _temporizador = null;
    _socket.desconectar();
    try {
      await BackgroundLocation.stopLocationService();
    } catch (_) {
      // El servicio ya estaba detenido.
    }
    _rastreando = false;
    notifyListeners();
  }

  Future<void> cerrarSesion() async {
    await detener();
    _renovacionTimer?.cancel();
    _renovacionTimer = null;
    await _store.borrar();
  }

  void registrarError(AppError error) {
    _errores.insert(0, error);
    if (_errores.length > 20) _errores.removeLast();
    debugPrint(error.toString());
    notifyListeners();
  }

  void limpiarErrores() {
    _errores.clear();
    notifyListeners();
  }

  String diagnostico() {
    final buffer = StringBuffer()
      ..writeln('Cliente GPS - diagnóstico')
      ..writeln('Fecha: ${DateTime.now().toLocal()}')
      ..writeln('Conductor: ${sesion.nombre} (${sesion.rol})')
      ..writeln('Placa: ${sesion.placa}')
      ..writeln('API: ${config.apiBaseUrl}')
      ..writeln('WS: ${config.resolverWsUrl(sesion.wsUrl)}')
      ..writeln('Token vence: '
          '${DateTime.fromMillisecondsSinceEpoch(_sesion.expiresAtMillis)}')
      ..writeln(config.renovacionCada.inMinutes > 0
          ? 'Renovación: cada ${config.renovacionCada.inMinutes} min'
          : 'Renovación: al 90 % de la vida del token')
      ..writeln('Rastreando: $_rastreando | WS conectado: $_wsConectado')
      ..writeln('Enviados: $_enviados | En cola: $_pendientes')
      ..writeln('Última posición: $_ultima')
      ..writeln('Último envío: $_ultimoEnvio')
      ..writeln('--- Errores ---');
    if (_errores.isEmpty) {
      buffer.writeln('(ninguno)');
    } else {
      for (final error in _errores) {
        buffer.writeln(error.toString());
      }
    }
    return buffer.toString();
  }

  void _conectarWs() {
    final proximo = _proximoIntentoWs;
    if (proximo != null && DateTime.now().isBefore(proximo)) return;
    _socket.conectar(config.resolverWsUrl(_sesion.wsUrl), _sesion.token);
  }

  /// Renueva el access token antes de que venza (al 90 % de su vida), de modo
  /// que el trabajador nunca vea un 401. [AppConfig.renovacionCada] permite
  /// forzar un intervalo fijo para pruebas.
  void _programarRenovacion({Duration? reintento}) {
    _renovacionTimer?.cancel();
    _renovacionTimer = null;

    if (config.renovacionCada.inMinutes > 0) {
      _renovacionTimer = Timer.periodic(config.renovacionCada, (_) {
        unawaited(_asegurarToken(force: true));
      });
      return;
    }

    Duration espera;
    if (reintento != null) {
      espera = reintento;
    } else {
      final vence = DateTime.fromMillisecondsSinceEpoch(_sesion.expiresAtMillis);
      final restante = vence.difference(DateTime.now());
      final diezPorCiento = (restante.inMilliseconds * 0.1).round();
      final margen = diezPorCiento < 5000
          ? 5000
          : (diezPorCiento > 3600000 ? 3600000 : diezPorCiento);
      espera = restante - Duration(milliseconds: margen);
      if (espera.isNegative) espera = Duration.zero;
    }
    _renovacionTimer = Timer(espera, () {
      unawaited(_asegurarToken(force: true));
    });
  }

  /// Renueva el access token antes de usarlo si está por vencer (o en modo
  /// periódico aunque no haya vencido). Las llamadas concurrentes comparten
  /// una sola renovación para no gastar el refresh token dos veces.
  Future<bool> _asegurarToken({bool force = false}) async {
    if (!force && !_sesion.tokenExpirado()) return true;

    final renovacion = _renovando;
    if (renovacion != null) return renovacion;

    final futura = _renovarToken();
    _renovando = futura;
    try {
      return await futura;
    } finally {
      _renovando = null;
    }
  }

  Future<bool> _renovarToken() async {
    debugPrint('Renovando access token...');
    try {
      final tokenAnterior = _sesion.token;
      final nuevos = await _api.renovarSesion(_sesion.refreshToken);
      _sesion = _sesion.copyWith(
        token: nuevos.token,
        refreshToken: nuevos.refreshToken,
        expiresAtMillis: nuevos.expiresAt,
      );
      await _store.guardar(_sesion);
      _fallosRenovacion = 0;
      _programarRenovacion();

      // El canal ya abierto tiene el token viejo en la URL del handshake.
      // Al rotar el access hay que volver a abrirlo, aunque siga conectado,
      // para que la próxima reconexión no use una credencial vencida.
      if (nuevos.token != tokenAnterior && _rastreando) {
        _fallosWs = 0;
        _proximoIntentoWs = null;
        _socket.desconectar();
        _conectarWs();
      }
      debugPrint('Sesión renovada hasta '
          '${DateTime.fromMillisecondsSinceEpoch(nuevos.expiresAt)}');
      notifyListeners();
      return true;
    } on AppError catch (error) {
      registrarError(error);
      if (error.sesionExpirada) {
        _notificarSesionExpirada();
        return false;
      }
      // Problemas de red: reintentar con retroceso, nunca cerrar sesión.
      _fallosRenovacion++;
      final exponente = _fallosRenovacion > 4 ? 4 : _fallosRenovacion;
      _programarRenovacion(reintento: Duration(seconds: 30 * (1 << exponente)));
      return false;
    }
  }

  /// Un 401 en el WS significa "token vencido/rechazado", no "usuario fuera".
  Future<void> _renovarYReconectarWs() async {
    _fallosWs++;
    final exponente = _fallosWs > 5 ? 5 : _fallosWs;
    _proximoIntentoWs =
        DateTime.now().add(Duration(seconds: 2 * (1 << exponente)));
    if (!await _asegurarToken(force: true)) return;
    if (_rastreando && !_wsConectado) _conectarWs();
  }

  void _notificarSesionExpirada() {
    _temporizador?.cancel();
    _temporizador = null;
    _renovacionTimer?.cancel();
    _renovacionTimer = null;
    _socket.desconectar();
    onSesionExpirada?.call();
  }

  Future<bool> _pedirPermisos() async {
    if (!await Permission.location.serviceStatus.isEnabled) {
      registrarError(AppError(
        'El GPS del celular está apagado. Actívalo y vuelve a intentarlo.',
        titulo: 'GPS desactivado',
        codigo: 'SERVICIO',
      ));
      return false;
    }

    final cuandoSeUsa = await Permission.locationWhenInUse.request();
    if (!cuandoSeUsa.isGranted) {
      registrarError(AppError(
        'Debes permitir el acceso a la ubicación para poder rastrear.',
        titulo: 'Permiso de ubicación',
        codigo: 'PERMISO',
      ));
      return false;
    }

    final siempre = await Permission.locationAlways.request();
    if (!siempre.isGranted) {
      registrarError(AppError(
        'Para rastrear en segundo plano elige "Permitir todo el tiempo" '
        '(en iPhone: "Siempre") en Ajustes → Permisos → Ubicación.',
        titulo: 'Permiso en segundo plano',
        codigo: 'PERMISO',
      ));
      return false;
    }

    if (Platform.isAndroid) {
      final notificaciones = await Permission.notification.request();
      if (!notificaciones.isGranted) {
        registrarError(AppError(
          'Android necesita permiso de notificaciones para mantener el '
          'servicio de rastreo en primer plano.',
          titulo: 'Permiso de notificaciones',
          codigo: 'PERMISO',
        ));
        return false;
      }
    }
    return true;
  }

  Future<void> _iniciarServicioUbicacion() async {
    await BackgroundLocation.setAndroidNotification(
      title: 'Rastreo GPS activo',
      message: 'Enviando tu ubicación a la flota',
      icon: '@mipmap/ic_launcher',
    );
    await BackgroundLocation.setAndroidConfiguration(5000);
    // Evita callbacks duplicados si la app se reinició.
    await BackgroundLocation.stopLocationService();
    BackgroundLocation.getLocationUpdates(_onUbicacion);
    await BackgroundLocation.startLocationService(distanceFilter: 10);
  }

  void _onUbicacion(Location ubicacion) {
    final lat = ubicacion.latitude;
    final lng = ubicacion.longitude;
    if (lat == null || lng == null) return;

    final timestamp = ubicacion.time != null
        ? DateTime.fromMillisecondsSinceEpoch(ubicacion.time!.toInt())
            .toUtc()
            .toIso8601String()
        : DateTime.now().toUtc().toIso8601String();

    final posicion = GpsPosicion(
      placa: sesion.placa,
      lat: lat,
      lng: lng,
      timestamp: timestamp,
      velocidad: ubicacion.speed,
      precision: ubicacion.accuracy,
      rumbo: ubicacion.bearing,
    );

    _ultima = posicion;
    _enviar(posicion);
    notifyListeners();
  }

  Future<void> _enviar(GpsPosicion posicion) async {
    if (_socket.enviar(posicion)) {
      _registrarEnvio();
      return;
    }
    await _enviarPorHttp(posicion);
  }

  void _registrarEnvio() {
    _enviados++;
    _ultimoEnvio = DateTime.now();
  }

  Future<void> _enviarPorHttp(GpsPosicion posicion) async {
    if (!await _asegurarToken()) {
      await _outbox.agregar(posicion);
      _pendientes = (await _outbox.leer()).length;
      notifyListeners();
      return;
    }
    try {
      await _api.enviarPosicion(_sesion.token, posicion);
      _registrarEnvio();
      notifyListeners();
    } on AppError catch (error) {
      if (error.sesionExpirada && await _asegurarToken(force: true)) {
        try {
          await _api.enviarPosicion(_sesion.token, posicion);
          _registrarEnvio();
          notifyListeners();
          return;
        } on AppError catch (reintentado) {
          registrarError(reintentado);
          await _outbox.agregar(posicion);
          _pendientes = (await _outbox.leer()).length;
          notifyListeners();
          return;
        }
      }
      registrarError(error);
      await _outbox.agregar(posicion);
      _pendientes = (await _outbox.leer()).length;
      notifyListeners();
    }
  }

  Future<void> _drenarOutbox() async {
    if (_drenando) return;
    _drenando = true;
    try {
      if (!await _asegurarToken()) return;
      final pendientes = await _outbox.leer();
      if (pendientes.isEmpty) {
        _pendientes = 0;
        return;
      }

      final fallidos = <GpsPosicion>[];
      for (final posicion in pendientes) {
        try {
          await _api.enviarPosicion(_sesion.token, posicion);
          _registrarEnvio();
        } on AppError catch (error) {
          if (error.sesionExpirada && await _asegurarToken(force: true)) {
            try {
              await _api.enviarPosicion(_sesion.token, posicion);
              _registrarEnvio();
              continue;
            } on AppError catch (reintentado) {
              registrarError(reintentado);
              fallidos.add(posicion);
              continue;
            }
          }
          registrarError(error);
          if (error.sesionExpirada) break;
          fallidos.add(posicion);
        }
      }
      await _outbox.reemplazar(fallidos);
      _pendientes = fallidos.length;
    } catch (error) {
      registrarError(Errores.deExcepcion(error, titulo: 'Cola de posiciones'));
    } finally {
      _drenando = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _temporizador?.cancel();
    _renovacionTimer?.cancel();
    _socket.desconectar();
    _api.cerrar();
    super.dispose();
  }
}
