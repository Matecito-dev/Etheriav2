# Etheria Godot: cielo y ciclo día/noche

## Integración

- Sky3D está incorporado en `addons/sky_3d`, fijado a la versión 2.1.0 del repositorio oficial. El complemento de editor está activado en `project.godot`.
- `EtheriaWorldTime` es el único reloj lógico. La API y las respuestas de la ciudad sincronizan la diferencia con el servidor; sin conexión, la hora visual usa UTC local como respaldo. La aldea y WorldMap crean un rig `WorldEnvironment` propio para cada viewport, pero ambos reciben la misma fecha y hora del autoload.
- La aldea usa el cielo, sol, luna, estrellas, nubes, iluminación de edificios, ventanas y farolas. WorldMap usa el mismo sol y la misma hora para iluminación, clima y sombras de nubes sobre el terreno. No se agregan nubes volumétricas que tapen las entidades del mapa.
- Amanecer y anochecer se suavizan entre las 05:30–07:00 y las 17:30–19:00 UTC. El rig usa ACES, exposición reducida, ambiente controlado y radiancia `QUALITY`, evitando pedir un cubemap de cielo en tiempo real por fotograma.

## Calidad gráfica

| Perfil | Aldea | WorldMap |
| --- | --- | --- |
| Baja / Web | Capa animada de cirros, sombras de nube ligeras en el suelo y ciclo completo; sin sombras direccionales | Nubes meteorológicas y sombra procedural ligera; sin sombras direccionales |
| Media | Cirros animados y luz completa | Sombras direccionales con alcance reducido y nubes meteorológicas |
| Alta | Cirros y cúmulos animados, sombras de mayor alcance | Sombras de mayor alcance, clima y sombras de nubes en terreno |

No se usa niebla volumétrica, porque no funciona en el renderizador Compatibility/Mobile de este proyecto. WorldMap conserva su niebla de distancia sencilla cuando el clima la solicita. Las sombras de nubes en el terreno se desplazan en el shader y no reconstruyen geometría.

## Probarlo en el editor

1. Abrir `features/village/authoring/village_authoring.tscn` desde el dock Etheria → Editor de aldeas.
2. En **Escena → Iluminación global**, usar Amanecer, Día, Atardecer o Noche para fijar una hora de preview. **Seguir el horario real** vuelve al reloj compartido.
3. Para recorrer el ciclo, elegir 60 min, 120 min o 24 h y activar **Probar ciclo día/noche acelerado**. El ciclo comienza a las 05:00. Desactivarlo restaura el preview fijo o el horario real.
4. El ciclo acelerado es una herramienta local de edición. El juego sigue el reloj sincronizado del mundo. El preview renderer usa una revisión incrementada para que una escena de autoría ya abierta regenere el cielo y los materiales nuevos.

## Por qué puede faltar un edificio en Play

El editor genera un catálogo de muestra de doce tipos para diseñar una composición; esa muestra no crea edificios en la cuenta. Play renderiza los edificios y niveles del snapshot real del servidor. `village_view.gd` ahora avisa en el Output si un tipo no llegó en el snapshot, si el modelo no pudo cargarse y se usó el respaldo, o si el diseño publicado lo marca como oculto. Se conserva esta separación para no inventar edificios ni niveles en la ciudad persistente.

## Assets y licencias

- **Sky3D** — Cory Petkovsek, J. Cuéllar y colaboradores; MIT. Fuente: [TokisanGames/Sky3D](https://github.com/TokisanGames/Sky3D). Versión incorporada: 2.1.0, commit `6e151bc3d941906643443b3751a1df545a08feda`. Se conservan `addons/sky_3d/LICENSE.txt` y las licencias de cada textura.
- **Milkyway.jpg** — “The Milky Way panorama”, ESO/S. Brunier, CC BY 4.0. `StarField.jpg` es una versión modificada para dejar visibles las estrellas más brillantes. Atribución: “The Milky Way panorama by ESO/S. Brunier, licensed under CC BY 4.0 and used in original and modified forms.” Fuente: [ESO image and credits](https://www.eso.org/public/images/eso0932a/), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
- **MoonMap.png** — GPoSM, MIT; su aviso está en `addons/sky_3d/assets/thirdparty/textures/moon/LICENSE.md`.

La atribución del cielo y las imágenes se muestra también al jugador desde **Ajustes**, con enlaces a las fuentes y licencias.

El cielo procedural de Godot es la alternativa futura si algún dispositivo no rinde con los cirros; no se incorporaron texturas no comerciales ni la nube volumétrica de raymarching.
