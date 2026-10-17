# Feature de operaciones militares

`ui/operations_panel.tscn` presenta ataques, reconocimiento, espionaje y rallies. `operations_feature_controller.tscn` posee el ciclo de vida del panel y sus solicitudes/respuestas: carga destinos y ciudades del mismo mundo, consulta misiones/rallies, envía operaciones y actualiza el panel con las respuestas del servidor.

El controlador ignora respuestas tardías de paneles cerrados y muestra errores de API dentro del modal. Al completar un ataque, reconocimiento o espionaje emite el mensaje y la sección que debe restaurarse; `app_root.gd` refresca la ciudad desde `/play-initial` y reabre el panel para volver a mostrar el estado autoritativo. Las acciones de rally actualizan su lista sin reconstruir la escena.

La UI no decide resultados, permisos, objetivos válidos ni costos: el servidor conserva esas reglas. La prueba `navigation` cubre conexiones, payloads tipados de campamento y solicitudes de ataque, scout, espionaje y rally.

`battle_reports_feature_controller.tscn` administra informes y batallas activas, incluida la confirmación de lectura. Al marcar un informe, vuelve a cargar la lista desde la API para que los contadores y estados visibles no dependan de una mutación local.
