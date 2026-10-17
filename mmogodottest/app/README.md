# Aplicación Godot

- `app.tscn` es la entrada declarada en `project.godot`.
- `auth_screen.tscn` + `auth_screen.gd` poseen la presentación de login/registro y la selección de mundo/raza. Emiten señales con datos validados de formulario; no hacen peticiones ni guardan sesión.
- `app_root.gd` coordina autenticación/sesión, bootstrap, navegación, snapshots globales y sincronización entre vistas. Valida el mundo/raza y monta features sin absorber sus operaciones particulares.
- `features/chat/social_feature_controller.tscn` administra el panel de comunidad y su ciclo de solicitudes/respuestas (chat, correo, destinatarios y bloqueos); la aplicación lo monta en la capa modal compartida.
- `features/alliance/alliance_feature_controller.tscn` administra carga, mutaciones y errores del panel de alianzas (miembros, roles, liderazgo, diplomacia y objetivos); al completar una mutación emite una señal y la aplicación refresca el snapshot autoritativo.
- `features/combat/operations_feature_controller.tscn` administra destinos, ataques, reconocimiento, espionaje y rallies; al completar una operación emite la sección a restaurar y la aplicación refresca el snapshot autoritativo.
- `features/notifications/alerts_feature_controller.tscn` administra notificaciones, informes, alertas bárbaras y presión estacional, incluyendo el refresco de lectura de la pestaña activa.
- `features/quests/quest_feature_controller.tscn` administra misiones, tareas diarias, logros, tutorial y el evento de primera visita al mapa; la aplicación sólo refresca la ciudad y reabre la sección tras cobrar una recompensa.
- `features/profile/profile_feature_controller.tscn` administra rankings por mundo/categoría y perfiles públicos vinculados desde los resultados.
- `features/heraldry/heraldry_feature_controller.tscn` administra el editor del emblema de jugador y su guardado autenticado; `EtheriaHeraldry` provee el render compartido para perfil, bandera y mapa.
- `features/economy/market_feature_controller.tscn` administra ofertas, ciudades destino, movimientos, aceptaciones y caravanas; la aplicación sincroniza la ciudad tras las mutaciones.
- `features/worldmap/world_events_feature_controller.tscn` administra eventos globales y La Maravilla; la aplicación refresca la ciudad después de confirmar un ataque.
- `features/worldmap/barbarian_camp_feature_controller.tscn` administra la selección de campamento, defensas, ataques y reconocimiento; la aplicación sólo sincroniza la ciudad al completar acciones.
- `features/combat/battle_reports_feature_controller.tscn` administra informes de batalla, enfrentamientos activos y estado de lectura desde la API.
- `features/city/city_actions_feature_controller.tscn` administra mejoras/construcciones, entrenamiento, investigación y cancelación de colas; al finalizar emite el pedido para que la aplicación actualice el snapshot de ciudad.
- `game_shell.tscn` posee la composición de juego: `WorldLayer/ViewportHost/GameViewport/SceneSlot`, `HudLayer/VillageHUD` y `ModalLayer`. El `SceneSlot` mantiene una sola escena 3D activa (aldea o WorldMap); HUD y paneles se dibujan fuera del viewport 3D.
- `game_shell.gd` crea/cambia vistas, configura el HUD y transmite solicitudes por señales; no aplica reglas de juego ni accede a PostgreSQL.
- `core/` conserva servicios de API, audio, heráldica, calidad gráfica y reloj. `app_root.gd` mantiene autenticación/sesión, bootstrap, navegación, carga de layout y snapshots globales, refrescos cruzados y presentación modal. Los controladores de feature gestionan las solicitudes y respuestas de sus dominios; la aplicación sólo aplica la sincronización global cuando el servidor confirma una mutación.
