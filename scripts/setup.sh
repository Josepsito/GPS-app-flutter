#!/usr/bin/env bash
# Genera el andamiaje nativo (si no existe), aplica permisos iOS/Android y
# descarga dependencias. Ejecutar una vez desde la raíz de Cliente-GPS.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ ! -d android ] || [ ! -d ios ]; then
  echo "==> Creando proyectos nativos (android/, ios/)..."
  flutter create . --org com.deconfort --project-name cliente_gps --platforms android,ios
fi

echo "==> Aplicando AndroidManifest.xml y network_security_config.xml..."
mkdir -p android/app/src/main/res/xml
cp platform_config/AndroidManifest.xml android/app/src/main/AndroidManifest.xml
cp platform_config/network_security_config.xml android/app/src/main/res/xml/network_security_config.xml

echo "==> Aplicando claves de iOS en Info.plist..."
python3 - <<'PY'
import plistlib
from pathlib import Path

ruta = Path('ios/Runner/Info.plist')
info = plistlib.loads(ruta.read_bytes())
info.update({
    'NSLocationWhenInUseUsageDescription':
        'Necesitamos tu ubicación para enviar la posición del bus a la flota.',
    'NSLocationAlwaysAndWhenInUseUsageDescription':
        'El rastreo continúa en segundo plano para que la flota vea el bus en vivo.',
    'NSLocationAlwaysUsageDescription':
        'El rastreo continúa en segundo plano para que la flota vea el bus en vivo.',
    'UIBackgroundModes': ['location', 'fetch'],
    'NSAppTransportSecurity': {
        'NSAllowsArbitraryLoads': False,
        'NSAllowsLocalNetworking': True,
    },
    'NSLocalNetworkUsageDescription':
        'Se usa para conectarse al servidor GPS de la red local durante las pruebas.',
})
ruta.write_bytes(plistlib.dumps(info))
PY

echo "==> flutter pub get..."
flutter pub get

echo "Listo. Ahora (elige un dispositivo Android/iOS conectado):"
echo "  flutter devices"
echo "  flutter run --dart-define=API_BASE_URL=https://TU-MAQUINA.TU-TAILNET.ts.net/api/v1"
