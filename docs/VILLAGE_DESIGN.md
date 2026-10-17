# Aldea compartida y editor 3D

## Fuente de verdad

`VillageLayout` con ID `global` guarda el diseño visual que comparten todas las razas. Su JSON contiene terreno, caminos, plaza, muralla, posiciones, decoración, luces y selección de modelos. `VillageLayoutRevision` conserva cada publicación; restaurar una revisión crea una nueva revisión en vez de borrar el historial. `VillageAsset` registra assets publicados con ID derivado de contenido, URL, checksum, licencia, dependencias y razas que los usan. `VillagePrefab` guarda conjuntos de decoración reutilizables.

Los edificios jugables siguen perteneciendo a cada ciudad en el modelo de juego. `/play` combina sus edificios y niveles actuales con el diseño global. Una selección de modelo puede ser común o tener variantes por raza y nivel. Si no hay variante específica, se usa la selección común; los edificios orcos conservan el tratamiento amarillo.

La ruta pública `GET /api/editor/layout` sirve el diseño a `/play`. El editor usa las operaciones administrativas `GET /api/editor/layout?history=1`, `POST /api/editor/layout` y `POST /api/editor/layout?restore=<revision-id>`. `GET /api/village-assets` lee el manifiesto público. `GET`, `POST` y `DELETE /api/editor/prefabs` administran prefabs. Las mutaciones administrativas requieren `X-Admin-Secret` igual a `ADMIN_SECRET`.

## Migración y configuración

La migración PostgreSQL es `packages/database/prisma/migrations/20261008000000_village_design/migration.sql`. Antes del primer uso en un entorno nuevo:

```powershell
$env:DATABASE_URL = "postgresql://..."
$env:DIRECT_URL = "postgresql://..."
pnpm --filter @etheria/database db:generate
pnpm --filter @etheria/database db:migrate:deploy
```

La primera lectura de `/api/editor/layout` importa `apps/web/src/data/village-layout.json` como revisión 0 si la tabla todavía no tiene el diseño global. Las lecturas locales sin `DATABASE_URL` usan ese JSON solo como vista de desarrollo; publicar requiere PostgreSQL.

Para publicar modelos elegidos desde `Pack local`, configura `BLOB_READ_WRITE_TOKEN` con permisos de lectura y escritura del store Vercel Blob. Las selecciones que ya están en `/assets/village/` se verifican y registran sin copiarlas. Los modelos de pack se optimizan con `@gltf-transform/cli` fijado a `4.5.1`, se validan, y el GLB junto con su registro de licencia se carga con un ID de contenido basado en SHA-256. Las URLs físicas de Blob reciben un sufijo aleatorio por intento para que una publicación fallida nunca borre el archivo subido por otra publicación concurrente. Las texturas y buffers locales referenciados por GLTF se recopilan antes de la conversión; se rechazan dependencias remotas.

Los packs fuente siguen en `asset-library/source-packs/` y no se borran al publicar. Solo se aceptan los packs cuya licencia está verificada en `apps/web/src/lib/villageAssetPromotion.ts`. KayKit Environments se conserva localmente, pero no se promueve hasta revisar su licencia concreta. Las fuentes y atribuciones están en [ASSET_SOURCES.md](ASSET_SOURCES.md) y `asset-library/README.md`.

## Uso del editor `/dev/3d-assets`

- **Edificios:** seleccionar uno o varios con Shift, mover con W, girar con E, escalar con R. Las flechas nudgen, Shift + flechas aumenta el paso; `Ctrl+D` duplica una vista de planificación. Los edificios reales no cambian de nivel ni de posición en el estado de la partida.
- **Modelos:** buscar por nombre o colección, elegir la raza que se está previsualizando y asignar un modelo para su etapa visual. «Aplicar a todos» crea esa variante para el tipo seleccionado. El catálogo de packs fuente existe solo en desarrollo.
- **Caminos:** dibujar puntos, cambiar superficie/ancho y mover puntos. Los caminos guardados viven en coordenadas del terreno; mover el ayuntamiento no los arrastra. «Conservar al regenerar» bloquea un camino generado.
- **Decoración y luces:** colocar objetos o farolas, multiseleccionar, mover, girar, escalar, borrar con Delete y duplicar con `Ctrl+D`. El ajuste inteligente acerca objetos a caminos, edificios y decoración; también puede usarse la cuadrícula. Los objetos generados eliminados guardan un tombstone para que no reaparezcan.
- **Prefabs:** guardar la selección actual con un nombre. Elegir un prefab activa la colocación; clic en el terreno lo coloca completo. El botón × elimina el prefab del servidor.
- **Terreno, muralla y capas:** editar altura/material con pincel, configurar entrada y separación de la muralla y ocultar temporalmente edificios, caminos, decoración, terreno o luces.
- **Vista previa:** probar día, noche y hora personalizada; cambiar luces, sombras y escala de caminantes.
- **Guardar:** el borrador local queda en `localStorage`. «Publicar aldea» manda la revisión esperada en `If-Match`. Si otra persona publicó antes, el servidor responde 409 y devuelve la revisión actual; el borrador se conserva para cargar la revisión nueva y volver a aplicar cambios.

## Generación y terreno

La composición común usa los doce tipos de `STARTER_BUILDING_LAYOUT` en el mismo orden para todas las razas. Edificios adicionales se agregan después de esas posiciones compartidas. Los IDs de nodos de camino se basan en los tipos y casillas comunes, no en IDs privados de ciudad. La red principal conecta entrada y ayuntamiento; rutas secundarias conectan plaza y edificios, y el enrutador A* evita huellas de edificios. Los caminos y decoración bloqueados sobreviven a una regeneración; los IDs estables evitan duplicar un tramo bloqueado.

La adaptación visual bajo edificios y caminos es un campo derivado en `VillageThreeScene`. Su cache no escribe en `terrain.heights`, que sigue siendo la altura authored de 33 × 33 muestras. Por eso se puede suavizar una fundación o una calle sin modificar las alturas que dibujó el usuario.

## Revisión operativa

La UI del editor inspecciona el modelo elegido en la propia escena antes de publicar. El servidor comprueba coordenadas, IDs, anchos, dependencias locales, licencia, URLs permitidas y red principal. Las escrituras a PostgreSQL comprueban la revisión actual y crean el diseño, el historial y las entradas del manifiesto dentro de una única transacción.

La migración debe aplicarse en cada entorno con PostgreSQL antes de publicar. El token de Vercel Blob solo se necesita cuando se promocionan modelos del catálogo local; ambos secretos se configuran en el entorno de despliegue y nunca se guardan en el JSON del diseño.
