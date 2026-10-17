# Referencia funcional — Etheria v2

Revisión estática del repositorio `32bitsarg/Etheriav2`, rama `main`, commit `2910aae` (6 de octubre de 2026). Este documento describe las funciones visibles del producto, las rutas HTTP y las funciones exportadas de dominio y cliente encontradas en el código. Los helpers privados se documentan por módulo cuando forman parte de un flujo, pero no se enumeran uno por uno.

## 1. Mapa del proyecto

| Área | Ubicación | Responsabilidad |
|---|---|---|
| Web | `apps/web/app`, `apps/web/src` | Next.js 15 y React 19: páginas, HUD, render del mundo y la aldea, formularios y cliente de API. PixiJS 8 dibuja el mapa y la aldea; Zustand mantiene estado de interfaz y TanStack Query consulta/muta el servidor. |
| API | `apps/api/src` | API Hono: autenticación, reglas del juego, operaciones sociales, mundo, administración y workers. |
| API programada | `apps/api/api/cron` | Handlers de cron para procesar colas, estaciones, campamentos bárbaros y bots en despliegues serverless. |
| Tipos compartidos | `packages/shared/src` | Tipos y esquemas Zod compartidos entre cliente y servidor para ciudades, recursos, combate, alianzas, temporadas, mapas y solicitudes. |
| Persistencia | `packages/database` y `apps/api/src/infrastructure` | Cliente Prisma y adaptador de compatibilidad para la API antigua `db.from(...)`. |
| Aplicación móvil | `android` y plugins Capacitor del monorepo | Contenedor Android y acceso a vibración, notificaciones locales, preferencias, compartir y mantener la pantalla activa. |

El servidor Hono publica rutas relativas como `/city/:id`; Next.js las expone bajo `/api/:path*` y las reescribe a `NEXT_PUBLIC_API_URL`. El servidor local de API usa el puerto 4000 por defecto. El arranque carga configuraciones y mundo, activa los workers y abre el puerto; el terreno se genera bajo demanda.

### Arranque y middleware

- `ensureGameConfigsLoaded()` carga edificios, unidades, tecnologías y mundo inicial una sola vez por proceso.
- `createApiApp()` crea Hono, conecta middleware, métricas, `/health` y todos los routers. `app` es la instancia exportada.
- `bootstrap()` (en `apps/api/src/index.ts`) inicializa configuraciones, inicia workers y abre el servidor HTTP sin esperar la generación ni el render de terreno.
- `setupMiddleware(app)` configura logging, CORS y conversión de errores HTTP/Zod a respuestas JSON.
- `requireAuth()` valida cookie de sesión, rechaza usuarios suspendidos y agrega `userId` al contexto; `requireMatecitoAuth` es un alias de compatibilidad.
- `requireAdmin()` exige `X-Admin-Secret` y responde 503 si `ADMIN_SECRET` no está configurado.
- `rateLimit()` aplica límites por dirección/request y `userRateLimit()` por usuario autenticado; los contadores son locales al proceso.

## 2. Funciones del juego

- **Cuenta y sesión:** registro, inicio/cierre de sesión, consulta de usuario actual y persistencia de sesiones. Las contraseñas se derivan con scrypt y el token de sesión se guarda como hash.
- **Ciudades y economía:** creación de ciudad inicial, asignación de coordenadas, producción y almacenamiento de recursos, edificios, colas de construcción, entrenamiento, investigación y cancelación de colas.
- **Combate y exploración:** ataques entre ciudades y contra campamentos, cálculo de batalla/saqueo/tiempo de viaje, informes, exploración con espías, misiones y detección de espías.
- **Mundo:** varios mundos configurables, mapa procedural, terreno en tiles e imágenes de vista general, regiones, puntos de interés, ciudades, movimientos y rutas transitables.
- **Bárbaros:** generación y escalado de campamentos, ejércitos por arquetipo, movimiento/duelos/comercio de campamentos, ataques automáticos a ciudades y recompensas.
- **Estaciones e invierno:** ciclo de estaciones por mundo y fase/intensidad, ajustes de producción, presión invernal y consumo de alimentos.
- **Juego social:** alianzas, roles, diplomacia, objetivos compartidos, chat global/alianza/privado, correo, bloqueos y moderación.
- **Progresión y eventos:** misiones de historia, misiones diarias, logros, feed de actividad, tutorial, eventos diarios/semanales, rankings, rally de alianza, conquista y Maravilla Mundial.
- **Bots:** población de bots, selección de acciones, memoria, ejecución de decisiones, métricas y bitácora administrativa.
- **Administración:** operación de servicios, métricas de rendimiento, estadísticas, gestión de usuarios/chat/bots y edición de mundo/terreno.

## 3. API HTTP

Los paths de esta sección son relativos a Hono. En el navegador normalmente se consumen con prefijo `/api`. “Pública” significa que la ruta no aplica `requireAuth()` en el router; las rutas marcadas “sesión” requieren cookie autenticada y “admin” requieren secreto de administración.

### Salud y autenticación

| Método y ruta | Función |
|---|---|
| `GET /health` | Estado básico y hora del servidor. |
| `POST /auth/register` | Registra usuario y crea sesión; aplica validación y límite de intentos. |
| `POST /auth/login` | Inicia sesión con email/contraseña; aplica validación y límite de intentos. |
| `POST /auth/logout` | Revoca la sesión y limpia cookie. |
| `GET /auth/me` | Devuelve la identidad autenticada. |

### Ciudades y juego principal

Todas las rutas de esta tabla requieren sesión salvo donde se indica. Las acciones de juego tienen además límites de frecuencia en el servidor.

| Método y ruta | Función |
|---|---|
| `POST /city/bootstrap` | Prepara o recupera el estado inicial de juego del usuario. |
| `POST /city/create` | Pública, flujo invitado con límite de frecuencia: crea usuario placeholder y ciudad inicial. |
| `GET /city/list/all` | Lista ciudades visibles para el mapa. Pública. |
| `GET /city/ranking/all` | Devuelve el ranking global usado por la interfaz. Pública. |
| `PATCH /city/:id/name` | Renombra una ciudad propia. |
| `GET /city/world-map` | Obtiene configuración y entidades para el mapa. Pública. |
| `GET /city/world/movements` | Lee movimientos activos de tropas/caravanas. |
| `GET /city/:id/play-initial` | Snapshot inicial del cliente, incluyendo estado de ciudad y datos de juego asociados. |
| `GET /city/:id/public` | Perfil público de ciudad/jugador. Pública. |
| `GET /city/:id` | Obtiene estado completo de una ciudad propia. |
| `POST /city/:id/build` | Inicia construcción. |
| `POST /city/:id/buildings/:buildingId/upgrade` | Inicia mejora de edificio. |
| `POST /city/:id/build-queues/:queueId/cancel` | Cancela una construcción y calcula reembolso/reordena cola. |
| `POST /city/:id/train` | Encola entrenamiento de unidades. |
| `POST /city/:id/training-queues/:queueId/cancel` | Cancela entrenamiento. |
| `POST /city/:id/attack` | Envía unidades contra otra ciudad. |
| `POST /city/:id/trade` | Envía recursos a otra ciudad. |
| `GET /city/:id/queue` | Lee colas de construcción, entrenamiento e investigación. |
| `GET /city/:id/battles/reports` | Lista informes de batalla. |
| `POST /city/:id/battles/reports/:reportId/read` | Marca un informe de batalla como leído. |
| `GET /city/:id/battles/active` | Lista batallas/marchas activas. |
| `GET /city/:id/techs` | Devuelve tecnologías y bonificaciones de la ciudad. |
| `POST /city/:id/research` | Inicia investigación. |
| `POST /city/:id/research-queues/:queueId/cancel` | Cancela investigación. |

