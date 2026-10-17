# Smoke tests de Godot

Los runners ejercitan escenas reales y contratos de cliente sin conectarse a PostgreSQL ni modificar el estado del servidor. Usa el lanzador para evitar que cada prueba requiera abrir el proyecto principal:

```powershell
godot --headless --path . --script res://tests/smoke_harness.gd -- hud
```

El último argumento elige el caso. `auth_session` comprueba que un login fallido preserve la sesión activa y que logout/401 autenticado limpien el estado privado:

- `auth_session`: expiración por 401 autenticado y limpieza por logout.
- `hud`: escena compartida del HUD, accesos, recursos y layouts compactos/escritorio.
- `labs`: laboratorios de ríos, iluminación y rendimiento.
- `world_map`: EWM3, worker/LOD, agua, culling, clima, vegetación y animaciones.
- `village`: edificios, selección y variantes de raza.
- `village_authoring`: validación, serialización y escenas de autoría.
- `village_editor`: herramientas, selección múltiple, transformaciones y capas.
- `navigation`: navegación y paneles del cliente.
- `graphics`: preferencias y presupuestos visuales.
- `performance`: percentiles de frame, tiempos de etapa, API anonimizada y exportación JSON.
- `api_retry`: reintentos de lectura seguros y mutaciones de un solo envío.
