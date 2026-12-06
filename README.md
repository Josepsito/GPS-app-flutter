# Cliente GPS (Flutter · iOS + Android)

App del **conductor**: hace login con DNI/contraseña, verifica que el rol sea
`CONDUCTOR` y empieza a enviar coordenadas al backend automáticamente, también
con la pantalla apagada o cambiando de app.

> Proyecto validado con **Flutter 3.50.1 / Dart 3.14.0**:
> `flutter analyze`, `flutter test` y `flutter build apk --debug` pasan correctamente.

---

## 1. Requisitos

- Flutter **>= 3.44** (Built-in Kotlin) con Dart `>= 3.5`. Comprueba con `flutter --version`.
- Android Studio (SDK + emulador/dispositivo) y/o Xcode (simulador/iPhone).
- Backend Spring Boot corriendo y accesible desde el celular.

## 2. Preparación (una sola vez)

```bash
cd /home/josepsito/Escritorio/proyectos/GPS/Cliente-GPS
chmod +x scripts/setup.sh
./scripts/setup.sh
```

El script:
1. Si no existen `android/` e `ios/`, ejecuta
   `flutter create . --org com.deconfort --project-name cliente_gps --platforms android,ios`.
2. Copia el `AndroidManifest.xml` con permisos (background location, foreground
   service, notificaciones) y `network_security_config.xml`.
3. Inyecta en `ios/Runner/Info.plist` las claves de ubicación, `UIBackgroundModes`
   y ATS.
4. Ejecuta `flutter pub get`.

Si ya generaste el proyecto nativo con otro paquete, puedes aplicar sólo la
configuración de plataforma repitiendo el script (es idempotente).

### Plugin de ubicación parcheado

`plugins/background_location` es una copia de `background_location 0.13.2` con
dos ajustes para Flutter moderno:

1. Se quitó de `BackgroundLocationPlugin.kt` el método legacy
   `registerWith(PluginRegistry.Registrar)` (API de Flutter v1, eliminada del
   engine). El registro sigue haciéndose con embedding v2.
2. `android/build.gradle` se migró a **Built-in Kotlin**: sin
   `kotlin-android` ni su classpath, `jvmTarget` vía `kotlin { compilerOptions }`,
   `compileSdk 35`, Java 17 y la dependencia explícita
   `androidx.localbroadcastmanager:localbroadcastmanager:1.1.0`.

**No actualices esa dependencia a la versión de pub.dev**: volverían los errores
`Unresolved reference: Registrar / context / messenger /
addRequestPermissionsResultListener` y el warning de KGP.

### UI migrada a paquetes standalone

Flutter 3.47+ deprecó `package:flutter/material.dart`. El proyecto usa
`package:material_ui/material_ui.dart` (añadido con `flutter pub add material_ui`).
Si regeneras archivos, migra los imports con:

```bash
dart fix --apply --code=migrate_design_widgets
flutter pub get
```

### Verificación

```bash
flutter analyze
flutter test
flutter build apk --debug
```

## 3. Backend + Tailscale Funnel (sin host ni dominio propio)

Tailscale termina el TLS: el backend sigue sirviendo HTTP plano en local y
Funnel expone `https://…ts.net` y `wss://…ts.net`.

### 3.1 Activar Funnel

En la consola de Tailscale: **DNS → MagicDNS** activado y **Access controls →
Funnel** habilitado. Luego, en la máquina donde corre el backend:

```bash
sudo tailscale set --operator=$USER   # una sola vez; evita sudo en lo sucesivo
tailscale funnel --bg --yes 8080      # publica 443 -> localhost:8080
tailscale funnel status
```

Verás una URL estable tipo `https://TU-MAQUINA.TU-TAILNET.ts.net` (sin `:8443`).
Si el backend está en `8443`, usa `tailscale funnel --bg --yes 8443` en su lugar.
Un **502** al hacer login significa que Funnel no está configurado o apunta a un
puerto donde no hay backend.

