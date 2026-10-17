# Aldea

## Estado actual

- Vista jugable: features/village/village_view.tscn + village_view.gd.
- Autoría: authoring/village_authoring.tscn + authoring/village_authoring.gd.
- Composición y datos: data/village_scene_builder.gd, village_coordinates.gd y village_layout_codec.gd.
- Componentes: camera/village_camera.tscn, terrain/village_terrain.tscn, roads/village_roads.tscn, walls/village_walls.tscn, environment/village_environment.tscn (cielo e iluminación), environment/village_landscape.tscn (paisaje), buildings/village_building_renderer.tscn, decoration/village_decorations.tscn, lamps/village_lamps.tscn y npcs/village_npc_system.tscn. La muralla es opcional y está desactivada en el diseño inicial. Cinco patrullas usan modelos KayKit Adventurers riggeados y corren con `Running_A`; el guardia voxel articulado es respaldo.
- HUD jugable: ui/village_hud.tscn + ui/village_hud.gd; es una escena compartida que recibe snapshots de la aplicación y emite solicitudes de navegación, mientras `app_root.gd` conserva las acciones/API.
- Editor nativo: addons/etheria_village_editor/; editor web/nativo de diseño: authoring/.
- Arte 3D voxel: `features/buildings/voxel_asset_registry.gd` concentra modelos por tipo/etapa, decoración, farolas y murallas. La atribución y el manifiesto con SHA-256 están en `assets/3d/etheria-village-voxel/`.

El mismo constructor monta la aldea para Play y autoría. Cada componente visual recibe los datos del diseño, dimensiones y callbacks explícitos para muestrear el terreno o cargar modelos. `village_view.gd` coordina escenas, cámara, selección y herramientas; `VillageBuildingRenderer` se ocupa de los modelos de edificios reales y de planificación, las etapas visuales, etiquetas y colisionadores. La identidad y niveles reales de edificios vienen del snapshot de ciudad; la composición y los modelos de presentación vienen del diseño publicado. Para cambiar el arte, usa el catálogo del editor o modifica el mapa de presentación del `voxel_asset_registry.gd`; no cambies los tipos funcionales del servidor.

village_lighting.gd controla el ciclo horario, exposición, iluminación ambiental, ventanas y farolas. village_view.gd coordina el diseño, edificios, selección y herramientas de edición; los sistemas visuales especializados están en escenas propias.
