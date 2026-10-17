# Estructura del proyecto Godot

## Estructura activa

El proyecto está organizado por aplicación, servicios transversales y features. Las escenas jugables y sus scripts permanecen juntos; el servidor Hono/PostgreSQL sigue siendo la fuente autoritativa de estado y reglas.

```text
app/                         arranque, login y navegación
core/autoload/               servicios globales y estado de presentación
core/network/                cliente HTTP y contratos compartidos
features/<feature>/          lógica, escenas y UI agrupadas por dominio
  village/                   aldea, autoría y composición compartida
  worldmap/                  mapa estratégico y cámara 3D
  buildings/, units/, city/  entidades y acciones propias de cada sistema
  combat/, economy/, heraldry/  pantallas y controladores por dominio
shared/                      UI, entorno, materiales, shaders y audio comunes
assets/{2d,3d,audio,materials,layout,ui}/ packs agrupados por origen, licencias/atribuciones conservadas
dev/                         laboratorios de modelos y escenas
addons/                      plugins de editor
scripts/                     exportación e infraestructura local (no gameplay)
tests/                       escenas de smoke y pruebas automatizadas
docs/                        arquitectura, contratos, inventarios y paridad
android/, builds/, user/     plantillas/salidas y datos locales, no features
```

| Área | Implementación activa |
| --- | --- |
| Arranque y pantallas | `app/app.tscn`; `app/auth_screen.tscn` presenta login/registro y elección de mundo/raza por señales; `app/app_root.gd` coordina API y navegación. `ScreenRoot` contiene autenticación o el juego. |
| Vista de juego | `app/game_shell.tscn`: `WorldLayer/ViewportHost/GameViewport/SceneSlot`; `HudLayer/VillageHUD` y `ModalLayer` permanecen fuera del viewport 3D. |
| Servicios globales | `core/autoload/` y `core/network/`; nombres de autoload estables para API, audio, gráficos, heráldica y reloj. |
| Aldea | `features/village/`: escena, autoría y datos; cámara (`camera/village_camera_rig.gd`), terreno, caminos, murallas, iluminación, paisaje, edificios, decoración, farolas y NPC están separados en componentes. `ui/village_hud.tscn` es el HUD real de Play; recibe datos y emite navegación al coordinador de aplicación. |
| Edificios | `features/buildings/village_building_renderer.tscn` monta modelos reales y de planificación desde el snapshot y el diseño; cada tipo tiene una escena visual propia en features/buildings/<tipo>/ que instancia el contenedor común con área de selección, efectos, luces y puntos VFX. El Ayuntamiento conserva su laboratorio Inspector. |
| Comunidad | `features/chat/social_feature_controller.tscn` administra el panel de chat/correo/bloqueos y sus solicitudes/respuestas API; `app_root.gd` lo monta en `ModalLayer` y conserva la navegación global. |
| Alianzas | `features/alliance/alliance_feature_controller.tscn` administra la carga y acciones de miembros, roles, liderazgo, diplomacia y objetivos; el root sólo refresca la ciudad tras una mutación y vuelve a abrir el panel. |
| Operaciones militares | `features/combat/operations_feature_controller.tscn` administra destinos, ataques, scout, espionaje y rallies; el root sólo actualiza el snapshot global tras las operaciones completadas. |
| Alertas | `features/notifications/alerts_feature_controller.tscn` administra notificaciones, informes, alertas bárbaras y presión estacional; el root mantiene la navegación y el estilo global de modales. |
| Progreso | `features/quests/quest_feature_controller.tscn` administra misiones, tareas diarias, logros, tutorial, reclamos y el evento de primera visita al mapa; el root sólo sincroniza la ciudad tras cobrar. |
| Perfil | `features/profile/profile_feature_controller.tscn` administra rankings por mundo/categoría y perfiles públicos. |
| Heráldica | `features/heraldry/heraldry_feature_controller.tscn` administra el editor y el guardado del emblema; `EtheriaHeraldry` en `core/autoload/` rasteriza escudos y banderas para las vistas. |
| Economía | `features/economy/market_feature_controller.tscn` administra ofertas, movimientos, destinos de caravanas y acciones del mercado; el root refresca estado tras mutaciones. |
| Mundo global | `features/worldmap/world_events_feature_controller.tscn` administra eventos y La Maravilla; el root sincroniza ciudad tras enviar un ataque. |
| Campamentos | `features/worldmap/barbarian_camp_feature_controller.tscn` administra defensas, ataques y reconocimiento de campamentos seleccionados en el mapa. |
| Combate | `features/combat/operations_feature_controller.tscn` administra operaciones/rallies y `battle_reports_feature_controller.tscn` informes/lecturas; reglas y resultados siguen del lado del servidor. |
| Acciones de ciudad | `features/city/city_actions_feature_controller.tscn` administra mejorar/construir edificios, entrenar unidades, investigar y cancelar colas. Emite una sincronización; la aplicación conserva el snapshot autoritativo y la navegación. |
| WorldMap | `features/worldmap/`: renderer 3D, cámara, clima/ciclo día-noche, vegetación por `MultiMesh`, rutas, ciudades/campamentos/marchas y capas de regiones/POI como componentes; decodificador EWM3, constructor puro de mallas de terreno/bioma/agua y `WorldMapChunkManager` para worker, cola, LOD, visibilidad y ciclo de vida. La vista coordina API y estado estratégico. |
| UI | Las escenas de producto están en features/<propietario>/ui/; tema, botones, paneles, barra de progreso, tooltip, contadores y fondo modal reutilizables están en shared/ui/. |
| Recursos compartidos | `shared/environment/`, `shared/materials/`, `shared/shaders/` y `shared/ui/`; audio global en `core/autoload/audio_manager.gd` y fuentes en `assets/audio/`. |
| Assets | `assets/` conserva agrupación por pack y sus licencias/atribuciones junto a los archivos fuente. |
| Herramientas | `dev/scene_lab.tscn`, `features/village/authoring/` y `addons/etheria_village_editor/`. |
| Pruebas y documentación | `tests/`, `docs/` y `docs/godot-migration/`. |

