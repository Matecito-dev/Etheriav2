# Etheria Unity 6 — reloj, clima y ambiente

## Qué queda editable en Unity

La presentación se guarda en las escenas `Assets/_Etheria/Scenes/Village.unity` y `Assets/_Etheria/Scenes/WorldMap.unity`, y en `ScriptableObject` bajo `Assets/Resources/EtheriaEnvironment/`. Los scripts reciben referencias serializadas y animan luces, materiales, partículas y audio; no generan el terreno ni las nubes como geometría de juego al iniciar.

Para volver a instalar los objetos base o validar el catálogo, usar **Etheria > Environment > Install authored weather and Slavic village** y **Etheria > Environment > Validate Slavic village catalog**. La instalación crea prefabs una sola vez y conserva los ya existentes para no pisar ediciones del artista. Las dos escenas y los perfiles siguen siendo editables desde el Inspector.

## Reloj compartido

1. La respuesta inicial de partida entrega `serverTime`, `serverLocalTime`, `serverTimeZone` y `serverUtcOffsetMinutes`.
2. `EtheriaAppController` ancla ese instante en `EtheriaServerClock`; desde allí el reloj avanza con `Stopwatch`, no con la hora del teléfono.
3. `EtheriaEnvironmentCycle` evalúa la misma hora local del servidor en ambas escenas y aplica la curva del asset `DefaultDayNight.asset` a sol, color e intensidad, ambiente, cielo, sombras, luna y estrellas.
4. Al sincronizar otra respuesta del servidor se reemplaza el ancla. Si no hubo conexión todavía, la vista mantiene un fallback cosmético local hasta poder sincronizar.

Los horarios y curvas se editan en `DefaultDayNight.asset`. El nivel de luz nocturna conserva un mínimo de lectura para reconocer terreno y edificios.

## Clima

`WorldMapWeatherModel` sigue siendo la fuente cosmética determinista. Se muestrea el clima usando mundo, semilla, estación, celda/bioma, humedad, altura, hidrología y periodo de tiempo. La aldea consulta su celda EWC1, y el World Map consulta la región visible; no se añade una API meteorológica ni se cambian reglas de partida. El destello de tormenta utiliza `EtheriaStormLightning` compartido para que ambas representaciones puedan coincidir en la misma región y ventana temporal.

Los presets editables están en `Assets/Resources/EtheriaEnvironment/Weather/`: despejado, nublado, lluvia, tormenta, nieve, niebla y polvo. Controlan cobertura, precipitación, densidad de niebla, humedad, viento, tono y presupuesto de partículas. En la aldea la lluvia se desplaza con el viento, el material recibe humedad mediante `MaterialPropertyBlock`, y lluvia/viento/truenos usan el bus de ambiente. El World Map mueve nubes KayKit ancladas al mundo, reduce la precipitación según el perfil/calidad y conserva visibles las entidades de estrategia.

Las referencias de nubes, partículas, emisores, fuentes de audio, luces, postprocesado y rig celeste se guardan en las escenas. Ajustar sus transforms y referencias desde el Inspector; el controlador solo actualiza sus parámetros.

## Perfiles gráficos

Los assets `Performance.asset`, `Balanced.asset` y `Quality.asset` son los presupuestos por dispositivo. Android y Web empiezan en Performance; escritorio empieza en Balanced. `ProfileSettingsController` permite cambiarlo en juego.

| Perfil | Render/FX | Sombras y postprocesado |
| --- | --- | --- |
| Performance | Escala URP 0,72; pocas partículas/nubes y luces puntuales | Sombras duras o desactivadas; postprocesado apagado |
| Balanced | Escala URP 0,92; presupuesto intermedio | Sombras limitadas y postprocesado moderado |
| Quality | Escala URP 1,12; máximo presupuesto habilitado por el dispositivo | Sombras/postprocesado mayores y niebla volumétrica local en Android/PC; Web conserva niebla ligera |

`EtheriaGraphicsQuality` escribe la escala en `UniversalRenderPipelineAsset.renderScale` mientras usa URP. Conserva `ScalableBufferManager` solo como fallback para otros render pipelines; no depende de activar resolución dinámica en la cámara.

### Volumetría Quality

