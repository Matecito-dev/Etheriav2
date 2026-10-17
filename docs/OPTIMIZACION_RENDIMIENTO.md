# Rendimiento de Etheria

## Cambios aplicados

- La aldea usa Three.js directamente. No se agrega React Three Fiber ni herramientas exclusivas de R3F.
- La escena apunta a 60 cuadros por segundo en equipos normales y 30 en pantallas/dispositivos compactos. La preferencia de movimiento reducido baja el paso de los caminantes, pero no los detiene.
- La resolución interna baja en pasos pequeños tras tres ventanas seguidas con FPS bajos y se recupera lentamente tras ocho ventanas estables. Esto evita cambios de calidad por caídas puntuales.
- El bosque exterior ya comparte mallas con `InstancedMesh`; ahora cada lote calcula sus límites para permitir descarte fuera de cámara.
- En desarrollo, el botón **Rendimiento** de la vista 3D muestra FPS, cantidad de caminantes, tiempo de cuadro, draw calls, triángulos, geometrías, texturas, resolución interna, heap de JavaScript y tiempo de carga inicial de la escena.
- La API ya registra duración de solicitudes y percentiles en `/admin/ops/perf`, detrás de `ADMIN_SECRET`. También responde con `Server-Timing` y `X-Response-Time`.
- El HUD móvil interpola recursos en intervalos de 3 s solo mientras la app está visible y no programa renders si el valor redondeado que ve el jugador no cambió. El bus único de cuentas regresivas se pausa al pasar a segundo plano y se sincroniza al volver.
- La cinta compacta de marchas del móvil muestra ataques, regresos y movimientos propios/hostiles; reutiliza consultas con intervalos adaptativos, no un polling nuevo por tarjeta.
- La vista admin añade latencias de PostgreSQL agrupadas por operación. El muestreo es opt-in (`DATABASE_QUERY_METRICS=true`), guarda una ventana acotada y retiene solo operación/duración; no guarda SQL ni parámetros.
- Los snapshots de ciudad y estado de temporada tienen cachés TTL con LRU y topes (200 ciudades y 128 mundos), para no retener memoria según crece el número de cuentas/mundos.
- Las cachés derivadas del terreno del WorldMap ahora tienen límites: 4 terrenos generados, 32 configuraciones, 4 fuentes decodificadas, rutas LRU de hasta 2.048 entradas y cachés de imágenes limitadas por bytes (24 MiB de mosaicos de vista general, 12 MiB de bordes y 64 MiB de tiles).
- El límite de tiles también conserva el tope de 1.200 elementos. Al llenarse, solo se expulsan resultados regenerables de memoria; la versión persistida en disco sigue siendo la fuente de recuperación.
- El renderizador del terreno mantiene como máximo 3 pools (2 workers cada uno) y 128 trabajos en cola por pool. Si no hay capacidad, los endpoints de imágenes devuelven `503` con `Retry-After` en vez de bloquear el hilo principal; los pools inactivos más antiguos se liberan.
- Las rutas y consultas de terreno de los movimientos del WorldMap usan el objeto de terreno de su propio mundo, con una LRU de hasta 2.048 rutas por mundo; evita depender del terreno global que se activó por última vez.
- La generación del terreno del servidor se movió a un pool de workers limitado por CPU (máximo 2), con arrays transferidos sin copia y cola máxima de 32. Cuando se llena, la API devuelve `503` con `Retry-After`. Referencia local `CLASSIC`, 1.200 × 1.200: el pipeline completo síncrono tardó 2.503 ms y demoró un timer de 10 ms en ~2.494 ms; en worker tardó 3.215 ms incluyendo creación/transferencia, con un intervalo máximo observado de 18,8 ms. Es una muestra de este PC, no una promesa de rendimiento móvil.
- El proceso HTTP inicia la API y luego precalienta en segundo plano el terreno de los mundos activos con ciudades. Por defecto prepara un mundo; `WORLD_TERRAIN_PREWARM_LIMIT` admite 0 (desactivar), 1 o 2. El `ensureWorldTerrain` comparte el trabajo en curso, así que una solicitud temprana no duplica la generación. La API no retrasa su readiness y los fallos de precalentamiento dejan el generador bajo demanda como respaldo.
- La persistencia de métricas del worker ahora usa escritura asíncrona en cola; el límite de registros de API y de claves del rate limiter valida y acota los valores configurados por entorno.
- Los cron ahora fallan cerrados: requieren `CRON_SECRET` y un encabezado `Authorization: Bearer ...` válido.
- El rate limiter en memoria limita la cantidad de claves por ventana para evitar crecimiento sin límite.

