# Core del cliente Godot

Esta carpeta contiene los servicios transversales del cliente.

| Responsabilidad | Implementación actual |
| --- | --- |
| API y sesión HTTP | `core/network/api_client.gd` → autoload `EtheriaAPI` |
| Audio y preferencias | `core/autoload/audio_manager.gd` → autoload `EtheriaAudio` |
| Heráldica | `core/autoload/heraldry_renderer.gd` → autoload `EtheriaHeraldry` |
| Calidad gráfica | `core/autoload/graphics_settings.gd` → autoload `EtheriaGraphics` |
| Hora compartida | `core/autoload/world_time_manager.gd` → autoload `EtheriaWorldTime` |

Los nombres globales de los autoloads se mantienen estables. Sesión, estado de juego y navegación siguen coordinados por `EtheriaAPI` y `app/app_root.gd`; no se crean singletons duplicados mientras se extraen esas responsabilidades.
