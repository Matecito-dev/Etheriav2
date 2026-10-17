# Feature de mundo estratégico y eventos

`world_events_feature_controller.tscn` administra el panel de eventos actuales y La Maravilla, incluidas sus lecturas y el envío de ataques desde la ciudad activa. La aplicación sincroniza el snapshot de ciudad y vuelve a abrir la sección de La Maravilla después de que la API acepta el ataque.

`barbarian_camp_feature_controller.tscn` presenta un campamento seleccionado en el WorldMap, consulta sus defensas y envía ataques o reconocimiento. El coordinador sincroniza la ciudad tras una acción aceptada y vuelve a abrir el campamento después de que el servidor confirma un reconocimiento.

El resultado estratégico, las reglas de alianza y la elegibilidad de unidades son responsabilidad del servidor. Esta feature sólo presenta el estado y envía órdenes confirmadas por el usuario.

## Representación voxel del WorldMap

El WorldMap usa el mismo formato EWM3, semilla, dimensiones, alturas, biomas, ríos, lagos, ciudades y coordenadas estratégicas. terrain/world_map_chunk_builder.gd convierte cada celda de altura en una meseta cuadrada con caras laterales expuestas; cuantiza las alturas en pasos de dos niveles EWM3 (24 unidades del mundo). Los chunks conservan la cola de generación fuera del hilo principal y los mismos pasos LOD 1/2/4; como todos los chunks usan el mismo paso activo, sus bordes encajan sin alterar posiciones.

El material conserva la paleta de biomas, texturas y sombras de nubes, con una línea de junta fina para acentuar cada bloque. Ríos y lagos siguen animados y se apoyan sobre la altura cuantizada. Ciudades, campamentos, movimientos y POI siguen siendo entidades 3D independientes: el cambio afecta a su suelo y vegetación, no a sus coordenadas ni a las reglas del mundo. Los árboles, arbustos y rocas ahora seleccionan variantes voxel del pack Dhil ya incluido y atribuido en assets/3d/etheria-village-voxel/ASSET_MANIFEST.json; el viento y el límite de instancias por calidad se conservan.