### 3.2 Configurar el backend

En el `.env` del backend (`Sistema-de-Gestion-de-Transportes-Per-`):

```env
SERVER_PORT=8080
GPS_WS_PATH=/ws
GPS_WS_PUBLIC_URL=wss://TU-MAQUINA.TU-TAILNET.ts.net/ws
GPS_WS_ALLOWED_ORIGINS=https://TU-MAQUINA.TU-TAILNET.ts.net
```

Reinicia el backend para que lea el `.env`. Comprueba:

```bash
curl https://TU-MAQUINA.TU-TAILNET.ts.net/api/v1/gps/config
# {"wsUrl":"wss://TU-MAQUINA.TU-TAILNET.ts.net/ws"}
```

> La máquina con el backend debe seguir encendida. Si prefieres un proxy
> (Caddy/Nginx) delante hacia `localhost:8080`, recuerda reenviar la cabecera
> `Upgrade` para que el WebSocket funcione. La app ignora un `wsUrl` que apunte
> a `localhost` y deriva el suyo desde `API_BASE_URL`, así que el rastreo sigue
> funcionando aunque te falte reiniciar el backend con el `.env` nuevo.

## 4. Ejecutar la app

```bash
flutter run \
  --dart-define=API_BASE_URL=https://TU-MAQUINA.TU-TAILNET.ts.net/api/v1
```

También puedes fijar el valor en VS Code (`launch.json`) o en tu comando de
build:

```bash
flutter build apk --release \
  --dart-define=API_BASE_URL=https://TU-MAQUINA.TU-TAILNET.ts.net/api/v1

flutter build ios --release \
  --dart-define=API_BASE_URL=https://TU-MAQUINA.TU-TAILNET.ts.net/api/v1
```

Sin `--dart-define`, el valor por defecto es `http://10.0.2.2:8080/api/v1`
(emulador de Android). Para iOS simulador usa
`--dart-define=API_BASE_URL=http://localhost:8080/api/v1`.

### Sesión estable (sin volver a iniciar sesión)

El access token dura **60 minutos** (`ACCESS_TOKEN_MINUTOS` en el backend) y la
app lo renueva **al 90 % de su vida** (a los ~54 min), antes de que venza. Si
llega un 401 por diferencia de reloj o red lenta, renueva y reintenta la
petición; si el WebSocket es rechazado, renueva y se reconecta. Todo sin mostrar
al usuario ningún error ni pantalla de login.

El refresh token es un **JWT firmado con `SECRET_KEY` que no se guarda en BD**:
no se rota al renovar y por defecto no vence (`REFRESH_TOKEN_DIAS=36500`), así
que una renovación a medias nunca deja la sesión colgada. El claim `tipo`
impide usarlo como access token.

Para probar rápido sin esperar una hora:

```bash
# backend: access token de 1 minuto
ACCESS_TOKEN_MINUTOS=1 ./mvnw spring-boot:run

# app: renovación forzada cada minuto (override opcional)
flutter run \
  --dart-define=API_BASE_URL=http://10.0.2.2:8080/api/v1 \
  --dart-define=GPS_RENOVACION_MINUTOS=1
```

Sin el override, la renovación se programa desde el `expiresAt` que reporta el
backend. El modo de renovación aparece en "Copiar diagnóstico".

Solo se pide login de nuevo si el refresh expira, si se configura una vigencia
corta (`REFRESH_TOKEN_DIAS` / `REFRESH_TOKEN_MILIS`) o si cambia `SECRET_KEY`
(esto invalida todos los tokens a la vez, sin tocar la BD).

### Permisos en el dispositivo

- **Android 10+**: tras el primer login, cuando pregunte por la ubicación,
  elige **"Permitir todo el tiempo"** (no "Sólo mientras usas la app").
