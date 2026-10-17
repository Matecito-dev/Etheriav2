# Etheria — pipeline PBR para Unity 6

## Propósito y dirección visual

Este documento convierte la guía gráfica de Etheria en decisiones aplicables al proyecto Unity 6 con URP. La prioridad es Android; PC conserva una calidad mayor cuando el hardware lo permite. El estilo sigue siendo voxel: los bloques, las alturas escalonadas y las siluetas siguen viniendo de las mallas editables. PBR agrega variación de superficie, relieve de luz y respuesta coherente a la iluminación, sin volver el terreno fotorrealista.

El World Map mantiene EWC1, biomas, coordenadas estratégicas, streaming, chunks y LOD. La aldea sigue compuesta en `Village.unity`; sus meshes y materiales quedan como assets normales editables en Unity. El shader no genera geometría ni crea objetos por celda.

## Lo que se implementa en la primera etapa

- Biblioteca única de mapas PBR 1K para césped, suelo boscoso, tierra, piedra/roca, nieve, adoquines y madera. Los mapas se comparten entre variantes de materiales, aldeas y World Map.
- Materiales guardados en `Assets/_Etheria/Art/Materials/PBR/Materials/` con el shader `Etheria/Terrain/PBR Vertex Palette`.
- Suelo voxel y caminos de `Village.unity` reciben UV de mundo, tangentes y colores blancos de vértice en los meshes ya guardados. Se conserva la geometría, las posiciones y el collider existentes.
- El builder EWC1 emite UV/tangentes proyectados desde coordenadas del mundo y agrupa las caras por ocho superficies. Todos los chunks usan el mismo conjunto de materiales compartidos; no se clona un material por chunk.
- El material legado del estante de agua se conserva en su slot; el mesh separado de agua no cambia.
- Un menú de editor, **Etheria → Art → PBR → Build shared terrain materials**, prepara mapas, máscaras, materiales y referencias de escenas. Volver a ejecutarlo es reproducible. No hay trabajo de horneado en runtime.

### Correspondencia de slots EWC1

| Slot | Datos EWC1 | Superficie |
|---:|---|---|
| 0 | Llanuras y biomas por defecto | césped |
| 1 | Bosque, pantano, jungla y taiga | suelo boscoso |
| 2 | Montaña | terreno rocoso |
| 3 | Agua superficial | material legado de terreno/agua poco profunda |
| 4 | Caminos | adoquines |
| 5 | Costa, desierto y sabana | tierra |
| 6 | Tundra | nieve |
| 7 | Caras de corte rocosas | roca |

Los colores de vértice siguen guardando la paleta de bioma, humedad, variación y bandas voxel. El shader solo suma detalle de albedo y normales con intensidad moderada; no modifica alturas, humedad, ríos, lagos ni el formato EWC1.

## Mapas y contrato de canales

Se conservan los originales de Poly Haven en `Assets/_Etheria/Art/Materials/PBR/SourceMaps/`. Las máscaras generadas se guardan en `GeneratedMasks/`; no reemplazan los originales.

| Textura | Convención de importación |
|---|---|
| Albedo/diffuse | sRGB, mipmaps, lectura CPU desactivada, tileable |
| Normal `nor_gl` | Normal Map, lineal, mipmaps; el shader invierte el canal verde para la base tangente usada por Unity |
| ARM de Poly Haven | Fuente lineal e inmutable: R=AO, G=roughness, B=metallic |
| Máscara Etheria | Lineal: R=metallic, G=AO, B=detail mask reservado, A=smoothness (`1 - roughness`) |

El shader aplica `_BaseColor` y el color de vértice, usa la máscara para metalicidad/AO/smoothness y normal mapping selectivo. No agrega parallax ni triplanar generalizado. Las UV de World Map se proyectan por la cara desde la coordenada global; por eso la textura no reinicia en los bordes de chunk. La escala de cada material se edita en su asset mediante la escala de `_BaseMap`.

