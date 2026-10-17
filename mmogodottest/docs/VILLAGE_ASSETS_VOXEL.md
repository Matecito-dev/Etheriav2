# Assets y composición de la aldea Godot

Esta guía cubre la aldea 3D y su editor de autoría. El diseño visual compartido controla anclas, caminos, murallas, plaza, terreno y decoración; el snapshot del servidor sigue determinando qué edificios existen, sus niveles y sus estados. Las razas comparten la composición. Los modelos reciben el acento visual de su raza y los orcos usan la paleta cálida amarilla.

## Packs activos

| Pack | Licencia | Carpeta runtime | Uso en aldea |
|---|---|---|---|
| Felix Strefter, Medieval Voxel Assets | CC0-1.0 | `assets/3d/etheria-village-voxel/felix-medieval/` | Edificios predeterminados (casas, torres y kiosco), banderas, puestos, carros, farolas y utilería. |
| Felix Strefter, Dungeon Voxel Assets | CC0-1.0 | `assets/3d/etheria-village-voxel/felix-dungeon/GLFT/` | Barriles, cajas, piezas y utilería ambiental. |
| Dhil, Medieval Voxel Pack | CC0-1.0 | `assets/3d/etheria-village-voxel/vox/dhil/` | Naturaleza, casas y utilería convertida de `.vox` a `.glb`. Los modelos `Farm-0/1/2` son herramientas de campo, no edificios de granja. |
| padadu, Voxel Pack 06 | CC0-1.0 | `assets/3d/etheria-village-voxel/vox/padadu/` | Pozos, faroles, muros modulares y utilería convertidos de `.vox` a `.glb`. |
| KayKit, Adventurers | CC0-1.0 | `assets/3d/kaykit-adventurers/` | Patrullas 3D activas con clips importados: Knight (humanos/enanos), Barbarian (orcos) y Rogue (elfos). Mage queda en el selector. |
| Quaternius, Medieval Village MegaKit Standard | CC0-1.0 | `assets/3d/quaternius-medieval-modular/` | Baldosas modulares de plaza y pisos. Sus `.bin` y texturas GLTF se conservan junto a los modelos. |
| Quaternius, Stylized Nature MegaKit Standard | CC0-1.0 | `assets/3d/quaternius-stylized-nature/` | Árboles, arbustos y matas floridas con materiales; decoración inicial y paisaje exterior; rocas de cantera. |
| Kenney, Fantasy Town Kit 2.0 | CC0-1.0 | `assets/3d/kenney-fantasy-town/` | Puestos, faroles, fuentes, setos, árboles, carros y banderas del selector. Los diez GLB usan la paleta CC0 `Textures/colormap.png`, recuperada del pack completo. |
| Quaternius, Medieval Village MegaKit Standard (muros) | CC0-1.0 | `assets/3d/quaternius-medieval-village/` | Tramos y portón texturizados usados por la muralla de la aldea. |
| KayKit Medieval Hex | CC0-1.0 | `assets/3d/kaykit-medieval-hex/` | Edificios de juego activos con variantes azul, verde, roja y amarilla; también proporciona murallas de madera para el corral del establo. |