## Plan por fases y estado verificable

### 1. Línea de base y perfilado

- [x] Métricas de cuadros, recursos WebGL y heap disponibles en la aldea web de desarrollo.
- [x] Actualización ligera de recursos y cuentas regresivas en HUD móvil; se suspenden los ticks visuales mientras la página queda en segundo plano.
- [x] La cinta móvil expone marchas/regresos además de la cola de construcción, entrenamiento e investigación.
- [x] Duración/percentiles de solicitudes Hono, errores, workers y cabeceras `Server-Timing`.
- [x] Medición opcional de PostgreSQL en `/admin/ops/perf`, sin guardar SQL ni parámetros.
- [x] Laboratorio Godot para comparar 250, 1.000 y 5.000 instancias y leer contadores del renderer.
- [ ] Registrar línea de base y resultado final en el mismo teléfono Android, modelo/versión de SO, preset, orientación, escena y duración.

### 2. Assets y geometría

- [x] Fijar `gltfpack` v1.3 y generar copias con manifiesto/hash fuera de los originales.
- [x] Promover las ocho variantes Nature optimizadas al WorldMap con fallback al original; reducción acumulada de 13,85% en esos archivos.
- [x] Fusionar caras planas vecinas en el suelo voxel de aldea y conservar la cuadrícula editable.
- [ ] Comparar cada asset optimizado en la aldea y WorldMap del teléfono antes de reemplazar otros modelos.

### 3. Terreno, chunks y draw calls

- [x] WorldMap construye y libera terreno por chunks, con LOD 1/2/4.
- [x] Naturaleza del WorldMap comparte mallas con `MultiMesh`, seccionada para culling, y carga un prototipo por asset durante cada preparación de lotes.
- [x] Paisaje exterior de aldea y vegetación usan `MultiMesh`.
- [ ] Capturar con el laboratorio/profiler los draw calls, objetos y triángulos de escenas completas antes/después en el dispositivo objetivo.

### 4. Calidad móvil, iluminación y texturas

- [x] Perfiles Baja/Media/Alta, límite de cuadros y compresión de texturas de GPU S3TC/ETC2/ASTC configurados.
- [x] Resolución dinámica solo del viewport 3D con histéresis; HUD a resolución de pantalla.
- [x] El ciclo real día/noche conserva luz solar dinámica; se prioriza una luz principal y emisión sobre muchas luces con sombras.
- [ ] Medir batería/temperatura y calidad visual en Android para ajustar mínimos de resolución, densidad y sombras.

### 5. NPC, animación y navegación

- [x] Las patrullas tienen un máximo de 12 actores, usan animaciones de movimiento y recalculan rutas ante cambios de distribución.
- [x] El planificador evita huellas de edificios, decoración y límites de muralla; si no existe una ruta válida, oculta el actor en vez de atravesar obstáculos.
- [ ] Medir coste de animación en el teléfono y revisar pausado de animaciones fuera de pantalla solo si el perfil muestra trabajo desperdiciado.

### 6. Hono/PostgreSQL y entrega