### Mundo, exploración y entorno

| Método y ruta | Acceso y función |
|---|---|
| `GET /worlds` | Pública: mundos activos. |
| `GET /worlds/:id/config` | Pública: configuración del mundo. |
| `GET /world/config` | Pública: configuración activa. |
| `GET /world/season` | Pública: estado de estación; inicializa estado si falta. |
| `GET /world/state` | Pública: snapshot de temporada, zonas, campamentos y mundo. |
| `POST /world/scout` | Sesión: explora ciudad/campamento. |
| `GET /world/regions` | Pública: regiones del mapa. |
| `GET /world/region-map` | Pública: datos de región rasterizados para la vista. |
| `GET /world/points-of-interest` | Pública: puntos de interés. |
| `GET /world/barbarians` | Pública: campamentos activos. |
| `GET /world/barbarians/:id` | Pública: detalle de campamento. |
| `POST /world/barbarians/:id/attack` | Sesión: lanza ataque a campamento. |
| `GET /world/barbarian-alerts/:cityId` | Sesión: alertas de ataque a una ciudad. |
| `POST /world/barbarian-alerts/:id/read` | Sesión: marca alerta como leída. |
| `GET /world/winter-pressure/:cityId` | Sesión: resumen del efecto invernal sobre ciudad. |
| `GET /world/terrain` | Pública: datos de terreno. |
| `GET /world/terrain-image` | Pública: imagen general renderizada/cached. |
| `GET /world/terrain-tile/:z/:x/:y` | Pública: tile de terreno por zoom y coordenadas. |
| `POST /world/admin/world` | Admin: crea mundo. |
| `PUT /world/admin/world/:id/config` | Admin: actualiza configuración de mundo. |
| `POST /world/admin/season/advance` | Admin: avanza estación manualmente. |
| `POST /world/admin/repair-terrain` | Admin: repara ubicaciones incompatibles con terreno. |

### Funciones sociales, progreso y comercio

| Grupo | Rutas y función |
|---|---|
| Chat | `GET/POST /chat/messages`: lista y envía mensajes; requiere sesión y el envío está limitado por usuario. |
| Alianzas | `GET /alliances/me`; `POST /alliances`; `POST /alliances/:id/join`; `PATCH /alliances/me`; `POST /alliances/me/leave`; `POST /alliances/me/disband`; `POST /alliances/members/:memberId/kick`; `PATCH /alliances/members/:memberId/role`; `POST /alliances/members/:memberId/transfer`; `POST /alliances/diplomacy/peace`; `POST /alliances/diplomacy/:id/break`; `POST /alliances/objectives/:id/contribute`. Todas requieren sesión; cubren pertenencia, gestión, roles, liderazgo, tratados y objetivos. |
| Correo | `GET/POST /mail/messages`: lista/envía; `POST /mail/messages/:id/read`: marca leído/no leído. Requiere sesión. |
| Reportes y notificaciones | `GET /reports`; `POST /reports/:id/read`; `GET /notifications`; `POST /notifications/:id/read`; `POST /notifications/read-all`. Requiere sesión. |
| Misiones y logros | `GET /quests`; `POST /quests/:id/claim`; `POST /quests/events/open-map`; `GET /daily-quests`; `POST /daily-quests/:id/claim`; `GET /achievements`. Requiere sesión. Abrir el mapa actualiza progreso de misión. |
| Mercado | `GET /market/offers` (pública); `POST /market/offers`; `POST /market/offers/:id/accept` (sesión). Crear/aceptar ofertas mueve recursos y aplica reglas económicas. |
| Rankings | `GET /rankings`; `GET /rankings/my-rank?cityId=...`. Requiere sesión. |
| Rally | `GET /rally/active`; `POST /rally`; `POST /rally/:id/join`; `POST /rally/:id/cancel`. Requiere sesión. |
| Espionaje | `POST /espionage/send`; `GET /espionage/missions`. Requiere sesión; el worker resuelve misiones al llegar. |
| Eventos | `GET /events/current` (pública); `GET /events/effect` (sesión). Expone programación diaria y efecto activo. |
| Conquista/Maravilla | `GET /conquest/status/:cityId`; `GET /wonder`; `POST /wonder/attack`. Estado/reto de asedio y ataque a la Maravilla. |
| Feed y tutorial | `GET /activity`; `GET /tutorial/step`; `POST /tutorial/advance`; `POST /tutorial/complete`. El feed/tutoría pertenecen a la cuenta. |
| Bloqueos | `GET/POST /blocks`; `DELETE /blocks/:userId`. Requiere sesión. |

### Administración

Todas las rutas siguientes están protegidas por `requireAdmin()` en el servidor y usan el encabezado `X-Admin-Secret`.

| Grupo | Rutas y función |
|---|---|
| Operaciones | `GET /admin/ops/status`, `/logs`, `/perf`; `POST /admin/ops/restart`, `/rebuild`, `/deploy`, `/reset-world`. Consulta estado/logs/métricas, opera servicios y restablece mundo. **`reset-world` borra entidades de juego y cuentas de bots.** |
| Bots | `GET/POST /admin/bots`; `PATCH/DELETE /admin/bots/:id`; `POST /admin/bots/tick`; `POST /admin/bots/ensure-population`. Consulta y administra bots o ejecuta una iteración. |
| Moderación de chat | `GET /admin/chat/messages`; `DELETE /admin/chat/messages/:id`. El borrado deja auditoría. |
| Usuarios | `GET /admin/users/audit`, `/admin/users`, `/admin/users/:id`; `POST /admin/users/:id/ban`, `/unban`, `/mute`, `/unmute`, `/kick`. |
| Estadísticas | `GET /admin/stats/overview`, `/timeseries`, `/top-players`, `/bots`. |

La web agrega endpoints de Next.js para herramientas de administración/editor:

- `GET /api/version`: devuelve número de versión/fecha/build para el aviso de actualización.
- `GET/POST /api/editor/layout`: lee y guarda diseño de aldea; el `POST` exige secreto y crea copia de respaldo.
- `GET/POST /api/editor/world-terrain`: lee/guarda máscara de terreno; exige secreto y al guardar solicita reparación al API.
- `GET/POST/PATCH/DELETE /api/editor/admin`: proxy restringido a prefijos administrativos permitidos; verifica el secreto del cliente antes de reenviar.

## 4. Catálogo de funciones exportadas del dominio API

Funciones y clases públicas del directorio `apps/api/src/domain`. Las constantes de configuración homónimas se definen en `*ConfigData.ts` y son fuente de valores de balance.

