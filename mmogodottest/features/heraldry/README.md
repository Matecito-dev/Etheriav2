# Heráldica

La feature de heráldica contiene el editor de emblema del jugador, sus vistas previas de escudo y bandera, y el guardado autenticado de la configuración. El controlador consume y actualiza datos mediante `EtheriaAPI`; el servidor conserva la cuenta y la configuración persistente. El renderer compartido sigue en `EtheriaHeraldry` para que perfil, alianza, ciudad y WorldMap puedan dibujar la misma identidad.

La interfaz se encuentra en `ui/player_heraldry_panel.tscn`; su escena de laboratorio puede abrirse desde los ajustes del juego sin ejecutar reglas del servidor.
