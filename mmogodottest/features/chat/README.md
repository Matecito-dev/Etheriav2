# Feature de comunidad

`social_panel.tscn` presenta chat global/alianza/privado, correo, selección de ciudad destinataria y usuarios bloqueados. No calcula permisos ni persiste mensajes.

`social_feature_controller.tscn` monta el panel dentro de la capa modal activa y recibe el contexto de ciudad, mundo, jugador y reloj de `app_root.gd`. Esta feature es dueña de sus solicitudes API y de sus respuestas: conserva los IDs de panel en cada acción para ignorar respuestas atrasadas cuando el usuario ya cerró o reemplazó el modal.

El controlador usa `EtheriaAPI` para transporte/sesión y delega el formato de errores al coordinador de aplicación. El servidor sigue siendo la autoridad para enviar mensajes, leer correo y modificar bloqueos. El HUD sólo solicita abrir chat o correo; la feature representa esas pantallas y vuelve a emitir la navegación global mediante el coordinador.

La prueba `navigation` cubre apertura del panel, conexiones de señales y registro de solicitudes para cargar mensajes, enviar chat/correo, marcar correo leído y bloquear/desbloquear usuarios.