| Módulo | Funciones | Qué resuelven |
|---|---|---|
| `authService` | `createSession`, `deleteSessionByToken`, `getSessionUserId`, `touchSession`, `registerUser`, `loginUser`, `getMe` | Credenciales, ciclo de vida de sesión e identidad. |
| `resources`, `atomicResources` | `calculateResources`, `canAfford`, `subtractResources`, `addResources`, `clampResources`, `withConcurrencyRetry`, `commitCityResources`; `ConcurrentModificationError` | Producción/cálculo y commit de recursos con reintentos ante conflicto. |
| `buildings` | `loadBuildingConfigs`, `getBuildingCost`, `getBuildingTime`, `getMaxBuildingLevel`, `getProductionRates`, `getStorageBonus`, `calculateCityStats`, `getBuildingMaxLevelForTownHall` | Carga y consulta de reglas de edificios/ciudad. |
| `units` | `loadUnitConfigs`, `getUnitCost`, `applyTrainingCostReduction`, `getTrainingTime`, `getUnitStats`, `getMaxUnitLevel`, `isUnitUnlocked`, `getUnlockedUnits` | Reglas de unidades, desbloqueo, coste y entrenamiento. |
| `techs` | `loadTechConfigs`, `getTechConfig`, `getAllTechConfigs`, `getTechsByCategory`, `getResearchCost`, `getResearchTime`, `canResearch`, `calculateTechBonuses`, `getWallBonusMultiplier`, `getTowerDamagePerRound` | Investigación, precondiciones y bonificaciones. |
| `cityActions` | `createBuildingAction`, `upgradeBuildingAction`, `trainUnitsAction`, `startResearchAction`, `attackCityAction`, `attackBarbarianCampAction`; `CityActionError` | Casos de uso centrales de la ciudad y validación de acciones. |
| `cityCreation`, `cityPower` | `allocatePositionForCity`, `createStarterCityForUser`, `calculateCityPowerFromParts`, `calculateCityPower`, `getCityPowerMap` | Alta de ciudad, posición y poder de jugador. |
| `production`, `battles`, `tradeActions` | `calculateEffectiveProduction`, `getCityEffectiveProduction`; `resolveBattle`, `calculateLoot`, `calculateTravelTime`, `calculateTravelTimeWithMultiplier`; `sendResourcesAction`; `TradeActionError` | Producción final, combate, saqueo, marcha e intercambio directo. |
| `alliances`, `allianceObjectives` | `getAllianceMembershipForUser`, `getUserProfile`, `createAllianceForUser`, `canUseAllianceCenter`, `canManageAlliance`, `canEditAllianceForum`, `joinAlliance`, `ensureAllianceObjective`, `contributeAllianceObjective` | Pertenencia/permisos/creación y progreso de objetivos colectivos. |
| `chat`, `mail`, `reports` | `getChatAccess`, `listChatMessages`, `canSendChatMessage`, `createChatMessage`; `sendMailMessage`; `createGameReport`, `listGameReports`, `markGameReportRead` | Canales, mensajes, correo e informes. |
| `moderationService` | `invalidateModerationCache`, `getModerationState`, `isBanActive`, `isMuteActive`, `banUser`, `unbanUser`, `muteUser`, `unmuteUser`, `kickSessions`, `getBlockedUserIds`, `isBlockedBy`, `deleteChatMessageWithAudit` | Restricciones, bloqueos, invalidación de sesiones y auditoría de moderación. |
| `marketOffers`, `scouting` | `listMarketOffers`, `createMarketOffer`, `acceptMarketOffer`; `scoutTarget` | Mercado de recursos y misión de exploración. |
| `quests`, `questConfigData` | `getQuestConfigs`, `ensurePlayerQuests`, `listPlayerQuests`, `advanceQuest`, `claimQuest` | Catálogo y ciclo de misiones narrativas. |
| `barbarians` | `fetchCurrentSeasonState`, `pickRandomArchetype`, `generateBarbarianArmy`, `findValidSpawnPosition`, `pickCampLevel`, `countActiveCampsByZone`, `getEffectiveMaxDensity`, `getAllActiveCamps`, `spawnBarbarianCamp`, `generateCampName`, `getBarbarianCampDetail`, `processBarbarianSpawns`, `processCampEscalation` | Población, consulta, generación y escalado de campamentos. |
| `barbarianAI`, `barbarianAttacks` | `processBarbarianMoves`, `processBarbarianDuels`, `processBarbarianCampTrades`, `getAttackableCamps`, `getTargetCandidates`, `selectAttackUnits`, `createBarbarianAttack`, `processBarbarianAttacks` | Simulación autónoma, selección de objetivos y ejecución de ataques. |
| `barbarian*ConfigData` | `getArchetypeConfig`, `getZoneConfig`, `calculateCampPower`, `calculateTargetScore`, `getArmyFractionForArchetype`, `getRewardConfig`, `calculateEstimatedReward`, `calculateActualReward` | Balance de arquetipos, zonas, ataques y recompensas. |
| `seasons`, `winterPressure` | `getSeasonState`, `initializeSeasonState`, `advanceSeason`, `calculateIntensity`, `getCurrentPhase`; `calculateHourlyFoodConsumption`, `evaluateWinterPressure`, `resetWinterState`, `getWinterPressureSummary` | Ciclo estacional, fase, intensidad y efecto del invierno. |
| `worldService`, `worldConfig` | `listActiveWorlds`, `getWorldById`, `getWorldBySlug`, `getWorldConfig`, `ensureDefaultWorld` | Consulta/configuración y bootstrap de mundos. |
| `worldTerrainGeneratorV3` | `generateTerrainDataV3` | Relieve Voronoi, cordilleras, clima, lluvia, lagos, ríos y biomas del único generador activo. |
| `azgaarHeightmap`, `voronoiGraph`, `voronoiHeightmap` | `calcBlobPower`, `calcLinePower`, `fbmNoise`, `runTemplate`, `chooseTemplate`, `generateHeightmap`; `mulberry32`, `buildVoronoiGraph`, `nearestSite`, `rasterizeToGrid`, `buildSiteOfPixel`; `generateCellHeightmap` | Ruido/plantillas, celdas Voronoi y mapa de alturas base. |
| `worldTerrainConfigData` | `setActiveProceduralTerrain`, `worldToNormalized`, `resolveTerrainAt`, `isBuildableTerrain`, `isPathReachable`, `calculateWalkablePath`, `calculatePathSpeedMultiplier`, `findNearestBuildablePoint` | Clasificación, transitabilidad, coste de movimiento y búsqueda de ubicación. |
| `worldRegions`, `worldPOIs`, `worldStrategicPOIsV3`, `worldRoads`, `worldZoneConfigData` | `generateRegions`, `generatePOIs`, `generateWorldPOIsV3`, `generateWorldRoads`, `resolveWorldZone` | Regiones, hallazgos geográficos/estratégicos, caminos y atributos estacionales por zona. |
| `worldTerrainRuntime`, `worldTerrainRepair` | `ensureWorldTerrain`, `serializeTerrainForApi`, `getTerrainKindAtWorldPosition`, `invalidateWorldTerrain`, `repairWorldEntityPlacements` | Generación V3 compartida entre solicitudes, acceso compacto para render/navegación e integridad de posiciones. |
| `terrainRender`, `terrainTileStore`, `tileRenderPool` | `terrainPixelRGB`, `renderTileRaw`, `renderOverviewRaw`; `deleteTileCacheVersion`, `tileStoreVersion`, `initTileStore`, `readTile`, `writeTile`, `readOverview`, `writeOverview`, `pruneOldVersions`; `ensurePool`, `renderTile`, `renderOverview`, `disposePool` | Render PNG/raw de tiles, caché por versión y pool de workers. |
| `worldActions` | `getActiveMovements` | Proyecta movimientos activos al formato compartido de mapa. |
| `botDecisionEngine`, `botService`, `botRepository` | `decideBotAction`, `botActionType`, `updateBotMemory`, `memorySummary`; `ensureBotPopulation`, `processDueBots`, `writeBotMetricsSnapshot`; `normalizeBotRecord`, `listBots`, `listDueBots`, `createBotRecord`, `updateBotRecord`, `deleteBotRecord`, `logBotAction`, `listRecentBotLogs`, `pruneOldBotLogs`, `writeBotMetrics` | Planificación, ejecución, repositorio y telemetría de bots. |
| `nameGenerator` | `generatePlayerName`, `generateCityName`, `isLegacyGeneratedName`, `generateBotUsername` | Generación determinista/aleatoria de nombres. |
| Configuraciones auxiliares | `getBotSimulationConfig`, `getCityQueueConfig`, `getSeasonDurationHours`, `getTransitionDurationHours`, `getSocialConfig`, `getLocalUnitConfigs`, `generateBuildingLevelConfig`, `normalizeBuildingsByType` | Acceso a parámetros de bots, colas, estaciones, social, unidades/edificios. |

