# Etheria · cliente Godot

Portado incremental del cliente de Etheria a Godot 4.7.2. Este directorio es un cliente separado; la API Hono, PostgreSQL y el cliente web original siguen siendo la autoridad y el respaldo.

## Ejecutar localmente

1. Mantén levantada la API Etheria en `http://127.0.0.1:4000` y la app web en `http://127.0.0.1:3001`.
2. Abre `project.godot` en Godot 4.7.2 y ejecuta `app/app.tscn` con F6/F5.
3. Inicia sesión con una cuenta existente. Si no tiene ciudad, el cliente permite elegir mundo y raza y llama al endpoint de bootstrap.

La API recibe la sesión como cookie `etheria_session`. En el cliente nativo Godot guarda esa cookie en `user://session.cfg`; el diseño global de aldea se lee por `GET /api/editor/layout` desde Next y tiene una copia de respaldo en `assets/layout/default_layout.json`. La escena no se conecta directamente a PostgreSQL.

El servidor se configura con la variable `ETHERIA_API_URL` o `etheria/api_base_url` en `project.godot`. El APK Android usa `etheria/android_api_base_url`; debe apuntar a una API pública HTTPS porque `127.0.0.1` en Android es el propio teléfono. La web se configura con `etheria/web_base_url`. Para un servidor distinto, conserva HTTPS y limita CORS al origen publicado; el export web aún requiere verificar el flujo de cookies y CORS en navegador.

Para validar la escena de aldea sin iniciar sesión, ejecuta:

```powershell
Godot_v4.7.2-stable_win64.exe --headless --path . --scene res://tests/smoke_village_runner.tscn
```

Para validar el mapa 3D, el decodificador EWM3, la malla por chunks, el descarte de trabajos obsoletos, el culling de entidades fuera de cámara, la vegetación instanciada, el clima y el movimiento de unidades:

```powershell
Godot_v4.7.2-stable_win64.exe --headless --path . --scene res://tests/smoke_world_map_runner.tscn
```

Para validar la navegación de aldea, el panel Ciudad y el mapa:

```powershell
Godot_v4.7.2-stable_win64.exe --headless --path . --scene res://tests/smoke_navigation_runner.tscn
```

Para verificar que una lectura GET reintenta un `503` transitorio sin repetir escrituras:

```powershell
Godot_v4.7.2-stable_win64_console.exe --headless --path . --scene res://tests/smoke_api_retry_runner.tscn
```

Para verificar los perfiles gráficos guardados, sombras y límites de FPS:

```powershell
Godot_v4.7.2-stable_win64_console.exe --headless --path . --scene res://tests/smoke_graphics_runner.tscn
```

## Exportar para otras plataformas

`export_presets.cfg` incluye Windows, Linux, WebGL 2, APK y AAB. Instala las plantillas 4.7.2 requeridas desde Godot y usa `scripts/export_godot.ps1` para exportar; los comandos, dependencias y límites de publicación están en [`docs/godot-migration/EXPORTS.md`](docs/godot-migration/EXPORTS.md). El script valida las plantillas, Android SDK/JDK, plantilla Gradle y keystore release antes del build.

## Estado del portado

