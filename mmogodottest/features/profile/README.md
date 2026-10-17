# Feature de perfil y rankings

`profile_feature_controller.tscn` administra rankings por categoría y la lectura de perfiles públicos. El controlador recibe mundo/ciudad activos, consulta el ranking general y la posición del jugador, permite navegar desde una fila al perfil y monta ambos paneles en el overlay compartido.

Las respuestas se aplican únicamente al panel vigente; cambiar de ranking a perfil invalida la pantalla anterior. La API decide la clasificación y qué información de perfil es pública. El cliente no presenta recursos privados ni resultados tácticos desde esta vista.