Además, las rutas exportan funciones usadas por workers o componentes: `unlockAchievement`, `createActivityFeedEntry`, `createNotification`, `recordConquestWin`, `recordConquestDefeat`, `advanceDailyQuest`, `resolveEspionageMission`, `getActiveEventEffect`, `prewarmTiles` e `invalidateTerrainImageCache`.

### Mapa global V3 y carga

- La resolución máxima efectiva es 1.200 × 1.200 celdas, también para mundos cuya configuración guardada todavía indica 2.200 × 2.200. El tamaño y las coordenadas del mundo no cambian; sólo baja el muestreo interno del terreno.
- `ensureWorldTerrain()` comparte la lectura de configuración y una promesa de generación por mundo/perfil. Las rutas de regiones, POI, caminos, imagen y tiles esperan el mismo resultado concurrente.
- La caché mantiene códigos y datos de altura/clima como arreglos compactos. El RLE y base64 se crean cuando se solicita `GET /world/terrain`, no durante la carga normal del mapa.
- El cliente dibuja un overview más liviano y solicita hasta tres tiles simultáneos, sin prefetch fuera de la vista. WebGL, resolución de pantalla limitada a 1,5× y ausencia de mipmaps reducen memoria de GPU.
- Las decoraciones usan cinco sprites CC0 de Kenney Medieval RTS. El servidor los distribuye de forma determinista según bosque, taiga, sabana y montaña; el cliente mantiene sólo los sprites del viewport visibles.
- El cuelgue se explica por el camino anterior: el API esperaba la generación antes de escuchar y varias rutas podían arrancar en paralelo el mismo mapa de 4,84 millones de celdas. El cambio elimina ambas condiciones; la reproducción visual autenticada quedó pendiente porque la sesión disponible en el navegador no tenía acceso al juego.

## 5. Workers y procesos programados

| Worker | Funciones públicas | Trabajo |
|---|---|---|
| `queueWorker` | `startQueueWorker`, `processQueueWorkerTick` | Avanza colas de construcción, entrenamiento e investigación; resuelve marchas/batallas, caravanas, rallies, espionaje, maravilla y ticks de recursos. |
| `seasonWorker` | `startSeasonWorker`, `processSeasonTicks` | Avanza estaciones y procesa efectos/informes asociados. |
| `barbarianSpawnWorker` | `startBarbarianSpawnWorker`, `processBarbarianSpawnTick` | Programa ticks para spawn y actividad bárbara. |
| `botWorker` | `startBotWorker`, `processBotWorkerTick` | Ejecuta bots vencidos y registra métricas. |

Los cron serverless comparten `isCronAuthorized(req)` y ejecutan: `/api/cron/barbarians`, `/api/cron/bots`, `/api/cron/daily`, `/api/cron/queues` y `/api/cron/season`. `daily` ejecuta en serie cola, estación, spawn y bots. El `vercel.json` programa diariamente `/api/cron/daily`.

## 6. Cliente web y funciones exportadas

### Páginas y recorrido de navegación

En el juego, la mayoría de las funciones no tiene una URL propia: se abren como paneles o modales dentro de `/play`. La tabla ubica cada página real del App Router y sus tareas visibles.

| URL | Archivo de página | Qué hace y dónde lleva |
|---|---|---|
| `/` | `apps/web/app/(public)/page.tsx` | Landing. Navbar/idioma; portada y CTA; changelog reciente; características; lore; guía de cómo jugar. Footer con navegación y privacidad. Secciones en `apps/web/src/components/landing/`. |
| `/privacy` | `apps/web/app/(public)/privacy/page.tsx` | Política estática de privacidad: datos tratados, uso, retención, seguridad y contacto. |
| `/changelog` | `apps/web/app/(public)/changelog/page.tsx` | Lista las versiones públicas, secciones de cambios y fechas; enlaza a cada detalle. |
| `/changelog/[version]` | `apps/web/app/(public)/changelog/[version]/page.tsx` | Detalle de una versión. `generateStaticParams()` prepara las versiones y muestra 404 para una inexistente. |
| `/login` | `apps/web/app/(auth)/login/page.tsx` | Inicia sesión con email o nombre de usuario y contraseña; valida campos, puede recordar el identificador y deriva al juego. El botón de acceso de desarrollo solo aparece si la configuración dev lo habilita. |
| `/registro` | `apps/web/app/(auth)/registro/page.tsx` | Alta con nombre, nombre de ciudad, email, contraseña y confirmación; valida cada campo, muestra fuerza de contraseña, puede recordar email y guarda temporalmente el nombre de ciudad para el bootstrap inicial. |
| `/mobile/login` | `apps/web/app/mobile/login/page.tsx` | Versión móvil independiente del login: recuerda identificador, ofrece mostrar/ocultar contraseña y adapta el formulario al área segura del dispositivo. |
| `/mobile/register` | `apps/web/app/mobile/register/page.tsx` | Versión móvil independiente del registro, con validación, indicador de fuerza y campos equivalentes. |
| `/play/select-world` | `apps/web/app/play/select-world/page.tsx` | Lista mundos activos, cantidad de jugadores y temporada; elegir uno y confirmar guarda `etheria_world_id` en `localStorage` y pasa al juego/bootstrap. Tiene grilla de escritorio y carrusel móvil. |
| `/play/select-race` | `apps/web/app/play/select-race/page.tsx` | Muestra razas, descripción y bonificaciones; guarda la elección temporal en `etheria_pending_race`. Requiere sesión y evita la pantalla si ya hay ciudad. La elección se aplica en el bootstrap inicial. |
| `/play` | `apps/web/app/play/page.tsx` | Entrada al juego. Inicializa autenticación/ciudad; muestra la pantalla de baneo si corresponde, y cuando hay sesión y ciudad monta sincronización, notificaciones y `VillageView`. Aquí viven la aldea, mapa y paneles del juego. |
| `/admin` | `apps/web/app/admin/page.tsx` | Consola administrativa con pestañas **Operaciones**, **Editor & Bots** y **Moderación**. Los subpaneles piden secreto de administración. |
| `/editor` | `apps/web/app/editor/page.tsx` | No es editor separado: redirige a `/admin`, pestaña **Editor & Bots**. |

