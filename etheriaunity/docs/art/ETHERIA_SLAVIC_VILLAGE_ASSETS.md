# Slavic Medieval Village — integración de Etheria

## Fuente y uso

- Paquete: [Slavic Medieval Village Free – Modular Environment Kit](https://assetstore.unity.com/packages/3d/environments/fantasy/slavic-medieval-village-free-modular-environment-kit-167010)
- Publicador del paquete importado: EmaceArt.
- Licencia: Extension Asset bajo los [Unity Asset Store Terms](https://unity.com/legal/as-terms). Mantener el asset dentro de este proyecto y respetar las restricciones de redistribución de Unity; no copiar los modelos a repositorios públicos ni a otros proyectos sin revisar el derecho de uso aplicable.
- La ficha que se revisó anuncia el paquete como gratuito, 27.8 MB y compatible con URP. El tamaño instalado/build no equivale necesariamente al tamaño anunciado.

## Inventario usado

La carpeta fuente `Assets/EmaceArt/Slavic World Free/Prefabs/Town/` aporta tres variantes administrativas y cinco familias de casas. También existen piezas de la aldea como una torre (`Village/Building/Other`), un refugio de cría (`Village/AnimalBreeding`), un campo, un puesto con toldo, rocas, un pico y madera apilada. El instalador utiliza esos modelos originales donde dan una silueta/prop reconocible.

El instalador de Unity crea prefabs de presentación reutilizables en `Assets/_Etheria/Art/Buildings/SlavicVillage/Generated/<BUILDING>/<FACTION>/`. El catálogo asigna cinco pasos visuales por tipo. Las granjas reciben un campo; las minas y canteras, roca y pico; los aserraderos, madera apilada; los mercados, un puesto; y establos/torres usan sus modelos específicos. Los demás tipos reutilizan familias de casas o administración con tamaño, estandarte de facción y ventanas cálidas. Las 240 referencias no son 240 modelos fuente únicos.

El kit no contiene arquitectura funcional dedicada para la mina, la cantera, el cuartel, el almacén, el aserradero o la biblioteca. En esos tipos la casa/estructura administrativa sigue siendo la silueta principal y los accesorios solo comunican el rol; una siguiente fase puede sustituirlos por un edificio modular nuevo o un asset especializado con licencia compatible.

La identidad de juego no reside en el nombre ni en el prefab: cada `VillageBuildingSlot` retiene su clave, nivel, transform y callbacks. La escena usa una instancia de vista previa y la lógica de juego continúa resolviendo modelo por clave, facción y nivel en el catálogo.

## Cómo editar

1. Abrir `Assets/_Etheria/Art/Buildings/SlavicVillage/Generated/`.
2. Editar el prefab correspondiente desde Prefab Mode para personalizar su arquitectura, ventanas, banderín o accesorios.
3. Cambiar las referencias del catálogo conservando la entrada `buildingType`, el array de facción y los cinco elementos `visualTiers`.
4. Ejecutar **Etheria > Environment > Validate Slavic village catalog**. Evitar volver a regenerar un prefab existente si se quiere preservar su edición manual.

Los siguientes elementos son mejoras artísticas pendientes: piezas de producción minera/agrícola/industrial, iconografía/símbolos heráldicos dibujados en las banderas, y accesorios de función por tipo. Para hacerlos fieles hacen falta módulos/modelos del kit u otros assets con licencia documentada.
