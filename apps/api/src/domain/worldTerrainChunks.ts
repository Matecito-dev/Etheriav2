import { gzipSync } from "node:zlib";
import type { TerrainCache } from "./worldTerrainBuilder.js";
import { WORLD_MAP_CHUNK_CELLS } from "./worldMapSpatial.js";

const HEADER_BYTES = 52;
const MAX_LOD = 4;

export function parseWorldTerrainLod(value: string | undefined): 1 | 2 | 4 | null {
  if (value === undefined) return 1;
  const lod = Number(value);
  return lod === 1 || lod === 2 || lod === 4 ? lod : null;
}

export function createWorldTerrainManifest(terrain: TerrainCache, worldId: string) {
  const chunkCols = Math.ceil((terrain.cols - 1) / WORLD_MAP_CHUNK_CELLS);
  const chunkRows = Math.ceil((terrain.rows - 1) / WORLD_MAP_CHUNK_CELLS);
  return {
    format: "EWC1",
    formatVersion: 1,
    worldId,
    terrainVersion: terrain.version,
    generator: "WorldTerrainV3",
    generatorVersion: terrain.version.split(":")[0] || "v3",
    preset: terrain.preset,
    seed: terrain.seed,
    cols: terrain.cols,
    rows: terrain.rows,
    width: terrain.width,
    height: terrain.height,
    chunkCells: WORLD_MAP_CHUNK_CELLS,
    chunkCols,
    chunkRows,
    supportedLodSteps: [1, 2, 4],
    edgeSamples: 4,
    layers: ["biome", "height", "riverFlow", "lakeMask", "moisture"],
    cacheKey: `${worldId}:${terrain.seed}:${terrain.version}`,
  };
}

/** EWC1 is a gzip-compressed chunk with a four-cell halo on every side.
 * Coordinates remain in the original EWM3 grid so separately streamed chunks
 * stitch exactly and can be rendered at LOD 1/2/4 by the existing builder. */
export function serializeWorldTerrainChunk(terrain: TerrainCache, chunkX: number, chunkY: number, requestedLod: number): Buffer {
  const lod = requestedLod === 2 || requestedLod === 4 ? requestedLod : 1;
  const startCol = chunkX * WORLD_MAP_CHUNK_CELLS;
  const startRow = chunkY * WORLD_MAP_CHUNK_CELLS;
  const endCol = Math.min(terrain.cols - 1, startCol + WORLD_MAP_CHUNK_CELLS);
  const endRow = Math.min(terrain.rows - 1, startRow + WORLD_MAP_CHUNK_CELLS);
  const originCol = Math.floor(Math.max(0, startCol - MAX_LOD) / lod) * lod;
  const originRow = Math.floor(Math.max(0, startRow - MAX_LOD) / lod) * lod;
  const lastCol = Math.min(terrain.cols - 1, endCol + MAX_LOD);
  const lastRow = Math.min(terrain.rows - 1, endRow + MAX_LOD);
  const samplePositions = (origin: number, last: number) => {
    const positions: number[] = [];
    for (let position = origin; position <= last; position += lod) positions.push(position);
    // Keep the finite world's last sample even when its dimension is not
    // divisible by the LOD step (for example cell 1199 at LOD 4).
    if (positions[positions.length - 1] !== last) positions.push(last);
    return positions;
  };
  const colPositions = samplePositions(originCol, lastCol);
  const rowPositions = samplePositions(originRow, lastRow);
  const sampleCols = colPositions.length;
  const sampleRows = rowPositions.length;
  const localChunkCol = colPositions.indexOf(startCol);
  const localChunkRow = rowPositions.indexOf(startRow);
  if (localChunkCol < 0 || localChunkRow < 0) throw new Error("World terrain chunk boundary does not align with its LOD samples");
  const count = sampleCols * sampleRows;
  const raw = Buffer.allocUnsafe(HEADER_BYTES + count * 5);
  raw.write("EWC1", 0, 4, "ascii");
  raw.writeUInt16LE(1, 4);
  raw.writeUInt8(lod, 6);
  raw.writeUInt8(5, 7);
  raw.writeUInt32LE(chunkX, 8);
  raw.writeUInt32LE(chunkY, 12);
  raw.writeUInt32LE(terrain.cols, 16);
  raw.writeUInt32LE(terrain.rows, 20);
  raw.writeUInt32LE(terrain.width, 24);
  raw.writeUInt32LE(terrain.height, 28);
  raw.writeUInt32LE(terrain.seed >>> 0, 32);
  raw.writeUInt32LE(originCol, 36);
  raw.writeUInt32LE(originRow, 40);
  raw.writeUInt16LE(localChunkCol, 44);
  raw.writeUInt16LE(localChunkRow, 46);
  raw.writeUInt16LE(sampleCols, 48);
  raw.writeUInt16LE(sampleRows, 50);

  let outputOffset = HEADER_BYTES;
  const arrays = [terrain.cellsCode, terrain.heights, terrain.riverFlow, terrain.lakeMask, terrain.moisture];
  for (const array of arrays) {
    for (const row of rowPositions) {
      for (const col of colPositions) raw[outputOffset++] = array[row * terrain.cols + col];
    }
  }
  return gzipSync(raw, { level: 4 });
}

export function validateTerrainChunkCoordinates(terrain: TerrainCache, chunkX: number, chunkY: number) {
  return Number.isInteger(chunkX) && Number.isInteger(chunkY)
    && chunkX >= 0 && chunkY >= 0
    && chunkX < Math.ceil((terrain.cols - 1) / WORLD_MAP_CHUNK_CELLS)
    && chunkY < Math.ceil((terrain.rows - 1) / WORLD_MAP_CHUNK_CELLS);
}