Los layouts compartidos están en `apps/web/app/(public)/layout.tsx` (navbar, idioma y footer), `apps/web/app/(auth)/layout.tsx` y `apps/web/app/layout.tsx`. Los handlers `apps/web/app/api/**/route.ts` y `/version` son endpoints de Next, no páginas navegables.

### `/play`: ubicación de cada función en pantalla

`apps/web/src/components/village/VillageView.tsx` concentra el estado del HUD, las dos vistas del juego, las ventanas y la conexión entre botones y mutaciones. `apps/web/src/components/hud/DesktopHUD.tsx` y `MobileHUD.tsx` solo dibujan la navegación responsive; los paneles se montan desde `VillageView`.

#### HUD de escritorio

- **Arriba a la izquierda:** placa con nombre de ciudad (doble clic para renombrar), `SeasonHUD` (estación, fase y modificadores), `ActiveBuffsPanel` (bonos/debuffs de alianza, tecnologías, zona e invierno) y `DailyEventBanner` (evento actual/siguiente; abre calendario).
- **Arriba al centro/derecha:** `ResourceBar` muestra oro, madera, piedra, comida y gemas; en escritorio, al pasar el cursor por los cuatro recursos básicos revela producción, capacidad, porcentaje almacenado y tiempo estimado hasta llenarse. `NotificationBell` abre notificaciones y al abrirlas las marca como leídas; engranaje abre configuración.
- **Barra izquierda:** cambia entre **Aldea** y **Mapa** (atajos `V` y `M`); abre **Correo**, **Chat**, **Alianzas**, **Mercado**, **Misiones**, **Misiones diarias**, **Logros**, **Maravilla**, **Ranking** y **Actividad**.
- **Lateral derecho:** `MarchSidebar` resume ataques propios/entrantes, retornos y movimientos visibles, con cuenta regresiva.
- **Abajo:** `VillageImmersiveDock` presenta colas de construcción, entrenamiento e investigación, progreso/tiempo y cancelar. `RallyBanner`, justo encima, muestra convocatorias abiertas y permite unirse.

#### HUD móvil

- **Franja superior:** `MobileResourcePills` con recursos y notificaciones; debajo, placa para renombrar (un toque), estación y evento compacto.
- **Barra inferior fija:** accesos directos a Aldea, Mapa, Alianzas, Correo, Chat y Misiones; **Más** abre ranking, misiones diarias, Maravilla, logros, actividad, mercado y configuración.
- Las colas y la convocatoria se adaptan a la franja disponible; el panel de chat pasa a pantalla completa y los menús de mapa a una hoja inferior. `OrientationLock` solicita orientación apaisada en móvil.

#### Vistas centrales

| Vista / control | Qué hace | Implementación |
|---|---|---|
| **Aldea** | Renderiza el fondo y edificios colocados; al tocar/clicar un edificio abre su ficha/modal. El diseño viene del layout guardado y tiene fallback local si falla la lectura. | `PuebloView` dentro de `VillageView.tsx`; canvas en `components/village/VillagePixi.tsx`; normalización en `lib/villageLayout.ts`. |
| **Edificio normal** | Muestra descripción, nivel, coste/tiempo para mejorar y acción de mejora. Si está en cola o al máximo, deshabilita la mejora. | `BuildingModal` en `VillageView.tsx`; actualización por `useUpgradeBuilding`. |
| **Cuartel / Establo** | Elige tipo de unidad disponible para el edificio, revisa estadísticas, unidades propias, coste y tiempo; elige cantidad y entrena. También permite mejorar el edificio. Cuartel ofrece infantería, arquería, asedio y espías; Establo, caballería. | `BarracksModal` en `VillageView.tsx`; `useTrainUnits` y `useUpgradeBuilding`. |
| **Biblioteca** | Pestañas de tecnologías de economía, ejército y defensa; filtro de tecnologías investigadas; nivel, requisitos, coste/tiempo, investigación activa y bonificaciones acumuladas; inicia investigación o mejora biblioteca. | `LibraryModal` en `VillageView.tsx`; `useTechs`, `useResearchTech`, `useUpgradeBuilding`. |
| **Mercado** | Crear oferta indicando recurso/importe ofrecido y deseado; consultar ofertas y aceptar una oferta de otro jugador. También se abre desde el HUD o un edificio MARKET. | `MarketModal` / `MarketPanel` en `VillageView.tsx`; hooks de mercado. |
| **Mapa** | Renderer 3D Three.js con terreno por chunks, relieve, agua, ciudades, campamentos, marchas, regiones y POI. Admite paneo, zoom y selección; Godot añade búsqueda por ciudad/alianza/coordenadas, capas y favoritos sincronizados por cuenta. | Web: `WorldMap3D.tsx` y `worldTerrainWorker.ts`; Godot: `features/worldmap/world_map_view.gd`, entidades y gestor EWC1. El renderer Pixi del World Map se retiró al confirmar que ya no tenía consumidores. |
| **Seleccionar ciudad en mapa** | Abre acciones contextuales: entrar a tu aldea; contra otra ciudad, enviar ataque o espionaje. En escritorio aparece radial junto al punto; en móvil, hoja inferior. El ataque deja elegir cantidades por unidad dentro de lo disponible. | `MapCityRadial` y `AttackCityModal` en `VillageView.tsx`; `useAttackCity`, `useScoutTarget`. |
| **Seleccionar campamento bárbaro** | Abre nivel/arquetipo, poder y ejército/recompensa estimados; permite elegir tropas para atacar (la marcha se resuelve después) o mandar exploración. | `BarbarianCampModal` en `components/barbarians/BarbarianCampModal.tsx`; estado en `gameStore`. |

Abrir el mapa también registra el evento de progreso de misión `open-map`. El combate corre en servidor (`apps/api/src/domain/battles.ts`): compara HP y daño agregados por ronda, descuenta defensa usando penetración de armadura, aplica bonificación de muralla y daño de torre, distribuye bajas proporcionalmente y calcula botín limitado por capacidad de carga. No se ve una tabla de ventajas especiales entre tipos de unidad; las diferencias provienen de sus estadísticas/tecnologías. La marcha y ETA usan velocidad/unidades y reglas de terreno.

Las unidades se reclutan en el Cuartel o Establo y sus estadísticas (ataque, defensa, HP, velocidad, carga y penetración) aparecen al elegirlas. El servidor define sus costes, tiempos y desbloqueos en `apps/api/src/domain/unitConfigData.ts` y `units.ts`: guerrero y arquero están disponibles por defecto; caballería requiere `HORSE_BREEDING`; asedio/catapulta requieren `SIEGE_ENGINEERING`; ballestero requiere `REINFORCED_BOWS`. Piqueros y espías no tienen requisito tecnológico en la regla actual.

