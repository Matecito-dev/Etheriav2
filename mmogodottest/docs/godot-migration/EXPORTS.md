# Exportación de Etheria Godot

### Revalidación Web y editor — 2026-10-10

- Se regeneró solo `Web` (debug) con Godot 4.7.2 hacia `apps/web/public/godot/index.html`; Next local respondió HTTP 200 para HTML, JS, WASM y PCK después de la exportación.
- No se ejecutó ningún preset Android ni se generó APK/AAB. Esta compilación Web no sustituye el login real, la revisión visual ni las comprobaciones de móvil.

Los presets de `export_presets.cfg` preparan Windows x86_64, Linux x86_64, navegador WebGL 2, Android APK y Android App Bundle. Los archivos se generan en `builds/` y el directorio queda fuera del control de versiones.

## Requisitos locales

- Godot **4.7.2** y sus export templates de la misma versión.
- Android: Android SDK, JDK 17 o posterior y las rutas del SDK/JDK configuradas en Godot Editor Settings. Esta máquina ya tiene SDK en `C:\Users\nexte\.worldclub\android-sdk` y JDK 21 en `C:\Users\nexte\.worldclub\jdk\jdk-21.0.11+10`.
- Android AAB: ejecutar una vez `Project > Install Android Build Template` en el editor. La plantilla completa incluye `android/build/assetPackInstallTime/build.gradle`; el script de exportación verifica que exista porque el AAB falla si falta ese módulo. AAB usa Gradle y APK de prueba usa la plantilla Android precompilada.
- Android release: definir `GODOT_ANDROID_KEYSTORE_RELEASE_PATH`, `GODOT_ANDROID_KEYSTORE_RELEASE_USER` y `GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD` fuera del repositorio. No guardar ni registrar estos valores en archivos versionados.

Se instaló desde el distribuidor oficial el conjunto mínimo de templates 4.7.2: Windows x86_64, Linux x86_64, Web sin threads y Android. El paquete completo pesa aproximadamente 1.28 GB; se extrajeron solo los archivos de estas plataformas. `scripts/install_export_templates.ps1` reproduce esta instalación selectiva con un archivo TPZ local. El script de exportación informa la plantilla que falta antes de compilar.

## Comandos en PowerShell

Godot se encuentra en esta máquina dentro de la carpeta `C:\Users\nexte\Downloads\Godot_v4.7.2-stable_win64.exe`; el ejecutable está dentro de ella. El script prefiere la variante de consola para capturar el resultado del export. Detecta esa ubicación automáticamente, o puedes indicar la ruta explícita:

```powershell
$env:GODOT_BIN = "C:\Users\nexte\Downloads\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"
.\scripts\export_godot.ps1 -Preset "Windows Desktop"
.\scripts\export_godot.ps1 -Preset "Linux Desktop" -Configuration release
.\scripts\export_godot.ps1 -Preset "Web"
.\scripts\export_godot.ps1 -Preset "Android APK"
.\scripts\export_godot.ps1 -Preset "Android AAB" -Configuration release
```

## Vista previa web local

Después de exportar el preset `Web`, iniciar el cliente y reenviar sus rutas `/api` a la app local de Etheria:

```powershell
python .\scripts\serve_web_preview.py
```

Abrir `http://localhost:4173/`. El servidor solo escucha en `127.0.0.1`, sirve `builds/web` con `application/wasm` y reenvía las solicitudes `/api` al Next.js local en `127.0.0.1:3001`; no modifica ni inicia la base de datos. Se puede cambiar el puerto de vista previa con `--port` y el puerto local de Next.js con `--api-origin http://127.0.0.1:3001`. Requiere que la API web esté levantada aparte.

Para distribuir a Google Play hay que confirmar el identificador de paquete y utilizar un keystore release propio. El valor actual `com.etheria.game` es un identificador de trabajo: cambiarlo después de publicar impediría actualizar esa aplicación como el mismo paquete.

## Límites de publicación

