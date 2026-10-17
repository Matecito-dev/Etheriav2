# Etheria Godot: optimización multiplataforma

Estado de implementación de `ETHERIA_V2_Guia_Optimizacion_Godot_Multiplataforma.md`.
La fecha de esta revisión es 11 de octubre de 2026. Las cifras de dispositivos,
FPS y exportación requieren medir una build instalada y no se infieren desde el
editor.

## Configuración comprobada

- Godot **4.7.2.stable**, renderer `gl_compatibility` para escritorio y móvil.
- Viewport lógico vertical de **720 × 1280**, con `canvas_items` para preservar
  la nitidez del HUD.
- Android y Web usan Compatibility/WebGL 2. El cambio de renderer queda fuera
  hasta poder comparar builds reales.
- `EtheriaGraphics` y `EtheriaPerformance` están registrados como autoloads.
- El juego monta aldea o mapa 3D en un `SubViewport`; el HUD está en una capa UI
  aparte. La escala afecta al viewport del mundo, no a los controles.
- El manifiesto activo se generó desde el layout rev. 19: **105 modelos
  dinámicos y 231 archivos** registrados. Incluye variantes de edificios y
  decoración dinámica por sus grupos catalogados.

## Lo implementado

### Medición y diagnóstico

- F9 muestra/oculta el overlay de diagnóstico en una build de desarrollo; F10
  guarda un JSON en `user://performance/`.
- El reporte contiene frametime P50/P95/P99, máximos y frames sobre 16,7/33,3 ms,
  CPU de proceso/física, memoria, objetos, primitivas, draw calls, nodos, calidad,
  resolución, escena, tiempos por etapa, contadores y gauges del streaming.
- La GPU se informa como no disponible: Compatibility no entrega una medición
  fiable por frame a este cliente.
- Las llamadas HTTP registran método, ruta normalizada, estado, latencia, bytes
  y cancelaciones. Se quitan query strings y se normalizan segmentos tipo ID.
- API: `GET /admin/ops/perf` agrega latencias HTTP y métricas del gateway
  WebSocket (conexiones, errores/latencia de mensajes y dispatch). Es un snapshot
  de proceso protegido por autorización administrativa; reiniciar el proceso
  reinicia sus contadores.

### Calidad y presupuesto de escena

Los perfiles Baja/Media/Alta persisten en `user://etheria_graphics.cfg` y
conservan la lógica del juego. Ajustan límite de FPS, sombras/glow, escala del
viewport 3D y presupuestos para modelos del mapa, rutas, unidades, clima, NPC,
vegetación y chunks por frame. Compatibility no admite el escalado 3D
fraccionario de los otros renderers. Por eso el contenedor mantiene su tamaño y
usa `stretch_shrink` entero: Baja renderiza a media resolución (1/2) y Media/Alta
a resolución completa. En 360 px se conserva el texto de los cinco accesos; bajo
ese ancho se priorizan los iconos y targets táctiles. El HUD no se escala con el
SubViewport.

La escala automática está **desactivada por defecto**. Si el usuario la activa,
aplica ventanas de 5 s e histéresis; solo cambia entre resolución completa y
media cuando FPS y tiempos CPU sugieren que el límite podría ser la GPU. Es una
inferencia (no hay GPU timer), no una detección cierta del cuello de botella.

### World Map

- EWM3 sigue siendo la fuente compatible y se decodifica en el cliente; también
  se mide la decodificación regional EWC1 cuando se recibe.
- Se conservan worker para preparar arrays, integración de meshes en el hilo
  principal, culling de chunks, LOD 1/2/4 con histéresis y caché acotada.
- La integración por frame y el tamaño de la caché siguen el perfil gráfico.
- El gestor evita incorporar resultados de otra revisión, LOD o área visible y
  registra construcciones, liberaciones, evicciones, duración y estado de cola.
- Entidades, clima y rutas consultan presupuestos gráficos. Las coordenadas y
  reglas de juego no dependen de los perfiles.

### Aldea, NPC y recursos

- Se registra el tiempo de construcción de la escena de aldea y sus cantidades
  de edificios, decoración y NPC.
- Los caminantes ambientales respetan el límite del perfil; preview/autorización
  de edición mantiene su flujo propio.
- No se agruparon edificios interactivos ni actores animados en MultiMesh.
  Agrupar la decoración de la aldea se conserva como trabajo de runtime separado
  hasta contar con una conversión reversible por zona que no afecte al editor.