#### Edificios y recursos

Los edificios iniciales se muestran en la aldea. Su descripción está en `apps/web/src/lib/constants.ts` + traducciones `apps/web/src/i18n/es.json` / `en.json`; las reglas de nivel, coste, producción y requisitos viven en `apps/api/src/domain/buildings.ts` y `buildingConfigSeedData.ts`.

| Edificio | Para qué sirve | Dónde se usa en la interfaz activa |
|---|---|---|
| Ayuntamiento (`TOWN_HALL`) | Centro de la ciudad; subirlo desbloquea edificios y amplía capacidad de almacenamiento. | Clic en el edificio para ver/mejorar. |
| Mina de oro (`GOLD_MINE`) | Produce oro por hora. | Clic para ver nivel y mejorar; tasa en HUD/producción. |
| Aserradero (`LUMBER_MILL`) | Produce madera por hora. | Clic para ver nivel y mejorar; tasa en HUD/producción. |
| Cantera (`QUARRY`) | Produce piedra por hora. | Clic para ver nivel y mejorar; tasa en HUD/producción. |
| Granja (`FARM`) | Produce alimento; sostiene el ejército. | Clic para ver nivel y mejorar; tasa en HUD/producción. |
| Cuartel (`BARRACKS`) | Entrena guerreros, piqueros, arqueros, ballesteros, asedio/catapulta y espías (unidades bloqueadas pueden requerir tecnología). | Clic para revisar estadísticas/coste/tiempo, entrenar y mejorar. |
| Establo (`STABLE`) | Entrena caballería, con alta velocidad y capacidad de carga según sus estadísticas. | Clic para entrenar caballería o mejorar. |
| Centro de alianzas (`ALLIANCE_CENTER`) | Infraestructura social; las alianzas se gestionan con el botón **Alianzas** del HUD. | Clic en el edificio para ver/mejorar; HUD para crear/unirse/administrar alianza. |
| Biblioteca (`LIBRARY`) | Investiga tecnologías de economía, ejército y defensa, que agregan bonificaciones/desbloqueos. | Clic para investigar/mejorar; HUD `ActiveBuffsPanel` muestra algunos efectos activos. |
| Almacén (`STORAGE`) | Eleva el límite de recursos guardables. | Clic para ver/mejorar; límite y porcentaje al pasar el cursor por un recurso en escritorio. |
| Torre (`TOWER`) | Defensa de ciudad; su nivel/tecnologías aportan defensa y daño contra enemigos entrantes. | Clic para ver/mejorar; el combate se supervisa desde marchas, alertas e informes. |
| Mercado (`MARKET`) | Publica e intercambia ofertas de recursos entre jugadores. | Clic en edificio MARKET o botón **Mercado** del HUD. |

El HUD muestra oro, madera, piedra, comida y gemas. Sus cantidades se animan localmente como proyección de producción; la capacidad y el ingreso/h se ven en el detalle emergente de escritorio. El servidor valida y persiste las acciones económicas.

#### Paneles abiertos desde el HUD

| Elemento | Funciones visibles | Archivo principal |
|---|---|---|
| Correo (sobre) | Bandeja, enviados, reportes de juego/batalla, lectura y redacción a otra ciudad con asunto/cuerpo; el contador suma mensajes y reportes sin leer. | `MailModal` dentro de `VillageView.tsx`. |
| Alianzas | Consultar/crear/unirse a alianza; editar datos; roles, expulsión, transferencia de liderazgo, salida/disolución, paz/ruptura de tratado y contribución a objetivos según permisos. | `AllianceModal` dentro de `VillageView.tsx`; hooks de `useCity.ts`. |
| Chat | Canales global y alianza (el segundo requiere pertenecer a una); enviar hasta 280 caracteres; bloquear/desbloquear jugadores. En escritorio flota a la derecha; en móvil ocupa pantalla completa. | `components/game/ChatPanel.tsx`. |
| Misiones | Misiones narrativas, progreso y reclamar recompensas. | `QuestsModal` dentro de `VillageView.tsx`; `usePlayerQuests`, `useClaimQuest`. |
| Misiones diarias | Objetivos del día, progreso, reinicio y reclamar recompensas. | `components/game/DailyQuestsPanel.tsx`. |
| Ranking | Lista de ciudades/jugadores; seleccionar otro jugador abre su perfil con raza, alianza, poder y puesto. Desde el perfil actual se puede redactar correo. | `components/game/RankingsPanel.tsx` y `PlayerProfileModal.tsx`. |
| Logros | Catálogo, condición/progreso y estado de logros. | `components/game/AchievementsPanel.tsx`. |
| Actividad | Feed cronológico de sucesos del juego. | `components/game/ActivityFeedPanel.tsx`. |
| Maravilla | Estado de la Maravilla y acción de ataque, sujeto a reglas/estado del mundo. | `components/game/WonderPanel.tsx`. |
| Eventos | Banner muestra evento actual/siguiente y cuenta atrás; abre la programación diaria/semanal y sus efectos. | `DailyEventBanner.tsx`, `WeeklyEventsPanel.tsx`. |
| Alertas bárbaras / invierno | Alertas entrantes pueden marcarse leídas; los avisos resumen presión invernal/consumo de comida. | `components/barbarians/BarbarianAttackAlertBanner.tsx`, `WinterPressureBanner.tsx`. |
| Configuración | Cambia idioma español/inglés, volumen/silencio de música y cierra sesión. El audio lo reproduce `MusicController`/`audioStore`. | `components/village/SettingsModal.tsx`. |
| Tutorial | Guía inicial de cuatro pasos; avanza o se salta y registra progreso. | `components/game/TutorialOverlay.tsx`; `useTutorialStep`. |
| Baneo / actualización | Un usuario suspendido ve motivo/vencimiento y puede cerrar sesión. `UpdateNotifier` consulta versión/build y puede ofrecer recarga cuando hay una versión nueva o error de chunk. | `BannedScreen.tsx`, `UpdateNotifier.tsx`. |

#### Funciones de dominio sin control conectado en la pantalla actual

La existencia de endpoint o componente no significa que hoy haya un botón alcanzable desde `/play`. La inspección de referencias muestra estas diferencias:

- **Crear edificio:** hay API/hook `useBuildBuilding` y componentes `BuildingMenu`/`BuildConfirmationModal`, pero no están importados ni montados en `VillageView`/`/play`. En la aldea activa se puede mejorar un edificio, pero no se encuentra un control visible que inicie la construcción de otro.
- **Crear/cancelar rally:** API y hooks existen; el `RallyBanner` activo solo permite unirse a un rally abierto. No se encuentra formulario conectado para crear o cancelar uno desde la interfaz actual.
- **Cambiar de mundo desde configuración:** el texto de `/play/select-world` promete ese cambio, pero `SettingsModal` solo ofrece idioma, audio y cerrar sesión. No hay un control visible para cambiar de mundo con una ciudad ya creada.
- **Canal privado de chat:** el panel activo ofrece únicamente **Global** y **Alianza**. Para comunicación individual la interfaz ofrece correo; no se ve selector de chat privado.
- **Componentes de interfaz anteriores:** `BuildingInfoPanel`, `BattlePanel`, `ResearchPanel` y `QueuePanel` existen en `components/game/`, pero no se montan desde las páginas actuales. Las operaciones activas equivalentes están integradas en `VillageView` (modales de edificio/mapa, panel de correo/reportes y dock de colas). No confundir esos archivos con controles actualmente visibles.

