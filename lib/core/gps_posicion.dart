/// Contrato exacto que espera el backend (GpsPosicionRequestDTO).
class GpsPosicion {
  GpsPosicion({
    required this.placa,
    required this.lat,
    required this.lng,
    required this.timestamp,
    this.velocidad,
    this.precision,
    this.rumbo,
  });

  final String placa;
  final double lat;
  final double lng;
  final String timestamp;
  final double? velocidad;
  final double? precision;
  final double? rumbo;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'placa': placa,
        'lat': lat,
        'lng': lng,
        'timestamp': timestamp,
        'velocidad': velocidad,
        'precision': precision,
        'rumbo': rumbo,
      };

  factory GpsPosicion.fromJson(Map<String, dynamic> json) {
    return GpsPosicion(
      placa: (json['placa'] ?? '').toString(),
      lat: (json['lat'] as num?)?.toDouble() ?? 0,
      lng: (json['lng'] as num?)?.toDouble() ?? 0,
      timestamp: (json['timestamp'] ?? '').toString(),
      velocidad: (json['velocidad'] as num?)?.toDouble(),
      precision: (json['precision'] as num?)?.toDouble(),
      rumbo: (json['rumbo'] as num?)?.toDouble(),
    );
  }
}
