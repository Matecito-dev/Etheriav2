# Catálogo de assets para el HUD de Etheria

## Qué quedó disponible

La biblioteca de repositorios está fuera del proyecto Godot, en:

`C:\Users\nexte\OneDrive\Escritorio\programacion\etheria\asset-library\source-packs\`

Las colecciones fuente se conservan allí para inspeccionarlas o borrar más adelante. No se importan al APK. Ese directorio está excluido por `.gitignore` del repo web, así que las descargas completas quedan locales en esta PC.

| Repositorio | Estado local | Licencia y utilidad |
| --- | --- | --- |
| `Tiddybub/2d-assets` | Ya estaba clonado completo; commit `e0cbe0d9` | Colección CC0, incluida la fuente de los paquetes Kenney actuales. |
| `shorepine/kenney` | Ya estaba clonado completo; commit `3694c687` | Colección Kenney CC0 para buscar más paneles, iconos y recursos. |
| `game-icons/icons` | Ya estaba clonado completo; commit `82d9488` | Miles de SVG; CC BY 3.0 o CC0 según icono y autor. Etheria ya tiene una selección con créditos. |
| `Azgaar/Armoria` | Ya estaba clonado; commit `3904829` | Código MIT; los símbolos gráficos tienen licencias distintas. No copiar cargas no comerciales al HUD. |
| `NDISCOVER/Cinzel` | Descargado completo; commit `dd59849` | Cinzel bajo SIL OFL 1.1. Se usa la versión Regular en el nombre de ciudad. |
| `thruthesky/gohud` | Descargado completo; commit `5c6da51` | MIT. Se aprovecharon iconos SVG; el complemento no está instalado ni activado. |
| `Spyridon-Pikoulas/godot-pixel-ui-fantasy-free` | Descargado completo; commit `1b321ac` | CC BY 4.0. Tema, sprites 9-slice, slots e iconos pixel-art para comparar visualmente. |
| `series-ai/jam-ready-assets` | Clonado completo; commit `f3d2dacb7` | 338 packs, 133.943 rutas y 366 documentos de licencias/créditos. Los 124.321 objetos LFS están hidratados (aprox. 3,14 GiB). `foozle-lucifer-rpg-ui` (423 archivos, CC0) está copiado al catálogo visual. |

Las atribuciones de los recursos que sí se usan en el juego están en [`assets/ui/etheria/ATTRIBUTION.md`](../assets/ui/etheria/ATTRIBUTION.md). La licencia MIT de los iconos GoHUD se conserva en `assets/ui/etheria/icons/gohud/LICENSE`; el texto OFL de Cinzel queda junto a la fuente.

## Integración activa en el HUD

- Cinzel se aplica al nombre de la ciudad; los recursos, tasas y textos funcionales conservan la fuente de lectura actual.
- El set de iconos GoHUD sustituye los iconos de oro, aldea, mapa, alianza, correo, Más, chat, investigación y entrenamiento. Se mantiene el estandarte heráldico generado por jugador.
- Los paneles mantienen su estilo actual. Los marcos Kenney son bordes pixelados blancos y Pixel UI Fantasy es pixel-art; se dejan en la galería para comparar antes de asignarlos a todo el HUD.
- Los assets de prueba están bajo `dev/ui_asset_catalog_sources/`. Los presets de exportación excluyen `dev/*`, así que ese catálogo no añade sprites de muestra al APK.

## Ver los recursos desde Godot

Abrí [`dev/ui_asset_catalog.tscn`](../dev/ui_asset_catalog.tscn). El catálogo lista los sprites de cada fuente, deja filtrar por nombre y permite copiar la ruta `res://` del asset seleccionado. También muestra un ejemplo de Cinzel. La escena usa un script `@tool`; no instala plugins ni modifica la lógica de partida.

Para asignar un asset del proyecto en el HUD, abrí `assets/layout/etheria_hud_skin.tres` en el Inspector y cambiá el campo exportado correspondiente. Los assets en `dev/ui_asset_catalog_sources/` son solo de comparación: antes de usarlos en el HUD distribuido, copiá el elegido bajo `assets/ui/etheria/` y conservá su licencia. Las rutas de `dev/` no deben quedar referenciadas por recursos que necesite la versión publicada.

## Fuentes primarias y licencias

- [Kenney Fantasy UI Borders](https://kenney.nl/assets/fantasy-ui-borders) y [Kenney UI Pack RPG Expansion](https://kenney.nl/assets/ui-pack-rpg-expansion): CC0.
- [GoHUD](https://github.com/thruthesky/gohud): licencia MIT; solo se usan SVG seleccionados.
- [Pixel UI Fantasy Free](https://github.com/Spyridon-Pikoulas/godot-pixel-ui-fantasy-free): CC BY 4.0. Crédito requerido: `Pixel UI Fantasy Free by heyheythere - https://heyheythere.itch.io/pixel-ui-fantasy-free - CC BY 4.0`.
- [Cinzel](https://github.com/NDISCOVER/Cinzel): SIL Open Font License 1.1.
- [Jam Ready Assets](https://github.com/series-ai/jam-ready-assets): licencia verificada por pack; el paquete Lucifer RPG UI trae su propio aviso CC0.
- [Game Icons](https://github.com/game-icons/icons): la licencia y autoría se verifican icono por icono.