- Los presets y el script no significan que ya existan builds publicados. El export solo se considera válido si Godot sale con código cero y crea el archivo de salida.
- La API del proyecto sigue apuntando por defecto a `127.0.0.1:4000`. Los binarios de escritorio y Android no son distribuibles hasta incorporar una URL HTTPS de producción en la configuración de runtime.
- El export Web está configurado como WebGL 2 sin threads para evitar exigir headers de aislamiento de origen cruzado. En builds web, las llamadas de API se envían al `/api` de su mismo origen para usar el rewrite de Next y la cookie del navegador; falta verificar inicio/cierre de sesión desde el build servido junto con ese host.
- El preset Web usa opciones conservadoras: Godot 4.7.2 rechazó una combinación extendida de opciones PWA/compresión sin describir la opción conflictiva; el preset mínimo exporta correctamente.
- El proyecto importa compresión de texturas ETC2/ASTC y S3TC/BPTC para Android y escritorio; la configuración está en `project.godot`.
- El renderer de este proyecto es Compatibility, el método admitido por Godot 4 para WebGL 2. El export Web necesita publicarse con sus archivos `.wasm`, `.pck` y recursos junto al HTML; no basta con copiar el HTML.

## Verificación realizada

Importación y exportación verificadas con Godot 4.7.2: Windows x86_64 debug, Linux x86_64 debug, Web debug sin threads y Android APK debug firmado; `apksigner` confirma firmas v2 y v3 del APK. El smoke de navegación pasa y cubre también la descripción, población y temporada del selector de mundos. La app Windows había arrancado en modo headless contra la API local y `/health` devolvió `status: ok` en una verificación anterior.

### Verificación de los cambios gráficos y del WorldMap — 2026-10-09

- Se reexportaron con código de salida cero los presets Windows Desktop, Linux Desktop, Web y Android APK debug usando el código actual.
- Web contiene el conjunto esperado para publicar: `index.html`, `index.js`, `index.pck`, `index.wasm` y los iconos/worklets exportados.
- `apksigner verify --verbose --print-certs` valida la APK y confirma las firmas v2 y v3. La APK usa el certificado debug predeterminado de Godot; no es una firma de distribución.
- El ejecutable Windows recién exportado se inició en modo headless con `--quit-after 90` y terminó con código cero.
- Los seis smoke runners y el escaneo headless del editor pasaron después de los cambios de perfiles gráficos y día/noche del WorldMap.
- Estos resultados prueban importación, generación de artefactos, firma debug y lógica automatizada. No prueban ejecución del build Windows/Linux, autenticación en navegador, instalación en teléfono, FPS, memoria, temperatura ni batería. Esas verificaciones siguen pendientes.

### Verificación del editor portrait y selección de edificios — 2026-10-09

- Pasaron los nueve smoke runners actuales: `hud`, `village`, `village_authoring`, `village_editor`, `navigation`, `graphics`, `world_map`, `api_retry` y `labs`.
- Se regeneraron Windows, Linux, Web y Android APK con el código que incluye selección por rayo 3D y reflow de login para teclado virtual. Los cuatro exports terminaron con código cero.
- La APK debug se validó con `apksigner`: firmas v2 y v3 presentes. No hay dispositivo listado por `adb devices`, así que la instalación y el comportamiento táctil/IME real todavía no están comprobados.
- El binario Windows exportado arrancó en headless durante 90 frames y salió con código cero. La exportación Web tiene `index.html`, `index.js`, `index.pck` e `index.wasm`; aún falta abrirla en navegador y probar autenticación con cookie.
- No se intentó volver a exportar el AAB: la verificación anterior quedó incompleta tras el build Gradle. El AAB, la firma release, la ejecución Linux y la experiencia visual en dispositivos siguen pendientes.

El template Gradle local había perdido `android/build/assetPackInstallTime/build.gradle`; se restauró desde `android_source.zip` de las plantillas oficiales Godot 4.7.2. Gradle llegó a construir el AAB de depuración (93.536.398 bytes) con `BundleConfig.pb`, manifiesto y dex. El proceso de exportación quedó bloqueado después de escribirlo y se detuvo; por eso el AAB queda **generado, pero no verificado como export limpio**. Además, el AAB de depuración no tiene firma. El AVD `Medium_Phone` no pudo arrancar porque Android reportó espacio insuficiente para su partición de datos de 10 GB. Google Play requiere una keystore release propia. Web requiere además probar autenticación en navegador móvil y escritorio.