- **Android 13+**: acepta la notificación: es el servicio en primer plano.
- **iOS**: elige **"Siempre"** y activa los servicios de ubicación del sistema.

## 5. Flujo implementado

1. `POST /api/v1/auth/login` con `{dni, password}` → `{token, refreshToken, expiresAt, rol, nombreCompleto}`.
   Si `rol != CONDUCTOR`, la app muestra *"Rol no permitido"* y no rastrea.
2. `GET /api/v1/gps/mi-config` con `Bearer token` → `{wsUrl, placa, idConductor,
   nombreCompleto}`. El backend valida el rol y que exista vehículo asignado.
3. Token y placa se guardan en **Keychain/Keystore** (`flutter_secure_storage`).
4. Al iniciar se abre el WS `/ws?token=…`. Cada muestra se envía por WS; si el
   canal está caído, se usa `POST /api/v1/gps/posicion` (HTTPS) y, si tampoco
   hay red, se encola en `shared_preferences` y se reenvía cada 15 s.
5. El backend persiste en `posicion_gps` y hace broadcast: la web de rastreo
   ve el móvil en tiempo real.

```json
{
  "placa": "ABC-123",
  "lat": -12.0864,
  "lng": -77.0289,
  "timestamp": "2026-11-25T10:15:30Z",
  "velocidad": 32,
  "precision": 4.5,
  "rumbo": 110
}
```

La placa **no se toma del mensaje**: el backend la deriva del JWT del handshake
(WS) o del `Authorization` (HTTPS), así que un conductor no puede suplantar a
otro vehículo.

## 6. Errores legibles

Toda falla se muestra en pantalla con **hora · título · código · mensaje**
(incluye `ErrorResponse.message` del backend y los frames `{"tipo":"error"}`
del WS): credenciales, rol no permitido, sin vehículo, sesión vencida (401/403),
sin red, timeout, GPS apagado, permisos denegados, TLS y errores del servidor.
El botón de copiar (↑ en la barra) genera un diagnóstico completo para pegar
en un reporte.

## 7. iOS sin cuenta Apple de pago

Sin Apple Developer de pago no hay TestFlight/App Store. Con un Apple ID
gratuito Xcode permite instalar en el iPhone por 7 días, pero las capacidades
de background **no son confiables**. Por eso:

- El código y `Info.plist` ya están preparados para background (`location`,
  `fetch`, permiso "Always", barra azul).
- Valida el rastreo en segundo plano con un **Android físico**.
- Si el usuario **cierra la app deslizándola desde el multitarea**, Android
  puede detener el servicio e iOS no relanza la app: el rastreo se reanuda al
  volver a abrir. Para cobertura tras un cierre forzado haría falta un plugin
  con reinicio automático (por ejemplo `flutter_background_geolocation`, de
  licencia comercial).
- Para un iPhone físico con HTTP local, ATS bloquea el tráfico claro: usa el túnel
  Tailscale (`https/wss`) o cambia temporalmente
  `NSAllowsArbitraryLoads` a `true` en `Info.plist`.

## 8. Solución de problemas

| Síntoma | Causa probable | Acción |
|---|---|---|
| `No se pudo iniciar sesión · HTTP 403` | DNI/contraseña incorrectos o usuario bloqueado | Revisa el mensaje del backend en pantalla |
| `Rol no permitido` | El usuario es administrador, no conductor | Usa un usuario con rol `CONDUCTOR` |
| `Sin vehículo` | Conductor sin `id_vehiculo` | Asígnale un vehículo en el panel web |
| `WS` desconectado pero llegan posiciones | Estás usando el respaldo HTTPS | Normal en background; revisa `GPS_WS_PUBLIC_URL` |
| Posiciones en la web pero no en BD | Placa no existe en `Vehiculo` | Registra la placa; el campo `persistida` será `false` |
| Error TLS en Tailscale | Certificado/resolución | Comprueba la URL con `curl` desde el celular |
