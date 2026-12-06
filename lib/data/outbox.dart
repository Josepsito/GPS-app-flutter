import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/gps_posicion.dart';

/// Cola persistente de posiciones que no se pudieron enviar (sin conexión).
/// Se drena al reconectar o cada 15 s mientras el rastreo está activo.
class Outbox {
  const Outbox();

  static const String _clave = 'gps_outbox_v1';
  static const int _maximo = 200;

  Future<SharedPreferences> _prefs() => SharedPreferences.getInstance();

  Future<List<GpsPosicion>> leer() async {
    final prefs = await _prefs();
    final crudos = prefs.getStringList(_clave) ?? <String>[];
    return crudos
        .map((s) => GpsPosicion.fromJson(jsonDecode(s) as Map<String, dynamic>))
        .toList();
  }

  Future<void> agregar(GpsPosicion posicion) async {
    final prefs = await _prefs();
    final crudos = prefs.getStringList(_clave) ?? <String>[];
    crudos.add(jsonEncode(posicion.toJson()));
    while (crudos.length > _maximo) {
      crudos.removeAt(0);
    }
    await prefs.setStringList(_clave, crudos);
  }

  Future<void> reemplazar(List<GpsPosicion> posiciones) async {
    final prefs = await _prefs();
    await prefs.setStringList(
      _clave,
      posiciones.map((p) => jsonEncode(p.toJson())).toList(),
    );
  }
}
