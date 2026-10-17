# Ambiente compartido

`sky/etheria_sky.tscn` es una escena autónoma de preview que usa el mismo `EtheriaWorldTime` y el rig Sky3D del juego. Se puede instanciar una sola vez dentro de un viewport; no agregues otra copia si la escena anfitriona ya crea su propio `WorldEnvironment`.

La aldea y WorldMap actuales crean un rig local por viewport y comparten el mismo reloj autoload. La escena de preview todavía no reemplaza esos rigs.