### Administración y editor: ubicación de las herramientas

- **`/admin` → Operaciones:** `apps/web/app/admin/OpsPanel.tsx`; estado de servicios, logs por servicio, filtro de severidad, copia de logs, métricas y acciones de reinicio/rebuild/deploy/reset. Las acciones se reenvían al API administrativo y requieren secreto.
- **`/admin` → Editor & Bots:** `apps/web/app/editor/EditorClient.tsx`; selector de objetivo local/producción y modos **Aldea**, **Máscara de terreno** y **Bots**. El editor de aldea ajusta anclas/escala, visibilidad/bloqueo/notas, grilla y áreas seguras; permite guardar, centrar y restaurar elementos. Flechas mueven la selección; `Shift` multiplica el paso; `−`/`=` o scroll ajustan escala. El editor de terreno selecciona tipo, pincel/relleno/cuentagotas, tamaño, overlay y restablecimiento a llanura; guarda la máscara. Bots usa `BotAdminPanel` para consulta/administración.
- **`/admin` → Moderación:** `apps/web/app/admin/moderation/ModerationPanel.tsx`; pestañas **Estadísticas**, **Usuarios**, **Chat** y **Auditoría**. Usuarios permite buscar/inspeccionar y banear/desbanear/silenciar/desilenciar/expulsar; chat permite revisar/eliminar mensajes; auditoría muestra acciones de moderación.
- **`/editor`** redirige a `/admin`; no mantiene una segunda pantalla. `/api/editor/layout`, `/api/editor/world-terrain` y `/api/editor/admin` son persistencia/proxy del editor, no rutas de página.

### Hooks de cliente

`useCity.ts` concentra funciones de acceso remoto (React Query; lecturas cacheadas y mutaciones invalidan/actualizan la caché):

- Conexión/ciudad: `fetchWithTimeout`, `usePlayInitial`, `useCity`, `useCreateCity`, `useRenameCity`, `useAllCities`, `useCityRanking`, `useWorldMap`, `useWorldMovements`.
- Construcción/entrenamiento/investigación: `useBuildBuilding`, `useUpgradeBuilding`, `useCancelBuildQueue`, `useCancelTrainingQueue`, `useCancelResearchQueue`, `useTrainUnits`, `useResearchTech`, `useTechs`.
- Diseño/terreno: `useVillageLayout`, `useSaveVillageLayout`, `useWorldTerrainMask`, `useSaveWorldTerrainMask`.
- Combate/informes: `useAttackCity`, `useBattleReports`, `useMarkReportRead`, `useActiveBattles`, `useScoutTarget`, `useAttackBarbarianCamp`.
- Misiones/progreso: `usePlayerQuests`, `useClaimQuest`, `useMarkMapOpened`, `useTutorialStep`, `useConquestStatus`.
- Alianzas: `useAllianceMembership`, `useContributeAllianceObjective`, `useUpdateAlliance`, `useProposePeace`, `useBreakTreaty`, `useCreateAlliance`, `useJoinAlliance`, `useLeaveAlliance`, `useDisbandAlliance`, `useKickAllianceMember`, `useTransferAllianceLeadership`, `useUpdateAllianceMemberRole`.
- Chat/correo: `useChatMessages`, `useSendChatMessage`, `useMailMessages`, `useSendMailMessage`, `useMarkMailRead`, `useGameReports`, `useMarkGameReportRead`.
- Comercio/mapa: `useMarketOffers`, `useCreateMarketOffer`, `useAcceptMarketOffer`, `usePublicCityProfile`, `useActiveRallies`, `useCreateRally`, `useJoinRally`, `useCancelRally`.
- Mundo y alertas: `useWorldSeason`, `useWorldState`, `useBarbarianCamps`, `useBarbarianCampDetail`, `useBarbarianAttackAlerts`, `useMarkBarbarianAlertRead`, `useWinterPressure`.
- Bloqueos: `useBlocks`, `useBlockUser`, `useUnblockUser`.

Otros hooks: `useMatecitoAuth` administra sesión, alta/login/logout y estado de baneo; `useWorlds` consulta mundos; `useCountdown` actualiza cuenta regresiva; `getIsMobileNow`/`useIsMobile` detecta viewport móvil; `useViewportTier` clasifica tamaño; `etaInterval` calcula intervalo de refresco para ETA.

### Estado global y traducción

- `useGameStore`: mantiene ciudad, recursos recibidos, edificios/unidades/colas/tecnologías, selección de mapa y estado visible de misiones/temporada/batallas. Acciones: `setWorldId`, `setBuildMode`, `setSelectedBuildingType`, `setSelectedTile`, `setSelectedBuilding`, `setShowResearch`, `setBarbarianCamps`, `setSelectedCamp`, `setShowCampModal`, `setBarbarianAlerts`, `markAlertRead`, `setActiveBattles`, `setBattleReports`, `setUnreadCounts`, `setSeasonState`, `setPlayInitialLoadedAt`, `setCity`, `updateResources`, `addBuilding`, `updateBuilding`, `removeBuilding`, `startUpgrade`, `setBuildQueues`, `addBuildQueue`, `startTraining`, `startResearch`, `getLiveResources`. El cálculo local de recursos es una proyección para mostrar el tiempo transcurrido; el servidor conserva la autoridad para las mutaciones.
- `useAudioStore`: `setMusicVolume`, `toggleMute`, `setMuted`, `unlock`, `notifyViewChange`; persiste volumen/silencio en localStorage.
- `AudioEngine`: `init`, `playScene`, `stop`, `destroy`; desbloquea audio tras gesto del usuario, carga pistas aleatorias, sincroniza volumen y pausa al ocultarse la página.
- `useToastStore`: estado de avisos; `toastSuccess`, `toastError`, `toastInfo`, `toastWarning` agregan toasts tipados.
- `I18nProvider`, `useI18n`, `useLocale`, `useTranslation`, `I18nClientProvider`: traducción es/en y selección de idioma.
- `QueryProvider`: instala el cliente TanStack Query para páginas cliente. `matecito.auth.token`, `matecito.auth.user` y `matecito.auth._set(...)` son un stub de compatibilidad en memoria que comparte la sesión React; la autenticación real usa la cookie Hono.

### Funciones de librería web

