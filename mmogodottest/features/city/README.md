# Acciones de ciudad

`city_actions_feature_controller.tscn` posee las mutaciones de ciudad que se inician desde los paneles de aldea: mejorar o construir edificios, entrenar unidades, investigar y cancelar colas. Valida los datos locales mínimos, envía cada operación por `EtheriaAPI`, interpreta errores y pide a AppRoot que recargue el snapshot autoritativo después de una respuesta exitosa.

La API conserva reglas, permisos, costes, colas y PostgreSQL. El controlador no modifica el snapshot ni escribe datos directamente; AppRoot coordina el refresco compartido y reabre el panel correspondiente cuando hace falta.