- Implementados: autenticación básica, alta, recuperación/cierre de sesión, selección de mundo y raza, bootstrap, snapshot de ciudad, lectura del diseño compartido, escena 3D de aldea y primera vista 3D del mapa global. La pestaña Ciudad muestra recursos, producción, capacidad, edificios, unidades y colas; las cuentas regresivas se actualizan cada segundo con desfase de reloj del servidor y, al llegar a cero, solicitan una instantánea para confirmar el resultado autoritativo. Mejoras, reclutamiento y cancelaciones se procesan con la API. Operaciones conecta ataque PvP, reconocimiento de ciudades y campamentos, espionaje y rallies de alianza contra ciudades o campamentos activos; los objetivos vienen del mapa autenticado del mismo mundo y el servidor valida tropas, protección, alianza, pérdidas, resultados y horarios. El reconocimiento de campamentos consume un espía y guarda el informe en el servidor. Investigación lista tecnologías, requisitos, efectos, coste/duración y acciones de cola; la cuenta regresiva sigue el reloj del servidor y el panel continúa abierto al sincronizar. El servidor inicia o cancela cada tarea. El Mercado lista ofertas del mismo mundo, permite publicar y aceptar, enviar recursos en caravanas a otra ciudad y consultar viajes activos con ETA del servidor. Informes lista combates activos y resultados privados de la ciudad, y permite marcar como leídos los reportes compatibles. Alianzas consulta el permiso del Centro nivel 5 y conecta membresía, administración, heráldica, diplomacia, objetivos y contribuciones. Comunidad conecta chat global/alianza/privado, correo, lectura de mensajes y bloqueos a las rutas existentes; los permisos y filtros siguen siendo del servidor. Rankings incluye poder, militar, defensa, comercio, PvE y desarrollo por mundo, más la posición propia y perfiles públicos. Alertas muestra notificaciones, reportes, avisos de ataques bárbaros y presión de invierno; las alertas propias se pueden marcar leídas. Misiones, diarias y logros muestran progreso y permiten reclamar recompensas del servidor. La guía permite leer, avanzar y completar los cuatro pasos de tutorial persistidos por la cuenta. Eventos consulta el calendario activo/semanal; La Maravilla muestra el control y permite enviar un ataque de alianza con unidades propias. Seleccionar un campamento permite consultar su ejército/recompensa y lanzar una marcha con unidades propias. Ajustes guardan los volúmenes de audio y los perfiles gráficos; hay efectos variados de UI/aldea/combate, acentos de edificio posicionales y ambiente de agua limitado al mapa cuando hay cauce visible.
- Aldea 3D: terreno basado en alturas guardadas, edificios reales por raza y nivel visual, etiquetas, decoración, murallas, ruta visual inicial, farolas con ciclo de luz ligado al reloj local y un guardia animado. Tocar/clicar selecciona edificios y `Mejorar` llama al endpoint de la API; arrastrar mueve la cámara y rueda/pellizco ajusta zoom.
- WorldMap 3D (en progreso): lee config y terreno binario EWM3 del servidor, conserva las coordenadas 80.000×80.000 y los 1.200×1.200 datos de terreno, genera chunks visibles con worker, descarta trabajos de chunk obsoletos y oculta ciudades, campamentos y unidades fuera del frustum de la cámara. Relieve, ríos/lagos, bordes de región, caminos, POI y vegetación 3D por instancias; las ciudades usan castillos por raza y los campamentos modelos 3D. Las marchas se actualizan cada 15 segundos. El clima visual deriva de la semilla, bioma, humedad, elevación, región y ventana de 15 minutos; nubes 3D KayKit se desplazan con el viento y lluvia/nieve/polvo, niebla y relámpagos tienen animación. El cielo, el sol y la iluminación siguen amanecer/atardecer locales y reaccionan a nubes/relámpagos. La pestaña Mapa abre esta escena y centra la ciudad propia. Aún faltan más acciones interactivas, comparación visual completa y medir carga en Android/Web.
- Pendientes: estadísticas de unidades, investigación visual tipo árbol, editor/preview completo de heráldica y otras funciones competitivas, diálogos, pistas musicales, ambientes estacionales, pruebas de audio en dispositivo, builds release/CI y paridad móvil/web. Consulta `docs/godot-migration/PORTING_MATRIX.md`.

## Estructura

- `app/app.tscn`: autenticación, selección inicial y HUD base.
- `features/village/village_view.tscn`: vista 3D de la aldea; cámara, terreno, caminos, murallas, paisaje, decoración, farolas y aldeanos son componentes separados.
- `features/buildings/voxel_asset_registry.gd`: registro de assets voxel para la vista de aldea y el selector del editor. Inventario, licencias y flujo para reemplazar modelos en [`docs/VILLAGE_ASSETS_VOXEL.md`](docs/VILLAGE_ASSETS_VOXEL.md).
- `features/worldmap/world_map_view.tscn`: vista 3D del WorldMap con datos WorldTerrain V3 y cámara ortográfica en `features/worldmap/camera/world_map_camera.tscn`.
- `features/village/ui/city_overview.tscn`: panel responsive de recursos, edificios y colas de ciudad.
- `features/worldmap/ui/barbarian_camp_panel.tscn`, `features/combat/ui/operations_panel.tscn`, `features/research/ui/research_panel.tscn`, `features/economy/ui/market_panel.tscn`, `features/chat/ui/social_panel.tscn`, `features/profile/ui/rankings_panel.tscn`, `features/profile/ui/player_profile_panel.tscn`, `features/notifications/ui/alerts_panel.tscn`, `features/quests/ui/progression_panel.tscn`, `features/quests/ui/tutorial_panel.tscn`, `features/quests/ui/world_events_panel.tscn`, `features/app/ui/settings_panel.tscn`: paneles jugables conectados a las rutas existentes o a preferencias locales.
- `core/autoload/audio_manager.gd`: buses de audio, preferencias locales, efectos con variaciones y ambiente posicional limitado.
- `assets/3d`, `assets/ui`, `assets/audio`: packs copiados con atribución/licencias junto a cada pack.
- `docs/godot-migration`: inventario de funciones, contratos, assets, arquitectura y estado de portado.

No se modificó ni se eliminó el cliente React original ni se ejecutaron migraciones de base de datos.