### Validación actual de selección y exports — 2026-10-09

- Pasaron los nueve smoke runners: `api_retry`, `graphics`, `hud`, `labs`, `navigation`, `village_authoring`, `village_editor`, `village` y `world_map`. El smoke de aldea ahora desactiva los colliders de edificios y verifica que el fallback de profundidad seleccione la Mina de oro y la Cantera correctas en las cuatro razas.
- Se reexportaron con código cero Windows Desktop, Linux Desktop, Web y Android APK debug. El ejecutable Windows arrancó en modo headless y salió con código cero; `apksigner` verificó las firmas APK v2 y v3.
- La vista previa local sirvió `/`, `index.js`, `index.pck` e `index.wasm` con HTTP 200 y los tipos MIME esperados. `/api/editor/layout` respondió HTTP 200 y la revisión compartida actual es 10.
- El intento actual de Android AAB escribió un ZIP de 136.868.902 bytes que contiene `BundleConfig.pb`, `base/manifest/AndroidManifest.xml` y `base/dex/classes.dex`. Godot siguió abierto sin actividad después de terminar Gradle; el proceso exacto de exportación se detuvo y el script devolvió código -1. Se considera un AAB generado, **no un export limpio verificado**. Es un artefacto debug y no tiene firma de distribución.
- No se completó una inspección interactiva del runtime Web: el helper local del navegador no pudo inicializarse (error de ruta del kernel), aunque la respuesta HTTP y el proxy de layout sí funcionaron. Siguen pendientes login con cookie en navegador, instalación e interacción en Android real, ejecución Linux fuera del WSL sin glibc, AAB limpio, visualización de la escena en dispositivos y métricas de rendimiento reales.

### Verificación incremental del port y las colas visuales — 2026-10-09

- Con Godot 4.7.2 se exportaron con código cero los presets Windows Desktop, Linux Desktop, Web y Android APK debug tras añadir el estado de andamios/progreso de mejoras y el refresco selectivo de edificios. Web generó `index.html`, `index.js`, `index.pck` e `index.wasm`.
- `apksigner verify --verbose --print-certs` confirmó las firmas v2 y v3 de la APK debug.
- Pasaron `smoke_village_runner.tscn`, `smoke_village_editor_runner.tscn`, `smoke_village_authoring_runner.tscn`, `smoke_hud_runner.tscn` y `smoke_navigation_runner.tscn`. El de aldea cubre tiers, selección por malla e indicador, cola de mejora, andamios, retirada al completar y preservación de cámara/selección. El de navegación envía eventos de pulsación/liberación del mouse por el GameShell completo y verifica la navegación Aldea ↔ Mapa.
- El ejecutable Windows debug recién exportado se inició en headless con `--quit-after 90` y salió con código cero.
- El AAB debug produjo un ZIP de 136.861.339 bytes con `BundleConfig.pb`, `base/manifest/AndroidManifest.xml` y `base/dex/classes.dex`. El exportador Godot/Gradle quedó activo después de escribirlo y no devolvió código de salida; se cerró únicamente ese proceso. `jarsigner` lo reporta unsigned, como corresponde a este artefacto debug. No se considera un export limpio ni listo para Play.
- Esto no sustituye la instalación en Android real, la prueba de login Web, las pruebas visuales de interacción ni un AAB release firmado con la keystore del proyecto.

### Auditoría de migración portrait y terreno de autoría — 2026-10-10

