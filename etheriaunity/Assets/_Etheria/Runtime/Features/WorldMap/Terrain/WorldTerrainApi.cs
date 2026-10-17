using System;
using System.Collections.Generic;
using Etheria.Runtime.Models;
using Etheria.Runtime.Networking;
using UnityEngine;

namespace Etheria.Runtime.Features.WorldMap.Terrain
{
    /// <summary>Reads the current public terrain manifest and binary EWC1 chunks.</summary>
    public sealed class WorldTerrainApi : MonoBehaviour
    {
        [SerializeField] private EtheriaApiClient api;

        private void Awake()
        {
            if (api == null) api = GetComponent<EtheriaApiClient>();
        }

        public void Configure(EtheriaApiClient client)
        {
            api = client;
        }

        public void LoadManifest(string worldId, Action<WorldTerrainManifestDto, string> completed)
        {
            if (api == null)
            {
                completed?.Invoke(null, "No está configurado EtheriaApiClient.");
                return;
            }
            if (string.IsNullOrWhiteSpace(worldId))
            {
                completed?.Invoke(null, "Falta el identificador del mundo.");
                return;
            }

            var path = "/world/terrain/manifest?worldId=" + Uri.EscapeDataString(worldId);
            api.Get(path, response =>
            {
                if (response == null || !response.IsSuccess)
                {
                    completed?.Invoke(null, DescribeError(response));
                    return;
                }

                WorldTerrainManifestDto manifest;
                try { manifest = JsonUtility.FromJson<WorldTerrainManifestDto>(response.Body); }
                catch (Exception exception)
                {
                    completed?.Invoke(null, "No se pudo leer el manifiesto EWC1: " + exception.Message);
                    return;
                }

                var validationError = ValidateManifest(manifest, worldId);
                completed?.Invoke(validationError.Length == 0 ? manifest : null, validationError);
            });
        }

        public void LoadChunk(WorldTerrainManifestDto manifest, int chunkX, int chunkY, int lod,
            Action<TerrainChunkData, string> completed)
        {
            if (api == null)
            {
                completed?.Invoke(null, "No está configurado EtheriaApiClient.");
                return;
            }
            var manifestError = ValidateManifest(manifest, manifest != null ? manifest.worldId : "");
            if (manifestError.Length > 0)
            {
                completed?.Invoke(null, manifestError);
                return;
            }
            if (chunkX < 0 || chunkY < 0 || chunkX >= manifest.chunkCols || chunkY >= manifest.chunkRows)
            {
                completed?.Invoke(null, "El chunk solicitado está fuera de los límites del manifiesto.");
                return;
            }
            if (manifest.supportedLodSteps == null || Array.IndexOf(manifest.supportedLodSteps, lod) < 0)
            {
                completed?.Invoke(null, "El nivel LOD no está anunciado por el manifiesto.");
                return;
            }

            var path = "/world/terrain/chunks/" + chunkX + "/" + chunkY +
                       "?worldId=" + Uri.EscapeDataString(manifest.worldId) +
                       "&lod=" + lod + "&version=" + Uri.EscapeDataString(manifest.terrainVersion);
            api.GetBytes(path, response =>
            {
                if (response == null || !response.IsSuccess)
                {
                    completed?.Invoke(null, DescribeError(response));
                    return;
                }
                if (!Ewc1Decoder.TryDecode(response.Bytes, manifest.terrainVersion, manifest.chunkCells,
                        out var data, out var decodeError))
                {
                    completed?.Invoke(null, decodeError);
                    return;
                }
                if (data.ChunkX != chunkX || data.ChunkY != chunkY || data.GlobalColumns != manifest.cols ||
                    data.GlobalRows != manifest.rows || data.WorldWidth != manifest.width || data.WorldHeight != manifest.height ||
                    data.Seed != manifest.seed || data.LodStep != lod)
                {
                    completed?.Invoke(null, "El chunk EWC1 no corresponde al manifiesto o a la solicitud actual.");
                    return;
                }
                completed?.Invoke(data, "");
            });
        }

        public void LoadVisualManifest(string worldId, Action<WorldVisualTerrainManifestDto, string> completed)
        {
            if (api == null) { completed?.Invoke(null, "No está configurado EtheriaApiClient."); return; }
            if (string.IsNullOrWhiteSpace(worldId)) { completed?.Invoke(null, "Falta el identificador del mundo."); return; }
            var path = "/world/visual-terrain/manifest?worldId=" + Uri.EscapeDataString(worldId);
            api.Get(path, response =>
            {
                if (response == null || !response.IsSuccess) { completed?.Invoke(null, DescribeError(response)); return; }
                WorldVisualTerrainManifestDto manifest;
                try { manifest = JsonUtility.FromJson<WorldVisualTerrainManifestDto>(response.Body); }
                catch (Exception exception) { completed?.Invoke(null, "No se pudo leer el manifiesto visual EWH1: " + exception.Message); return; }
                var validation = ValidateVisualManifest(manifest, worldId);
                completed?.Invoke(validation.Length == 0 ? manifest : null, validation);
            });
        }

