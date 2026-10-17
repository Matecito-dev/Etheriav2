# Audio de ambiente — fuentes y licencias

Los siguientes sonidos están asignados al catálogo de audio de Etheria y se cargan desde `Assets/Resources/EtheriaAudio/ambience/`. Sus páginas fuente indican licencia CC0 1.0 Universal. Se registra la atribución para procedencia, aunque CC0 no la exige.

| Archivo local | Fuente | Autor | Uso |
| --- | --- | --- | --- |
| `rain-loop.mp3` | [Indoor raining loop (Freesound 527658)](https://freesound.org/people/Rvgerxini/sounds/527658/) | Rvgerxini | Lluvia ambiente en aldea y mapa |
| `gentle-wind.mp3` | [Looping Gentle Wind Ambience (Freesound 697217)](https://freesound.org/people/dhallcomposer/sounds/697217/) | dhallcomposer | Viento/nubosidad |
| `thunder-clap.mp3` | [Loud Thunder sounds (Freesound 620529)](https://freesound.org/people/Rvgerxini/sounds/620529/) | Rvgerxini | Golpe de trueno en tormenta |

Los MP3 que hay actualmente en la carpeta son versiones comprimidas pequeñas preexistentes, no masters WAV descargados para esta implementación. Antes de una publicación comercial con requisitos de calidad específicos, escuchar los archivos empaquetados, conservar la página de licencia junto al registro y reemplazarlos por el archivo original de mejor calidad si se desea.

El catálogo se edita en `Assets/Resources/EtheriaAudioLibrary.asset`; las escenas tienen `AudioSource` authored y usan el bus `Ambience` del sistema de audio existente. No se agregaron dependencias de audio ni se modificó el backend.
