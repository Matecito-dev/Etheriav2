# World Map entity models

| Model | Use in Unity | Source | License |
|---|---|---|---|
| `KayKitAdventurers/Knight.glb` | Moving army marker at close zoom; plays the imported `Walking_A` loop | KayKit Adventurers, by Kay Lousberg | CC0 1.0 |
| `KayKitAdventurers/Barbarian.glb` | Barbarian camp guard at close zoom; plays the imported `Idle` loop | KayKit Adventurers, by Kay Lousberg | CC0 1.0 |
| `KayKitMedievalHex/tent.gltf` | Barbarian camp marker at close zoom | KayKit Medieval Hexagon Pack, by Kay Lousberg | CC0 1.0 |
| `BarbarianCampCluster.prefab` | Aggregate marker composed of three tents, a ruined structure, and a guard | Etheria prefab assembled in Unity from the two KayKit packs above | CC0 1.0 source assets |

Unity's World Map uses the `WORLD_MAP_CASTLE` entry in `Assets/_Etheria/Art/Catalogs/VillageBuildingCatalog.asset`, with KayKit Medieval Hex castle variants by race (orc uses yellow). City castles remain visible at a smaller on-screen size than before; only very distant markers fall back to the lightweight proxy.

Nearby individual camps use the KayKit tent and barbarian. A cluster uses the editable `BarbarianCampCluster.prefab`, composed from the KayKit tent, neutral ruined building, and barbarian. At overview zoom the client combines nearby server clusters and any overlapping representative camp into a larger visual aggregate; it does not alter or publish entity positions. Original source packs remain untouched; licenses and attribution notes are preserved beside these runtime copies.

Imported character clips use glTFast's Legacy Animation import because the Mecanim import path has no runtime controller assigned for these source models. Imported models are used only when their projected screen size is large enough to inspect. The renderer caps detailed markers and pools instances; distant cities and camps continue to use the existing batched 3D proxy mesh and cluster markers.