        public void LoadVisualChunk(WorldVisualTerrainManifestDto manifest, int chunkX, int chunkY, int lod,
            Action<WorldVisualHeightmapChunkData, string> completed)
        {
            var validation = ValidateVisualManifest(manifest, manifest != null ? manifest.worldId : "");
            if (validation.Length > 0) { completed?.Invoke(null, validation); return; }
            if (chunkX < 0 || chunkY < 0 || chunkX >= manifest.chunkCols || chunkY >= manifest.chunkRows)
            { completed?.Invoke(null, "El chunk visual está fuera de los límites del manifiesto."); return; }
            if (manifest.supportedLodSteps == null || Array.IndexOf(manifest.supportedLodSteps, lod) < 0)
            { completed?.Invoke(null, "El nivel LOD visual no está anunciado por el manifiesto."); return; }
            var path = "/world/visual-terrain/chunks/" + chunkX + "/" + chunkY +
                       "?worldId=" + Uri.EscapeDataString(manifest.worldId) + "&lod=" + lod + "&version=" + Uri.EscapeDataString(manifest.version);
            api.GetBytes(path, response =>
            {
                if (response == null || !response.IsSuccess) { completed?.Invoke(null, DescribeError(response)); return; }
                if (!Ewh1Decoder.TryDecode(response.Bytes, out var chunk, out var error)) { completed?.Invoke(null, error); return; }
                if (chunk.ChunkX != chunkX || chunk.ChunkY != chunkY || chunk.GlobalColumns != manifest.cols ||
                    chunk.GlobalRows != manifest.rows || chunk.WorldWidth != manifest.width || chunk.WorldHeight != manifest.height || chunk.LodStep != lod)
                { completed?.Invoke(null, "El chunk EWH1 no corresponde al manifiesto o a la solicitud."); return; }
                completed?.Invoke(chunk, "");
            });
        }

        public static string ValidateVisualManifest(WorldVisualTerrainManifestDto manifest, string requestedWorldId)
        {
            if (manifest == null) return "No hay un heightmap visual publicado.";
            if (manifest.format != "EWH1" || manifest.formatVersion != 1) return "El formato visual no es compatible con EWH1 v1.";
            if (string.IsNullOrWhiteSpace(manifest.worldId) || manifest.worldId != requestedWorldId) return "El heightmap visual pertenece a otro mundo.";
            if (manifest.cols != 2049 || manifest.rows != 2049 || manifest.width < 1 || manifest.height < 1)
                return "El manifiesto visual debe tener 2049 × 2049 muestras y escala positiva.";
            if (manifest.chunkCells != 64 || manifest.chunkCols != (int)Math.Ceiling((manifest.cols - 1) / 64.0) ||
                manifest.chunkRows != (int)Math.Ceiling((manifest.rows - 1) / 64.0))
                return "La división de chunks visuales no coincide con el manifiesto.";
            if (manifest.revision < 1 || string.IsNullOrWhiteSpace(manifest.version) || string.IsNullOrWhiteSpace(manifest.contentHash))
                return "El manifiesto visual no tiene una revisión o hash válido.";
            if (manifest.supportedLodSteps == null || manifest.supportedLodSteps.Length == 0) return "El manifiesto visual no anuncia niveles LOD.";
            foreach (var step in manifest.supportedLodSteps) if (step != 1 && step != 2 && step != 4) return "El manifiesto visual anuncia un LOD desconocido.";
            return "";
        }

        public static string ValidateManifest(WorldTerrainManifestDto manifest, string requestedWorldId)
        {
            if (manifest == null) return "El terreno de este mundo no está disponible.";
            if (manifest.format != "EWC1" || manifest.formatVersion != 1) return "El formato del terreno no es compatible con EWC1 v1.";
            if (string.IsNullOrWhiteSpace(manifest.worldId) || manifest.worldId != requestedWorldId) return "El manifiesto pertenece a otro mundo.";
            if (string.IsNullOrWhiteSpace(manifest.terrainVersion)) return "El manifiesto no trae una revisión de terreno.";
            if (manifest.cols < 2 || manifest.rows < 2 || (long)manifest.cols * manifest.rows > Ewc1Decoder.MaxWorldCells)
                return "Las dimensiones del terreno son inválidas.";
            if (manifest.width < 1 || manifest.height < 1 || manifest.chunkCells < 1 || manifest.chunkCells > 512)
                return "La escala o el tamaño de chunk del manifiesto es inválido.";
            var expectedChunkColumns = (manifest.cols - 1 + manifest.chunkCells - 1) / manifest.chunkCells;
            var expectedChunkRows = (manifest.rows - 1 + manifest.chunkCells - 1) / manifest.chunkCells;
            if (manifest.chunkCols != expectedChunkColumns || manifest.chunkRows != expectedChunkRows)
                return "Las dimensiones regionales del manifiesto no coinciden con la grilla.";
            if (manifest.layers == null || manifest.layers.Length != Ewc1Decoder.LayerCount ||
                !HasLayers(manifest.layers)) return "El manifiesto no contiene las cinco capas EWC1 esperadas.";
            if (manifest.supportedLodSteps == null || manifest.supportedLodSteps.Length == 0)
                return "El manifiesto no anuncia niveles LOD.";
            foreach (var step in manifest.supportedLodSteps)
                if (step != 1 && step != 2 && step != 4) return "El manifiesto anuncia un LOD desconocido.";
            return "";
        }

        private static bool HasLayers(IReadOnlyList<string> layers)
        {
            return layers[0] == "biome" && layers[1] == "height" && layers[2] == "riverFlow" &&
                   layers[3] == "lakeMask" && layers[4] == "moisture";
        }

        private static string DescribeError(ApiResponse response)
        {
            return "No se pudo cargar el terreno. Volvé a intentarlo.";
        }

        [Serializable] private sealed class TerrainApiError { public string error; public string code; public string terrainVersion; }
    }
}