- [x] Snapshots de ciudad/temporada con cachés TTL y límites duros de entradas; derivados de WorldMap con LRU y topes de entradas/bytes, rutas aisladas por mundo y pools/colas limitados.
- [x] Construcción de terreno del servidor en worker threads con concurrencia acotada; geometría Web del mapa continúa en su Web Worker.
- [x] Métricas del worker escriben de forma asíncrona; memoria de métricas y rate limiter tienen límites configurables y acotados.
- [x] Logger Hono por petición se desactiva por defecto en producción para evitar salida síncrona repetida; se puede habilitar con `HTTP_REQUEST_LOGS=true`.
- [x] Captura optativa de latencia de consultas Prisma verificada con `SELECT 1` local (una muestra: 4 ms; no es una medición de carga de juego).
- [x] Medición local del pipeline síncrono vs worker: 2.503 ms / ~2.494 ms de retraso al event loop vs. 3.215 ms / 18,8 ms de intervalo máximo observado.
- [x] Probe reproducible de lectura Hono/PostgreSQL: `GET /worlds` procesa consultas reales de `World`, `City` y `WorldSeasonState`, sin arrancar workers ni modificar datos.
- [x] Probe autenticado y de solo lectura de `GET /city/:id/play-initial`, con medición SQL y concurrencia local; crea y elimina una sesión temporal del dueño de una ciudad existente, sin modificar estado de juego.
- [x] Probe autenticado de bootstrap para un jugador existente, con precondiciones que impiden que el endpoint cree perfil o ciudad durante el benchmark.
- [x] El probe de snapshot/bootstrap también puede recorrer un socket HTTP local con el mismo adaptador Node que usa la API.
- [ ] Medir bootstrap/snapshot pasando por Caddy/TLS y carga sostenida en un entorno de prueba semejante a producción.
- [ ] Si la API se despliega en varias réplicas, mover el rate limiter a almacenamiento compartido; hoy es por proceso.

La referencia local actual del 11 de octubre de 2026 corrió 300 solicitudes `GET /worlds` con concurrencia 10 y diez warmups: 300/300 respuestas 200; duración Hono p50/p95/promedio/máximo de 8,58/17,79/11,10/184,46 ms; `Server-Timing` p50/p95 de 8/17 ms; SQL p50/p95/máximo de 0/1/19 ms en 900 `SELECT`. Esta ruta pública no incluye autenticación.

El probe autenticado de snapshot corrió 100 solicitudes con concurrencia 5 y tres warmups: 100/100 respuestas 200; duración completa Hono p50/p95/promedio/máximo de 41,61/138,43/54,28/237,66 ms; `Server-Timing` p50/p95 de 41/137 ms; SQL p50/p95/máximo de 0/8/17 ms en 1.600 `SELECT`; respuesta de 25.945 bytes. Como el probe importa `app.fetch` directamente y no `index.ts`, evita el precalentamiento de servidor para medir el caso frío: la primera solicitud tardó 6,73 s porque generó el terreno procedural de 1.440.000 celdas. En un arranque normal, el precalentamiento corre concurrentemente con la disponibilidad HTTP y las solicitudes tempranas comparten ese trabajo; todavía falta medir el tiempo desde readiness hasta terreno disponible en una ejecución del servidor completo. El probe de bootstrap corrió 100 solicitudes con concurrencia 5: 100/100 respuestas 200; Hono p50/p95/promedio/máximo de 21,21/31,93/27,24/155,18 ms; `Server-Timing` p50/p95 de 20/31 ms; 400 `SELECT` con p95 de 1 ms. El benchmark verifica antes que ya existan tanto el perfil como la ciudad, por lo que el endpoint no puede crear una cuenta/aldea accidentalmente. `profile:city-snapshot` incluye Hono, autenticación, Prisma y PostgreSQL; excluye socket HTTP, TLS, Caddy y tráfico de producción. Ambos probes son referencias de esta máquina, no líneas base antes/después ni predicciones de producción. El timer y el evento SQL registran milisegundos enteros; p50 SQL de 0 significa menos de 1 ms por resolución, no tiempo nulo. No se presenta como verificado el objetivo de 30 FPS ni una mejora de memoria/GPU que no se haya medido.