- Se conservan los originales de assets. La biblioteca `gltfpack` existente y su
  manifiesto producen derivados; esta tarea no aplicó compresión destructiva ni
  cambios de textura sin inspección visual.

### Exportación y assets

- Los presets Android/Web declaran el feature de runtime optimizado y el
  manifiesto activo. Los presets Full/Development conservan su catálogo.
- Se excluyen herramientas de autoría, laboratorios, pruebas y scripts del
  paquete exportado; los recursos de runtime siguen en el proyecto fuente.
- `tools/generate_android_active_asset_manifest.gd` valida referencias
  catalogadas, dependencias procesadas y layout antes de escribir el JSON.
- El manifiesto cubre modelos dinámicos de la biblioteca registrada. No se
  considera inventario completo de cada recurso dinámico arbitrario: antes de
  una publicación hay que revisar rutas `load()` no catalogadas, fallbacks y
  recursos añadidos al juego después de regenerarlo.

## Validación ejecutada

- Import/escaneo headless del proyecto: correcto en Godot 4.7.2.
- Generación del manifiesto: correcto, 105 modelos/231 archivos, layout rev. 19.
- Runner `performance`: correcto (percentiles, redacción de ruta, etapas, JSON).
  En modo headless los frames dibujados no existen, así que este runner inyecta
  muestras sintéticas solo para comprobar cálculo y límites; un reporte del juego
  utiliza frametimes reales.
- Los smoke runners `graphics`, `world_map`, `village`, `hud`, `labs`,
  `navigation`, `auth_session`, `api_retry`, `village_authoring` y
  `village_editor` pasan con Godot 4.7.2. La prueba de aldea valida el muro solo
  cuando está habilitado en el diseño, variantes amarillas orcas por modelo,
  cinco guardias y su animación de caminar; la navegación usa el timer AOI actual.
- `pnpm --filter @etheria/api lint` pasa (`tsc --noEmit`).
- No se generó APK ni AAB, no se hizo deploy y no se afirma una mejora de FPS,
  RAM o tamaño. Requieren exportar/instalar en los dispositivos de referencia y
  comparar las mismas escenas, cámara, semillas, calidad y duración.

## Cómo medir una corrida real

1. Abrir la app de desarrollo y entrar a una aldea representativa; esperar a que
   terminen carga y animaciones iniciales.
2. Pulsar **F9** para observar métricas. Repetir la misma ruta/cámara en aldea,
   World Map, zoom y sesión prolongada.
3. Pulsar **F10** para guardar el JSON y comparar P95/P99, memoria y contadores.
4. Repetir con cada perfil y dispositivo. Comparar primera aparición de assets
   con la segunda carga para separar stutter de carga fría y caliente.
5. Para API, consultar `/admin/ops/perf` con credenciales administrativas y
   comparar las ventanas antes/después del reinicio del servicio.

`dev/performance_lab.tscn` es un stress test sintético de MultiMesh con 250,
1.000 y 5.000 instancias; no representa el coste real de una aldea o mapa. El
overlay F9/F10 sobre escenas reales es la medición de runtime. No se presenta
un baseline real hasta recoger esos informes en el hardware objetivo.

## Pendiente de validación en dispositivos

- Probar Android modesto/medio y PC integrado con FPS, frametime sostenido,
  consumo y temperatura; validar además móvil portrait y orientación horizontal.
- Exportar y abrir Godot Web/Compatibility con carga fría y caliente, PCK/descarga
  comprimida y memoria posterior a descompresión.
- Confirmar por inspección visual las texturas y modelos activos de cada raza,
  tier y layout publicado. La prueba headless no demuestra apariencia.
- Medir si el preset Mobile ofrece mejora en Android antes de adoptarlo.
- Medir tamaño real de release APK/AAB cuando el usuario pida esa build; mantener
  los artefactos actuales intactos hasta comparar y probar instalación.
- Completar benchmark de aldea avanzada y sesión larga en un dispositivo real.

## Recuperación

La copia previa de los archivos tocados está en:
`C:\Users\nexte\AppData\Local\Etheria\optimization-implementation-20261011-154831`.
El proyecto fuente conserva originales, escenas de autoría y assets legacy.
Para revertir una pieza, restaurar únicamente su copia correspondiente; no
restaurar el repo entero ni reemplazar cambios ajenos.