- Al retomar la revisión, el runner de aldea detectó errores de tipado GDScript en la selección por triángulos. Se añadieron tipos explícitos; los nueve smoke runners pasan ahora con Godot 4.7.2.
- El editor de Godot proyectaba la colocación sobre Y=0. `VillageCoordinates` ahora es la fuente compartida de interpolación bilineal; terrain, edificios, caminos y la herramienta de colocación usan la misma altura. El rayo de autoría rechaza posiciones fuera de la aldea.
- `smoke_village_authoring_runner.tscn` cubre la interpolación, la proyección a altura de terreno y el límite de colocación; autoría/codec/importación/exportación local siguen pasando.
- Esta verificación no inicia sesión contra una cuenta real, no instala el cliente en un teléfono y no mide rendimiento en dispositivos. Tampoco se generaron exportaciones nuevas; no se generaron APK ni AAB.

### Reacomodo de aldea y selección por malla — 2026-10-09

- Se reordenaron los doce edificios en tres bandas visuales y se ajustaron los anclajes del diseño local y el fallback web.
- PostgreSQL local guardó el diseño compartido como revisión 11 dentro de una transacción con historial; `GET /api/editor/layout` devolvió revisión 11.
- Play ahora usa el diseño publicado directamente. La selección compara intersecciones con triángulos visibles, ignora huecos de la geometría y reserva el AABB para modelos importados sin triángulos legibles. Mina y cantera se redujeron a una huella máxima de 5,4 m y se compactaron los adornos de la cantera.
- No se ejecutaron smoke tests ni exports después de estos cambios. La compilación GDScript, el clic en la mina y la disposición final todavía requieren una comprobación visual en Godot.

### Continuación web de rutas seguras de patrulla — 2026-10-10

- Se exportó únicamente `Web` en modo debug al destino de Next `apps/web/public/godot/index.html`; no se generaron nuevos APK/AAB ni se ejecutó ningún preset Android. Los artefactos debug APK/AAB que ya existen en `builds/android` provienen de iteraciones anteriores; el AAB anterior sigue sin firma/validación limpia.
- La página Next, el export Web HTML/JS/WASM/PCK y la API local respondieron HTTP 200. La comprobación confirma disponibilidad del paquete, no sustituye iniciar sesión y revisar la escena en navegador interactivo.
### Web debug actualizado — 2026-10-10

- Tras ajustar el planificador NPC para evitar modelos `AVAILABLE`/`BLOCKED`, se regeneró únicamente el preset `Web` a `apps/web/public/godot/index.html`. Next devolvió HTTP 200 para HTML, JS, WASM y PCK, y la API local devolvió 200 en `/health`.
- No se ejecutó preset Android ni se generó APK/AAB. La revisión autenticada y visual en navegador sigue pendiente porque el helper de UI local no inicializó.
### Web debug actualizado con patrulla de tres guardias — 2026-10-10

- El preset `Web` se regeneró tras incluir tres Knights animados. La exportación de Godot se verificó por sus archivos y respuestas HTTP 200; no equivale a una inspección visual autenticada.
- No se ejecutó ningún preset Android ni se generó APK/AAB.

### Web debug actualizado con puntos de guardia y efectos — 2026-10-10

- Se exportó únicamente `Web` con Godot 4.7.2 después de completar el editor de puntos de guardia y efectos ambientales. El export terminó con código cero y escribió `apps/web/public/godot/index.html` junto con JS, WASM y PCK.
- Next local en `localhost:3001` respondió HTTP 200 para los cuatro archivos; el layout compartido sigue en revisión 14. El endpoint de lectura devuelve las capas `npcSpawns` y `effects` con valor por defecto `true`.
- Pasaron los diez smoke runners de Godot, incluyendo la creación/eliminación de guardias por punto de aparición, validación de ruta segura, edición de efectos e intensidad, validación del formato compartido, HUD, navegación y WorldMap. TypeScript y el smoke aislado de normalización web también pasaron.
- El smoke de rutas administrativas no se pudo ejecutar directamente fuera del runtime de Next porque importa el guard `server-only`; no se intentó publicar ni cambiar la revisión PostgreSQL. La lectura GET fue de solo consulta.
- No se ejecutó ningún preset Android ni se generó o modificó APK/AAB. Inicio autenticado y revisión visual en navegador/dispositivo siguen pendientes.
