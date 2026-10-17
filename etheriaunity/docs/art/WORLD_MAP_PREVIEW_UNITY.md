# World Map Preview in Unity

The Editor window **Etheria → World Map → Preview in Scene View** loads a temporary, read-only view of the active world. It uses the same public APIs and EWC1 terrain decoder as the game client; it does not save scene changes, move entities, or publish world data.

## Quick start

1. Open the Unity project `etheriaunity` and sign in from `EtheriaBoot` once on this PC. The Editor reads the protected session cookie from `EtheriaSessionStore`; it never displays the cookie.
2. Choose **Etheria → World Map → Load my active world preview** to load the first world and owned city in the account, center on that city, and start the preview.
3. Or choose **Etheria → World Map → Preview in Scene View**, then use **Leer mundos de mi cuenta**, choose a world and owned city, and click **Cargar vista en Scene View**.
4. The preview opens `WorldMap.unity` additively if it is not already open. Terrain and entity markers appear in the Unity **Scene** view. The **Game** view is not used.
5. Adjust **Centro X/Y** and **Radio del viewport** to inspect another region. Lower the radius or choose a coarser LOD if the selected region contains too many chunks. Click **Limpiar** to remove the temporary preview objects.

Use the `VPS` button to switch from the local API (`http://127.0.0.1:4000`) to the production API. The selected base URL is remembered in Editor preferences.

## What is displayed

- EWC1 chunks for the selected rectangle, decoded and rendered with the materials assigned to the `WorldMapChunkStreamer` in `WorldMap.unity`.
- Public cities returned for the selected world and rectangle, including bot-owned cities. Nearby cities use a town-hall model from the village building catalog when available; the rest use colored city proxies to keep dense views responsive.
- Active barbarian camps, using the existing tent and barbarian assets for nearby camps and proxies for the rest.
- Sector clusters when the API switches a dense rectangle to its overview response.
- Terrain-height placement and labels for cities/camps. The server remains authoritative for coordinates.

The current viewport response intentionally does not identify whether a city belongs to a bot. The preview therefore shows every city at its server-provided position, but labels it by city name and race rather than claiming it is human- or bot-owned. Camps are a separate entity type and are labeled as barbarian camps.

## Limits and safety

- At most 64 terrain chunks are fetched per preview. The editor requests no more than three chunks concurrently and integrates one terrain mesh per Editor update.
- Detailed models are capped to the nearest 56 cities and 32 camps; farther entities are lightweight proxies. Labels are capped to 450 to avoid overwhelming Scene View.
- The viewport endpoint can return sector clusters instead of individual cities/camps in dense regions. Reduce the radius or inspect a neighboring center to see individual entities.
- Temporary preview objects use `DontSaveInEditor` / `DontSaveInBuild`. **Clear** or close the Editor window to discard them. They are not included in builds.
- This is a visualization tool, not the World Designer: editing or saving the active world is not available here.