Se instaló [`com.cqf.urpvolumetricfog` 0.5.91](https://github.com/CristianQiu/Unity-URP-Volumetric-Light), MIT, desde Git. `Packages/packages-lock.json` fija el commit `354ebc5b6ed3c2c40dc9797c813b56d5da213c4e`. Su Renderer Feature está agregado a `PC_Renderer` y `Mobile_Renderer`; cada escena tiene un `Volume` y perfil propios, editable desde Unity. El perfil `Quality` activa ese root en Android/PC; Performance y Balanced lo mantienen apagado. WebGL lo mantiene apagado porque el paquete declara que no lo soporta.

La aldea usa niebla suave a 72 unidades y 48 pasos. El World Map usa un alcance local de 512 unidades —el máximo que admite el parámetro del paquete—, densidad baja y 24 pasos para no cubrir el mapa estratégico. El efecto solo opera dentro del alcance de cámara y puede no notarse al alejarse. El paquete advierte que los objetos transparentes no se mezclan perfectamente con la niebla y que sumar luces locales eleva el coste; por eso Etheria contribuye solo la luz principal y no crea luces volumétricas adicionales. El World Map conserva sus nubes, precipitación y fog ligera también en Web.

Para volver a preparar los objetos desde el Editor, usar **Etheria > Environment > Configure Quality volumetric fog** después de instalar el paquete. Las escenas no usan volumetría en el estado guardado inicial: el runtime activa los roots según el perfil y la plataforma.

## Edificios de aldea

El catálogo runtime `Assets/_Etheria/Art/Catalogs/VillageBuildingCatalog.asset` conserva las 12 claves de edificio y ahora tiene referencias para 4 facciones × 5 tramos visuales. Las 240 variantes son prefabs editables en `Assets/_Etheria/Art/Buildings/SlavicVillage/Generated/`. Los `VillageBuildingSlot`, sus IDs, coordenadas, nombreplates, niveles y selección se conservan.

El kit incluye casas y edificios administrativos, además de una torre de aldea, un refugio de cría, un módulo de campo, un puesto cubierto, rocas, una herramienta de minería y un montón de madera. El catálogo usa la torre y el refugio para esos tipos, y adjunta campo/puesto/madera/roca/herramienta a las composiciones correspondientes. No hay edificios funcionales de mina, cantera, cuartel, aserradero, almacén o biblioteca; en esos casos se conserva una arquitectura de casa/administración y se complementa visualmente cuando hay una pieza apropiada. Las facciones se diferencian con estandartes y los cinco tramos usan familias y escalas progresivas. No se altera la lógica económica.

Las banderas, ventanas y materiales anexos se crean una vez en el Editor como parte de prefabs normales. Se pueden mover, reemplazar o borrar desde Prefab Mode. Las variantes de raza comparten la arquitectura del paquete, con estandartes azul, verde, rojo o amarillo.

## Licencias y tamaño

- El Slavic Medieval Village Free Kit permanece bajo la licencia estándar de Unity Asset Store, no bajo una licencia abierta atribuida por este proyecto. Conservar la copia fuente, su cuenta/licencia de Asset Store y los términos vigentes.
- Los tres efectos de ambiente documentados son CC0; véase [`ETHERIA_AUDIO_ATTRIBUTION.md`](../audio/ETHERIA_AUDIO_ATTRIBUTION.md). Los archivos actuales son copias MP3 ligeras que ya estaban en el proyecto.
- El proyecto conserva recursos originales del paquete como respaldo. Que un asset exista en `Assets` no demuestra que una build concreta lo incluya; el tamaño final todavía debe verificarse mediante Build Report para cada plataforma. Esta entrega no produjo APK ni perfil de FPS en un dispositivo.

## Comprobaciones de esta entrega

- Unity 6.3.26f1 recompiló scripts sin errores. La consola conserva advertencias `CS0414` preexistentes de campos de URL sin uso en `EtheriaApiClient`; no se originan en el sistema ambiental.
- El catálogo contiene 12 tipos × 4 facciones × 5 tramos, sin referencias vacías.
- Se guardaron las escenas Village y WorldMap con controladores y objetos ambientales authored.
- No se hizo build Android/Web ni se midió rendimiento en móvil; se deben hacer esas comprobaciones en hardware real antes de fijar Performance como un objetivo de FPS garantizado.
