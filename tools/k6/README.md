# Pruebas de carga del HUD y WebSocket

`realtime-hud.js` ejecuta un escenario **de solo lectura**: consulta el resumen
HUD de cada cuenta de prueba, pide un ticket de un solo uso, autentica un socket,
comprueba la suscripción a su mundo, verifica que se deniegue una sala privada
adivinable y mantiene la conexión enviando `PING`. En modo `RECONNECT_PROBE`
abre dos sockets secuenciales con tickets nuevos y reanuda desde el cursor
recibido. No crea construcciones, tropas, mensajes ni movimientos.

## Límites y protección del destino

- No existe modo de producción y se rechazan los dominios públicos de Etheria.
- `TARGET_ENV=local` solo admite loopback. Para staging hay que declarar el
  opt-in explícito y ambos hosts exactos en `STAGING_HOST_ALLOWLIST`.
- El gateway limita tickets a 20 solicitudes por minuto y conexiones nuevas a
  40 por IP. El test usa como máximo 15 inicios por minuto (10 en modo de
  reconexión) para una sola IP.
- Se necesita una cuenta, ciudad, mundo y sesión distintos por conexión. La
  misma cuenta tiene un máximo de cinco sockets, por lo que el script requiere
  `userId`, cookie, `cityId` y `worldId` únicos en cada fixture.
- Para 100/500/1.000 conexiones, el generador mantiene sockets mientras escala
  la llegada a ese objetivo. Con el límite actual, el ramp-up tarda como mínimo
  aproximadamente 7/34/67 minutos; el test agrega 30 segundos de permanencia.
  Las etapas grandes también consumen memoria en la máquina que ejecuta k6.

Guardá las sesiones **fuera del repositorio** en un archivo JSON con permisos
locales adecuados:

```json
[
  {
    "userId": "test-user-001",
    "cityId": "test-city-001",
    "worldId": "test-world",
    "cookie": "matecito_session=SESSION_SECRET"
  }
]
```

No agregues fixtures, cookies ni tokens a Git, logs o capturas. Cada usuario de
prueba debe pertenecer a un mundo de test aislado.

## Ejemplo local (PowerShell)

```powershell
$env:TARGET_ENV = 'local'
$env:API_BASE_URL = 'http://127.0.0.1:4000'
$env:REALTIME_URL = 'ws://127.0.0.1:4000'
$env:AUTH_FIXTURES_FILE = 'C:\etheria-test-only\fixtures.json'
$env:TARGET_CONNECTIONS = '5'
$env:MAX_CONNECTION_STARTS_PER_MINUTE = '10'
k6 run .\tools\k6\realtime-hud.js
```

Prueba breve de resync, sin mutaciones:

```powershell
$env:RECONNECT_PROBE = 'true'
$env:TARGET_CONNECTIONS = '5'
$env:MAX_CONNECTION_STARTS_PER_MINUTE = '10'
k6 run .\tools\k6\realtime-hud.js
```

Para staging, `API_BASE_URL` y `REALTIME_URL` deben ser los hosts de prueba
exactos; además se requiere:

```powershell
$env:TARGET_ENV = 'staging'
$env:STAGING_HOST_ALLOWLIST = 'api.staging.example.test,ws.staging.example.test'
$env:ALLOW_STAGING_LOAD_TESTS = 'I_UNDERSTAND_THIS_IS_NOT_PRODUCTION'
```

Usá solo datos de prueba y comenzá con `TARGET_CONNECTIONS=5`; subí a 25,
100, 500 y 1.000 únicamente si el entorno aislado y el generador tienen
capacidad. El script reporta `http_req_duration`, errores, autenticación y
latencia de `PONG`; k6 también conserva sus métricas de socket. Como no inyecta
eventos de juego, **no mide latencia de entrega del outbox ni ráfagas de
construcción/batalla**. Para eso hace falta un mundo descartable y un productor
de eventos de test separado de la economía real.

El test no se ejecutó en este cambio: no había k6 disponible ni un entorno de
staging aislado con fixtures verificados. No apuntar a la base local del juego
ni a producción.
