# Feature de misiones y tutorial

`quest_feature_controller.tscn` coordina `ui/progression_panel.tscn` (misiones, diarias y logros) y `ui/tutorial_panel.tscn` (pasos guardados del tutorial). La feature es dueña de las lecturas, reclamos y avances, comprueba que las respuestas correspondan al panel vigente y presenta errores dentro del modal.

Al reclamar una recompensa, el controlador emite el tipo de sección; la aplicación refresca el snapshot autoritativo de la ciudad y vuelve a abrir la sección seleccionada. La feature nunca aplica recompensas localmente: sólo refleja lo confirmado por la API.