Los archivos originales y los packs completos se conservan en `C:\Users\nexte\OneDrive\Escritorio\programacion\etheria\asset-library\source-packs\`; no se eliminó ni se editó el material de origen. Las carpetas runtime son copias/derivados explícitos para Godot. Cada manifiesto contiene IDs estables, formato, checksum SHA-256, licencia, URL de origen y checksums de buffers/texturas GLTF externos.

El registro usa el castillo KayKit por raza para el Ayuntamiento; la variante orca es `building_castle_yellow.gltf`. Los demás roles usan siluetas KayKit asociadas al trabajo: mina, herrería con rocas para cantera, aserradero, molino, cuartel/arquería por tier, taberna, iglesia, mercado, torre y casas para almacén/establo. El establo añade un corral de madera KayKit; no usa `Farm-0/1/2`, porque esos GLB son herramientas de campo, no edificios. La granja añade detalle agrícola Dhil; la mina suma carro y monedas, y los edificios de trabajo reciben utilería Felix/Dungeon. Los edificios y banderas automáticas orcas usan el set amarillo KayKit. El renderer normaliza dimensiones distintas de los packs y limita la huella visual; el tamaño editado por el usuario sigue multiplicando esa escala.

La muralla de la aldea usa los tramos rectos y el portón Quaternius `Wall_UnevenBrick_*`; segmentos perpendiculares forman las esquinas. Las patrullas activas usan modelos 3D riggeados de KayKit Adventurers y reproducen `Walking_A`: Knight para humanos/enanos, Barbarian para orcos y Rogue para elfos. Tres guardias recorren el perímetro interior; hasta doce pueden configurarse desde el editor. El planificador de rutas evita edificios, objetos y murallas. `village_voxel_guard.gd` queda como respaldo si no se puede cargar un modelo o su clip.

## Registro y selector

`features/buildings/voxel_asset_registry.gd` resuelve los modelos visuales, variantes de raza, paredes, plaza, cantera, farolas y decoración.

- `building_model(type, race, tier)` elige una silueta KayKit por función, raza y tier. El Ayuntamiento orco usa el castillo amarillo; los tiers cambian algunas siluetas y escalan gradualmente sin alterar niveles, coordenadas, reglas ni huellas del servidor. El establo usa una casa de la raza activa y suma un corral de madera para distinguir su función.
- `building_catalog()` enumera los modelos importados de Felix, KayKit, KayKit Adventurers, Dungeon, Dhil, padadu, Kenney Fantasy Town y los subconjuntos runtime de Quaternius para seleccionarlos en el editor. El dock Godot muestra una vista previa 3D giratoria del modelo escogido junto con formato, procedencia y licencia; solo carga el recurso seleccionado. Los personajes aparecen en `Personajes`; la vegetación de Kenney/Quaternius en `Naturaleza`; los módulos de piso y muro en `Terreno`.
- `selection_for_path()` guarda un ID runtime estable para assets empaquetados y una referencia `source:<pack>/<path>` para modelos del catálogo de desarrollo, junto con URL, formato y licencia. `resolve_selection()` resuelve la copia local y evita que referencias antiguas vuelvan al juego.
- `wall_straight()` y `wall_gate()` resuelven los módulos texturizados Quaternius `Wall_UnevenBrick_Straight` y `Wall_UnevenBrick_Door_Round`. `wall_corner()` conserva una pieza Felix para el selector, aunque el perímetro continuo no la instancia. `plaza_floor()` elige los GLTF modulares de Quaternius. `quarry_rock()` alterna las rocas CC0 de Quaternius.

El renderer mantiene una escena funcional por tipo de edificio, etiqueta siempre visible, selección, colisión precisa, iluminación, detalles de mina/cantera y estados de construcción/mejora. Algunos roles comparten las casas KayKit A/B cuando los packs no incluyen una silueta de establo o almacén dedicada. La raza activa elige la paleta del pack; la representación visual no cambia las reglas de juego.

## Composición compartida y autoría

`assets/layout/default_layout.json` es la composición inicial de la aldea. Conserva los anclajes guardados y comienza sin piso de plaza ni caminos; el jugador dibuja y coloca sus propios caminos desde el editor. La generación de patrullas evita edificios y murallas; sus puntos editables comparten las mismas coordenadas guardadas.

En el editor se puede colocar y transformar edificios de planificación, caminos, luces y decoración; además, se pueden pintar/esculpir alturas del terreno. Los objetos conservan IDs, capas, visibilidad y bloqueos. Las dimensiones visuales se normalizan para presentación sin sobrescribir los niveles ni las posiciones del servidor. La aldea mantiene cámara táctil/zoom y HUD responsive existentes.

## Cambiar modelos

1. Abre el proyecto Godot y la escena/editor de autoría de aldea.
2. Selecciona el edificio y abre el selector de modelos.
3. Filtra por nombre o categoría y elige un recurso CC0 empaquetado. El catálogo incluye modelos de edificios, terreno, naturaleza, objetos y personajes de los packs locales documentados. Las patrullas predeterminadas ya usan los modelos KayKit Adventurers correspondientes a la raza y sus clips de caminata.
4. Guarda el borrador y publica usando el flujo de diseño existente.

Para agregar un pack al selector, cópialo a una carpeta runtime bajo `assets/3d/`, conserva todos los archivos GLTF referenciados, agrega su licencia y atribución, añade un mapeo de origen en `voxel_asset_registry.gd` y la fuente al manifiesto. Verifica que `selection_for_path()` y `resolve_selection()` puedan completar el viaje de ida y vuelta. Después ejecuta `python tools/build_voxel_asset_manifest.py` y los smoke runners.

## Verificación y límites

El estado del proyecto debe verificarse con importación headless y smoke runners `village`, `village_editor` y `village_authoring`. Se puede generar y probar la exportación Web en `apps/web/public/godot/`. No se genera APK/AAB por instrucción expresa. La verificación automatizada no reemplaza la inspección visual en el editor/Godot ejecutado.