## Importación y presupuestos iniciales

La herramienta del editor configura límites de 1024 px, mipmaps, repetición y filtrado trilineal. En Android aplica ETC2 RGB para albedo y ETC2 RGBA para normales/máscaras; deja la compresión de escritorio en la configuración automática de Unity. Los mapas de datos no usan sRGB. La anisotropía se limita a 4. Los mapas fuente necesarios para empacar máscaras quedan con `Read/Write` desactivado después del procesamiento; solo el ARM se habilita temporalmente mientras se genera su máscara.

El shader muestra albedo, normal y máscara (tres muestras de textura por píxel) en las superficies PBR activas. No se copian texturas por material: las variantes comparten los mismos mapas importados. La biblioteca no activa más luces ni sombras, no cambia URP Mobile/PC y no incorpora texturas 2K/4K. El resultado debe medirse en los teléfonos reales de referencia; estos ajustes son valores iniciales, no una promesa de FPS o memoria.

## Fuentes y licencias de los mapas

Los assets enumerados abajo son de Poly Haven y sus páginas publican licencia CC0. Se guardan localmente a 1K con mapas diffuse, normal GL y ARM. La atribución no es obligatoria por CC0; Etheria registra igualmente la procedencia y licencia para mantener trazabilidad.

| ID | Uso | Fuente |
|---|---|---|
| `grass_ground` | césped de aldea y llanuras del mundo | [Poly Haven](https://polyhaven.com/a/grass_ground) |
| `forrest_ground_01` | variaciones de pradera y biomas boscosos | [Poly Haven](https://polyhaven.com/a/forrest_ground_01) |
| `dirt_floor` | tierra, caminos de tierra y costa | [Poly Haven](https://polyhaven.com/a/dirt_floor) |
| `rocky_terrain` | superficies de montaña | [Poly Haven](https://polyhaven.com/a/rocky_terrain) |
| `rock_01` | roca y caras voxel de corte | [Poly Haven](https://polyhaven.com/a/rock_01) |
| `snow_02` | tundra y superficies nevadas | [Poly Haven](https://polyhaven.com/a/snow_02) |
| `cobblestone_floor_001` | caminos de adoquín y rutas EWC1 | [Poly Haven](https://polyhaven.com/a/cobblestone_floor_001) |
| `fine_grained_wood` | material base compartido para una fase posterior de edificios | [Poly Haven](https://polyhaven.com/a/fine_grained_wood) |

[Licencia CC0 de Poly Haven](https://polyhaven.com/license). La inclusión de la madera en la biblioteca no cambia los materiales ni atlas de los edificios en esta etapa.

## Técnicas evaluadas y decisión para Etheria

| Técnica | Uso previsto | Estado / límite |
|---|---|---|
| Albedo, normal, AO, roughness/smoothness y metallic | Suelo, caminos, roca, madera y piedra compartidos | Aplicados a terreno y caminos; valores conservadores para móvil |
| Máscara empaquetada | Reducir lecturas y documentar canales de datos | Aplicada, con el contrato Etheria indicado arriba |
| UV mundiales/proyección por cara | Repetición sin costuras en chunks y caras voxel | Aplicada; la proyección es planar por orientación de cara |
| Normal mapping | Juntas, tierra y relieve superficial | Aplicado con intensidad baja/moderada; no sustituye silueta |
| Triplanar selectivo | Pendientes muy inclinadas cuando una proyección plana muestre estiramiento | Siguiente iteración; no activado globalmente, por coste adicional de muestras |
| Mezcla por bioma/altura/humedad | Transición visual del terreno EWC1 | La selección actual por biome y color conserva datos existentes; blending continuo se evalúa después de captura visual y medición |
| Parallax / POM | Adoquines y superficies protagonistas a cámara cercana | No activado; coste alto por píxel y poca ganancia en zoom estratégico |
| Decals | Barro, marcas y nieve local | Futuro; no se agregan decals móviles en esta etapa |
| Vertex displacement / teselado | Siluetas o relieve geométrico real | No usar en el World Map; el relieve ya lo da la malla voxel EWC1 |
| Baking high-to-low | Detalle de arquitectura sin aumentar triángulos | Fase posterior para edificios; fuentes de edificios permanecen intactas |
| Trim sheets y atlas | Reutilizar piedra, madera, techos y molduras entre construcciones | Fase posterior; no cambiar atlas KayKit ni modelos existentes |
| LOD/HLOD/impostors | Vegetación, complejos y edificios a zoom lejano | La primera etapa conserva el LOD/chunk actual; optimización avanzada requiere medición |
| Lightmaps/baking de iluminación | Áreas estáticas de aldea | Futuro; validar variantes por raza/nivel y la iluminación día/noche antes de hornear |
| Asset Forge | Revisar UV, materiales, escala, pivote, LOD y dependencias | Diseño de herramienta futura, no bloquea el terreno PBR actual |

## Etapas siguientes

1. **Prueba visual y rendimiento:** comparar Village y World Map en URP Mobile y PC, día/noche, vista cercana/regional, biomas, pendientes, costa, ríos, lagos, transiciones de LOD y costuras entre chunks. Registrar frametime, GPU, memoria de texturas y tamaño de la build antes/después en el mismo dispositivo.
2. **Edificios:** revisar la licencia y el atlas de cada modelo, definir trim sheets de piedra/madera/tejas, preparar UV y variantes raciales, hornear normal/AO high-to-low cuando exista una fuente autorizada y preservar los modelos editables.
3. **LOD/HLOD:** perfiles por dispositivo y tamaño proyectado, con histéresis. Mantener ciudades/campamentos estratégicos seleccionables al cambiar la representación.
4. **Blending de terreno:** elegir por biome, altura, pendiente, humedad y cercanía a agua, con un número acotado de materiales; añadir triplanar únicamente donde la captura muestre estiramiento.
5. **Luces horneadas y detalles dinámicos:** hornear solo iluminación estática de una escena aprobada; mantener pocas luces reales, emisión para antorchas/ventanas y respetar el tiempo autoritativo del servidor.
6. **Asset Forge:** importar sin destruir el original, validar mapas/licencias, normalizar pivote/escala/UV, preparar materiales/LOD, crear Prefab editable y guardar métricas y procedencia.

## Herramientas de referencia

- [Blender Cycles Baking](https://docs.blender.org/manual/en/latest/render/cycles/baking.html): bake de normal, AO y mapas de alta a baja.
- [Material Maker](https://github.com/RodZill4/material-maker): autoría de materiales procedurales; revisar versión y licencias de recursos externos.
- [Materialize](https://github.com/BoundingBoxSoftware/Materialize): derivación de mapas; licencia de la herramienta y de las fuentes se revisa por separado.
- [Unity Procedural Building Generator](https://github.com/Rumesic/Unity-Procedural-Building-Generator): referencia para generar prefabs durante autoría, no en cada inicio del juego.
- [meshoptimizer](https://github.com/zeux/meshoptimizer), [glTF-Transform](https://github.com/donmccurdy/glTF-Transform) y [xatlas](https://github.com/jpcy/xatlas): opciones futuras para optimización y UV; probar compatibilidad con los importadores de Unity antes de estandarizar.

## Límites de esta entrega

Esta primera pasada aplica PBR a terreno y caminos únicamente. No cambia modelos/atlas de edificios, murallas, geometría voxel, coordenadas, colisiones estratégicas, World Map API, EWC1 ni reglas del juego. Tampoco integra aún Asset Forge, baking, trim sheets, LOD avanzado, terreno volumétrico, triplanar ni parallax. La escena conserva control manual: después de crear la biblioteca, los materiales y los meshes quedan como assets inspeccionables y editables en Unity.