Repetir las lecturas internas con `pnpm --filter @etheria/api run profile:worlds -- --requests=300 --concurrency=10 --warmup=10`, `pnpm --filter @etheria/api run profile:city-snapshot -- --endpoint=snapshot --requests=100 --concurrency=5 --warmup=3` y `pnpm --filter @etheria/api run profile:city-snapshot -- --endpoint=bootstrap --requests=100 --concurrency=5 --warmup=3`. Para incluir el socket HTTP local del adaptador Node, añadir `--transport=http`; por ejemplo, `pnpm --filter @etheria/api run profile:city-snapshot -- --endpoint=snapshot --transport=http --requests=100 --concurrency=5 --warmup=3`. El modo `fetch` se conserva como medición in-process. Ambos probes de ciudad comprueban el estado previo necesario, usan una sesión temporal que eliminan en `finally` y cierran el servidor HTTP/pool temporal del terreno; el de bootstrap rechaza correr si pudiera crear perfil. Los scripts limitan la muestra a operación/duración, no guardan SQL ni parámetros, no arrancan workers periódicos y desactivan el logger HTTP. En producción, el logger HTTP está apagado por defecto; `HTTP_REQUEST_LOGS=true` lo habilita para diagnóstico.

## Límites de las mediciones

`renderer.info` informa llamadas de dibujo, triángulos y recursos WebGL, pero no el uso real de VRAM. El heap de JavaScript sólo aparece en navegadores que exponen `performance.memory`. El panel está disponible únicamente en la vista de desarrollo de la aldea.

El rate limiter sigue siendo local al proceso. Su límite de memoria no comparte contadores entre réplicas; mantener una sola réplica mientras se use este almacenamiento, o incorporar un backend compartido antes de escalar horizontalmente. Para desglosar consultas, habilitar `DATABASE_QUERY_METRICS=true`, reiniciar la API y revisar `/admin/ops/perf`; mantenerlo apagado fuera de la ventana de perfilado.

La base local contestó un `SELECT 1` en 4 ms y el hook lo registró como una muestra `SELECT` de 4 ms. Esto verifica conexión y captura, no representa el p95 de una sesión ni una medición de carga.

## Preparación de assets

Los originales se conservan. Se optimizaron 542 modelos con `gltfpack` 1.3 fijado: el conjunto fuente medido de 187,52 MiB quedó en 178,18 MiB (−9,35 MiB, −4,99% neto); 447 archivos redujeron tamaño, 94 crecieron y uno quedó igual. El catálogo de desarrollo conserva las fuentes; los exports Android/Web excluyen los archivos fuente no usados y resuelven el manifiesto hacia escenas importadas por Godot. El PCK Web inspeccionado contiene 543 escenas optimizadas, 450 texturas GPU `.ctex` (161,49 MiB) y cero modelos fuente `.glb/.gltf`; 541 entradas del catálogo son seleccionables. La ruta optimizada se probó en runtime cargando escena y textura desde el PCK. Falta comparar visualmente el conjunto completo y medir descarga, memoria de GPU y FPS en el teléfono; no se sobrescribieron modelos originales ni se activaron compresiones agresivas.

## Herramientas que no aplican todavía

- `r3f-perf` y `gltfjsx` son específicos de React Three Fiber; Etheria no usa esa integración.
- `three-mesh-bvh` se debe añadir si las mediciones muestran que raycasts del terreno o modelos son un cuello de botella.
- React Scan, TanStack Virtual, Floating UI, Playwright, Lighthouse CI, Autocannon y k6 se incorporan cuando haya una pantalla o una línea de base que justifique su coste. El catálogo de assets ya pagina resultados y la API ya mantiene métricas de solicitudes.
- No se agrega Redis ni una arquitectura de workers distribuida sin una medición que lo justifique.
