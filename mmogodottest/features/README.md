# Features

Cada sistema jugable mantiene juntas sus escenas, lógica y recursos propios cuando se migre. El servidor Hono/PostgreSQL sigue siendo la fuente autoritativa; estas escenas sólo presentan e interactúan con los datos recibidos.

- `village/`: aldea, autoría, datos, terreno, caminos y capas de composición.
- `worldmap/`: terreno por chunks, entidades, clima y cámara estratégica.
- `buildings/`: contenedor visual común integrado y laboratorio del Ayuntamiento.
- `units/`, `combat/`, `economy/`, `research/`, `alliance/`, `chat/`, `profile/`, `quests/` y `notifications/`: panels agrupados por feature.

La migración es por feature y conserva rutas de compatibilidad mientras existan referencias desde la aplicación o los complementos.
