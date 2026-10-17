# Laboratorios de desarrollo

Ejecuta estas escenas con **F6 / Ejecutar escena actual**. No inicializan sesión ni llaman a la API.

- `scene_lab.tscn`: catálogo local de modelos 3D, vista orbital y pruebas de hora/iluminación.
- `lighting_lab.tscn`: Ayuntamiento de prueba sobre el cielo compartido; botones y teclas 1/2/3 cambian día, atardecer y noche, y permite volver a la hora del servidor.
- `performance_lab.tscn`: compara 250, 1.000 y 5.000 instancias de malla y muestra FPS, objetos, primitivas y memoria gráfica reportados por Godot.
- `village_hud_lab.tscn`: vista aislada del mismo HUD usado por el juego; permite ajustar el layout horizontal/compacto sin iniciar sesión ni llamar a la API.
- `river_test.tscn`: terreno, cauce y lago reproducibles; usa el constructor real `world_map_chunk_builder.gd` y el material animado que utiliza WorldMap. `[ / ]` ajustan el ancho, `L` alterna el lago y `R` regenera la muestra.
- Para autoría de aldea usa la herramienta Etheria → Editor de aldeas, que abre `features/village/authoring/village_authoring.tscn`.
- `features/buildings/town_hall/town_hall.tscn` permite revisar variantes del Ayuntamiento; `shared/environment/sky/etheria_sky.tscn` y `scene_lab.tscn` prueban iluminación y ciclo horario.

El laboratorio descubre modelos `.glb` y `.gltf` incluidos en `assets/3d/`; no accede al filesystem externo ni altera el catálogo original.
