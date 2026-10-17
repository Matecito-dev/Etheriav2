# Feature de alianzas

`ui/alliance_panel.tscn` presenta la alianza del mundo activo, miembros, roles, diplomacia, objetivos y estandarte. `alliance_feature_controller.tscn` monta esa UI, ejecuta sus solicitudes HTTP y valida que las respuestas pertenezcan al panel actual.

El controlador cubre creación/unión, perfil, salida/disolución, administración de miembros, transferencia de liderazgo, propuestas y ruptura de tratados y contribuciones a objetivos. Una mutación exitosa emite `mutation_completed`; `app_root.gd` refresca el snapshot de ciudad y reabre el panel para mostrar el estado autoritativo actualizado. Los errores se presentan dentro del panel y el formato común se delega al coordinador.

La feature no aplica permisos ni reglas de alianza localmente. El servidor es la autoridad para membresía, roles, diplomacia y costos. La prueba `navigation` valida que la UI emita hacia el controlador y que las solicitudes queden registradas con el mundo activo.
