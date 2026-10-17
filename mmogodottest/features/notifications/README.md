# Feature de notificaciones e informes

`ui/alerts_panel.tscn` reúne notificaciones, informes, alertas bárbaras y presión de invierno. `alerts_feature_controller.tscn` monta el panel, carga cada vista desde su endpoint, marca elementos como leídos y vuelve a solicitar la pestaña activa después de una confirmación del servidor.

Las solicitudes llevan el ID de la instancia del panel. Las respuestas de una ventana cerrada o reemplazada se ignoran; los fallos se muestran en el modal con el formateador común de la aplicación. Las alertas no alteran el estado estratégico y el servidor conserva la autoridad de lectura y de datos de temporada.