- Validación de cuenta: `validateField`, `validateForm`, `hasErrors`, `isEmailOrUsername`, `getEmailMatchStatus`, `getPasswordStrength`.
- Presentación de juego (`constants.ts`): `getBuildingVisualTier`, `getBuildingTierImagePath`, `getBuildingImagePath`, `getBuildingNameKey`, `getBuildingDescriptionKey`, `getBuildingIcon`, `getUnitNameKey`, `getUnitShortNameKey`, `getUnitIcon`, `getResourceNameKey`, `getCategoryLabelKey`, `formatTime`, `formatShortTime`, `formatNumber`, `getTechIconPath`, `getTrainingCost`, `applyTrainingCostReduction`, `getTrainingTimeSeconds`, `getTechCost`, `getTechTimeSeconds`, `getUpgradeCost`, `getUpgradeTimeSeconds`, `formatCost`.
- Bonificaciones visibles: `getAllianceBuffs`, `getTechBuffs`, `getSeasonBuffs`, `getWinterDebuffs`, `getZoneBuffs`.
- Layout de aldea: `getVillageTileKey`, `resolveVillageRenderableBuildings`, `normalizeVillageLayout`, `getVillageWorldPosition`, `getVillageAnchorFromWorld`, `getDefaultVillageAnchor`, `resolveVillageAnchor`, `getVillageBuildingFrame`.
- Máscara de terreno: `getTerrainCellIndex`, `normalizeWorldTerrainMask`.
- Utilidades móviles nativas: `hapticLight`, `hapticMedium`, `hapticHeavy`, `hapticSuccess`, `hapticWarning`, `keepAwake`, `allowSleep`, `setBadge`, `clearBadge`, `prefSet`, `prefGet`, `prefRemove`, `shareText`, `scheduleLocalNotification`, `cancelLocalNotification`.
- Administración cliente: `getAdminSecret`, `setAdminSecret`, `clearAdminSecret`, `adminHeaders`, `requireAdmin`, `requireAdminGet`, `adminFetch`.
- Changelog: `parseChangelog`, `getChangelogReleases`, `getLatestRelease`, `getPublicReleases`, `getPublicRelease`, `formatRelativeDate`.
- Autenticación de invitado: `getGuestId`, `getCityId`, `setCityId`, `clearGuestSession`.

### Componentes de interfaz

Componentes React que implementan estas funciones de producto (se detallan por grupos para que el catálogo no duplique cada archivo):

- Juego: `AchievementsPanel`, `ActiveBuffsPanel`, `ActivityFeedPanel`, `BannedScreen`, `BattlePanel`, `BuildConfirmationModal`, `BuildingInfoPanel`, `ChatPanel`, `CityDataSync`, `DailyEventBanner`, `DailyQuestsPanel`, `GameInitializer`, `GameNotificationWatcher`, `MusicController`, `NotificationBell`, `OrientationLock`, `PlayerProfileModal`, `QueuePanel`, `RallyBanner`, `RankingsPanel`, `ResearchPanel`, `SeasonalParticles`, `SeasonHUD`, `TutorialOverlay`, `UpdateNotifier`, `WeeklyEventsPanel`, `WonderPanel`.
- Mapa/HUD: `WorldMap3D`, `DesktopHUD`, `MobileHUD`, `MarchSidebar`, `MobileResourcePills`; capas del mapa en `WorldMap3D.tsx` y `worldTerrainWorker.ts`.
- Aldea: `VillageView`, `VillageHTMLCanvas`/`VillagePixi`, `VillageImmersiveDock`, `TopNav`, `SettingsModal`, `BuildingSprite`, `ResourceIconSVG`.
- Bárbaros: `BarbarianAttackAlertBanner`, `BarbarianCampModal`, `WinterPressureBanner`.
- UI común: `Badge`, `BuildingMenu`, `MobileSelectCarousel`, `Modal`, `ModalBase`, `Panel`, `PanelHeader`, `ProgressBar`, `ResourceBar`, `SidebarNavIcon`, `TabBar`, `ToastContainer`, `Tooltip`.
- Landing/changelog: `HeroSection`, `FeaturesSection`, `CtaSection`, `ChangelogSection`, `HowToPlaySection`, `LandingFooter`, `LandingNavbar`, `LanguageSwitcher`, `LatestVersionSection`, `LoreSection`, `ScreenshotsSection`, `SocialProofSection`, `ChangelogDetailClient`, `SelectBackdrop`, `RaceEmblem`.
- Administración/editor: `OpsPanel`, `ModerationPanel`, `AuditPanel`, `BanMuteModal`, `ChatModPanel`, `StatsPanel`, `UserDetailDrawer`, `UsersPanel`, `BotAdminPanel`, `EditorClient`.
- Iconos exportados: `ChecklistIcon`, `WonderIcon`, `LaurelsIcon`, `FeedIcon`, `GearIcon`, `SpeechIcon`; y los iconos de landing `SwordIcon`, `CastleIcon`, `GlobeIcon`, `ShieldIcon`, `ScrollIcon`, `CrownIcon`, `UsersIcon`, `MapIcon`, `FlameIcon`, `BannerIcon`, `CoinIcon`, `SnowflakeIcon`, `TrophyIcon`, `HammerIcon`.

Las páginas App Router exportan además los layouts y páginas enumerados arriba; `generateStaticParams()` genera los paths estáticos de versiones de changelog. Los handlers Next exportan métodos HTTP `GET`, `POST`, `PATCH` y `DELETE` según el endpoint.

## 7. Tipos y validación compartidos

`packages/shared/src` contiene esquemas Zod/types para `Resources`, `Building`, `Unit`, `City`, `BuildQueue`, `TrainingQueue`, `Alliance`, `AllianceMembership`, `ChatMessage`, `MailMessage`, `Battle`, `BattleReport`, `PlayerQuest`, `MarketOffer`, `WorldMovement`, `WorldRegion`, `WorldPOI`, temporadas/zonas y campamentos bárbaros. También define validadores de solicitudes para construir, mejorar, entrenar, atacar, comerciar, explorar, crear alianzas, enviar chat/correo, aceptar ofertas y contribuir objetivos. El API reutiliza estos esquemas al validar JSON.

## 8. Observaciones técnicas de la revisión

1. **Cron fail-open:** `isCronAuthorized()` deja pasar la petición si `CRON_SECRET` no existe. En ese despliegue, los endpoints de cron pueden ejecutar mutaciones sin autenticación. Conviene configurar el secreto en producción o cambiar el comportamiento para fallar cerrado.
2. **Operación destructiva:** `/admin/ops/reset-world` elimina entidades de juego y bots. Está protegida por el secreto de admin; se documenta aquí porque su efecto es irreversible sobre esos datos.
3. **Límite de rate limiting:** los contadores de `rateLimit`/`userRateLimit` son en memoria por proceso; con varias réplicas, cada una aplica su propio cupo.
4. **Separación de capas:** `city.ts` conserva lecturas y algunas mutaciones directas de persistencia dentro del router aunque existen casos de uso bajo `domain/cityActions.ts`. Esto aumenta acoplamiento y hace menos uniforme la validación de dominio.
5. **Desfase documental:** `GUIDELINES.md` describe una capa Phaser; el cliente instalado e implementado usa PixiJS 8 y `pixi-viewport`. La arquitectura observada en el código es React/HUD más canvas Pixi.
6. **Compatibilidad de persistencia:** el nombre `matecito` aparece en middleware/cliente y en la interfaz antigua `db.from`; la implementación API incluye `postgresCompat` sobre Prisma. Conviene leerlo como compatibilidad heredada, no como prueba de que el runtime dependa de un servicio remoto Matecito.

## 9. Cómo mantener esta referencia

Al agregar una ruta, acción de dominio, worker o hook público, actualizar la sección correspondiente y el `CHANGELOG.md`. La entrada de changelog de este documento se marca `[INTERNAL]`; el script `apps/web/scripts/generate-changelog-data.js` genera `apps/web/src/data/changelogData.ts` y `apps/web/public/version.json`.