## Escenas para trabajar en aislamiento

- `dev/scene_lab.tscn`: explora los modelos GLB/GLTF incluidos, filtra por nombre, centra el objeto y prueba día, atardecer y noche. Arrastre rota; rueda cambia el zoom; `R` restablece la cámara.
- `dev/lighting_lab.tscn`: prueba el Ayuntamiento con el cielo compartido y permite comparar presets o seguir el reloj del servidor.
- `dev/performance_lab.tscn`: laboratorio local de `MultiMeshInstance3D` para comparar densidades y revisar contadores del renderer.
- `dev/river_test.tscn`: prueba aislada el generador de terreno/agua que comparte WorldMap; permite cambiar ancho del cauce y lago.
- `dev/village_hud_lab.tscn`: muestra la escena productiva `features/village/ui/village_hud.tscn` con datos de muestra, sin iniciar sesión ni conectar a la API.
- `app/game_shell.tscn`: contiene la composición jugable reusable y reemplaza solamente el hijo de `SceneSlot` al alternar entre aldea y WorldMap.
- `features/village/village_view.tscn`: contiene raíces por sistema. Terreno, caminos, murallas, iluminación, cámara, paisaje, edificios, decoración, farolas y NPC son componentes de escena; el coordinador los configura con el diseño y la ciudad.
- `features/village/authoring/village_authoring.tscn`: abre la composición y el editor compartidos por Play y la autoría.
- `features/village/ui/village_hud.tscn`: HUD productivo responsive. `dev/village_hud_lab.tscn` lo muestra con datos de muestra y sin login/API; ambos usan exactamente la misma escena.
- `features/worldmap/world_map_view.tscn`: coordina API/EWM3, terreno y cámara; `terrain/world_map_chunk_manager.tscn` administra cola/LOD y utiliza `terrain/world_map_chunk_builder.gd` para crear mallas en el worker; `vegetation/world_map_vegetation.tscn`, `roads/world_map_roads.tscn`, `entities/world_map_entities.tscn` y `points/world_map_points.tscn` controlan flora, caminos, ciudades/campamentos/marchas y regiones/POI; clima e iluminación día/noche están en `weather/world_map_weather.tscn`.
- `features/worldmap/terrain/world_map_chunk_manager.tscn`: administra el worker, la cola de peticiones visibles, el LOD por zoom y la creación/liberación de mallas. Sólo procesa arrays fuera del hilo principal; Godot crea recursos visuales en el hilo principal.
- `features/buildings/village_building_renderer.tscn`: monta y etiqueta edificios de ciudad y de planificación, resuelve modelo por raza/tier/selección y expone los mismos nodos al editor para selección/transformación.
- `features/buildings/town_hall/town_hall.tscn`: permite probar variantes de raza, nivel y escala; en Play, las escenas visuales por tipo envuelven el contenedor común y conservan el modelo elegido en el diseño.
- `shared/environment/sky/etheria_sky.tscn`: preview aislado del ciclo día/noche con hora fija o reloj compartido.

Abrir un laboratorio con **F6** para ejecutar la escena actual. Los modelos se leen de los packs locales; no se duplican.

## Estado de las etapas

1. **Estructura y laboratorio:** app, core, shared, dev y addons ya tienen su ubicación objetivo; `dev/` incluye catálogo de modelos, HUD, iluminación, cauces y medición local de rendimiento.
2. **Aldea:** escena y sistemas visuales separados en componentes para terreno, caminos, murallas, ambiente/iluminación, paisaje exterior, edificios, cámara, decoración, farolas y NPC. El coordinador conserva el estado de ciudad y las herramientas del editor.
3. **Edificios:** cada tipo usa una escena visual editable que instancia el contenedor compartido para edificios reales y modelos de planificación. Raza, nivel, modelo y coordenadas siguen viniendo de ciudad/diseño/API.
4. **WorldMap:** cámara, clima/día-noche, vegetación por lotes, rutas, ciudades/campamentos/marchas, regiones/POI, shaders/materiales, decodificación EWM3, generación de mallas y gestión de chunks están separados; la vista coordina solicitudes y presenta estado.
5. **Interfaz:** pantallas migradas a su feature; tema compartido y escenas reutilizables de botón, panel, contador, barra de progreso, tooltip, fondo modal y capas HUD/modal.

`auth_screen.tscn` y `game_shell.tscn` aíslan la presentación de autenticación y la composición jugable. Chat, alianzas, acciones militares, campamentos, informes, notificaciones, progreso, perfiles, heráldica, mercado, eventos globales y acciones de ciudad ya gestionan sus solicitudes/respuestas en controladores de feature. `app_root.gd` conserva los flujos globales: autenticación, bootstrap, navegación, snapshots, carga de diseño y coordinación de refrescos entre vistas. No conectar Godot directamente a PostgreSQL, no mover reglas del servidor al cliente y mantener sólo un renderer 3D activo en dispositivos móviles.
