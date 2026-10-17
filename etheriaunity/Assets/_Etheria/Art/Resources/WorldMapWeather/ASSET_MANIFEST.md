# World Map weather assets

- `KayKitMedievalHex/cloud_big.gltf` and `cloud_small.gltf`, plus each GLTF's `.bin` geometry and `hexagons_medieval.png` texture, are the original KayKit Medieval Hex models already used by the Etheria web World Map weather renderer.
- License: CC0 1.0 Universal. Creator: Kay Lousberg. Source revision and full license are recorded in `KayKitMedievalHex/ATTRIBUTION.md`, `SOURCE_README.md`, and `LICENSE.txt`.
- Unity imports the models through the pinned `com.unity.cloud.gltfast` package and resolves them under `Resources/WorldMapWeather/KayKitMedievalHex/` for the active World Map scene.
- Cloud placements are seeded per world/terrain seed/weather region. Their transforms move through world coordinates with the sampled wind; precipitation uses world-space particle simulation. These effects are presentation only.
