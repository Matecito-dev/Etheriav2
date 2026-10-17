# Feature de economía y mercado

`market_feature_controller.tscn` monta el mercado, carga ofertas, ciudades destino y movimientos, y envía publicaciones, aceptaciones e intercambios. Las respuestas de lectura se aplican sólo al panel vigente; los errores de caravanas mantienen el mensaje dentro de su sección del modal.

Una mutación confirmada emite un aviso para que `app_root.gd` actualice el snapshot de ciudad y vuelva a abrir el mercado. Inventarios, costos, disponibilidad de ciudades y movimientos pertenecen a la API; el cliente no simula transacciones.
