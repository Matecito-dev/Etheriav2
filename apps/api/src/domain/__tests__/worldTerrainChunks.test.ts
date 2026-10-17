import { gunzipSync } from "node:zlib";
import { describe, expect, it } from "vitest";
import { createWorldTerrainManifest, parseWorldTerrainLod, serializeWorldTerrainChunk, validateTerrainChunkCoordinates } from "../worldTerrainChunks.js";
import type { TerrainCache } from "../worldTerrainBuilder.js";

function fixture(cols = 129, rows = 129): TerrainCache {
  const size = cols * rows;
  return {
    cellsCode: Uint8Array.from({ length: size }, (_, i) => i % 13),
    heights: Uint8Array.from({ length: size }, (_, i) => i % 256),
    riverFlow: Uint8Array.from({ length: size }, (_, i) => (i * 3) % 256),
    lakeMask: Uint8Array.from({ length: size }, (_, i) => i % 2),
    moisture: Uint8Array.from({ length: size }, (_, i) => (i * 7) % 256),
    mountainStrength: new Uint8Array(size), preset: "CLASSIC", seed: 17, version: "v3:test-hash",
    cols, rows, width: 80_000, height: 80_000, mountainRanges: 0, lakes: 0,
    regions: [], pois: [], decorations: [], regionMap: {} as TerrainCache["regionMap"],
  };
}

describe("EWC1 world terrain chunks", () => {
  it("preserves the global grid and four-cell seam samples at full resolution", () => {
    const terrain = fixture();
    const chunk = gunzipSync(serializeWorldTerrainChunk(terrain, 1, 1, 1));
    expect(chunk.subarray(0, 4).toString("ascii")).toBe("EWC1");
    expect(chunk.readUInt16LE(4)).toBe(1);
    expect(chunk.readUInt8(6)).toBe(1);
    expect(chunk.readUInt32LE(8)).toBe(1);
    expect(chunk.readUInt32LE(16)).toBe(129);
    expect(chunk.readUInt32LE(36)).toBe(60);
    expect(chunk.readUInt32LE(40)).toBe(60);
    expect(chunk.readUInt16LE(44)).toBe(4);
    expect(chunk.readUInt16LE(46)).toBe(4);
    expect(chunk.readUInt16LE(48)).toBe(69);
    expect(chunk.readUInt16LE(50)).toBe(69);
    const globalIndexAtChunkOrigin = 60 * 129 + 60;
    expect(chunk.readUInt8(52)).toBe(terrain.cellsCode[globalIndexAtChunkOrigin]);
    expect(chunk.readUInt8(52 + 69 * 69)).toBe(terrain.heights[globalIndexAtChunkOrigin]);
    expect(chunk.byteLength).toBe(52 + 69 * 69 * 5);
  });

  it("samples the same four-cell halo on the global grid at LOD 4, including an irregular edge", () => {
    const terrain = fixture(130, 130);
    const chunk = gunzipSync(serializeWorldTerrainChunk(terrain, 1, 1, 4));
    expect(chunk.readUInt8(6)).toBe(4);
    expect(chunk.readUInt32LE(36)).toBe(60);
    expect(chunk.readUInt32LE(40)).toBe(60);
    expect(chunk.readUInt16LE(44)).toBe(1);
    expect(chunk.readUInt16LE(46)).toBe(1);
    expect(chunk.readUInt16LE(48)).toBe(19);
    expect(chunk.readUInt16LE(50)).toBe(19);
    const first = 60 * terrain.cols + 60;
    const final = 129 * terrain.cols + 129;
    const heightLayer = 52 + 19 * 19;
    expect(chunk.readUInt8(52)).toBe(terrain.cellsCode[first]);
    expect(chunk.readUInt8(52 + 18)).toBe(terrain.cellsCode[final]);
    expect(chunk.readUInt8(heightLayer)).toBe(terrain.heights[first]);
    expect(chunk.readUInt8(heightLayer + 18 * 19 + 18)).toBe(terrain.heights[final]);
    expect(chunk.byteLength).toBe(52 + 19 * 19 * 5);
  });

  it("keeps every shared border sample identical for adjacent chunks at each supported LOD", () => {
    const terrain = fixture();
    for (const lod of [1, 2, 4]) {
      const left = gunzipSync(serializeWorldTerrainChunk(terrain, 0, 0, lod));
      const right = gunzipSync(serializeWorldTerrainChunk(terrain, 1, 0, lod));
      const leftCols = left.readUInt16LE(48), leftRows = left.readUInt16LE(50);
      const rightCols = right.readUInt16LE(48), rightRows = right.readUInt16LE(50);
      const leftOriginCol = left.readUInt32LE(36), leftOriginRow = left.readUInt32LE(40);
      const rightOriginCol = right.readUInt32LE(36), rightOriginRow = right.readUInt32LE(40);
      const globalRow = 32;
      for (let globalCol = 60; globalCol <= 68; globalCol += lod) {
        const leftCol = (globalCol - leftOriginCol) / lod;
        const rightCol = (globalCol - rightOriginCol) / lod;
        const leftRow = (globalRow - leftOriginRow) / lod;
        const rightRow = (globalRow - rightOriginRow) / lod;
        expect(Number.isInteger(leftCol) && leftCol < leftCols && leftRow < leftRows).toBe(true);
        expect(Number.isInteger(rightCol) && rightCol < rightCols && rightRow < rightRows).toBe(true);
        const leftIndex = leftRow * leftCols + leftCol;
        const rightIndex = rightRow * rightCols + rightCol;
        for (let layer = 0; layer < 5; layer += 1) {
          const leftOffset = 52 + layer * leftCols * leftRows + leftIndex;
          const rightOffset = 52 + layer * rightCols * rightRows + rightIndex;
          expect(right.readUInt8(rightOffset)).toBe(left.readUInt8(leftOffset));
        }
      }
    }
  });

  it("publishes stable dimensions, layer names, and rejects chunks outside the finite world", () => {
    const terrain = fixture();
    const manifest = createWorldTerrainManifest(terrain, "world-1");
    expect(manifest).toMatchObject({ format: "EWC1", formatVersion: 1, worldId: "world-1", chunkCells: 64, chunkCols: 2, chunkRows: 2 });
    expect(manifest.layers).toEqual(["biome", "height", "riverFlow", "lakeMask", "moisture"]);
    expect(validateTerrainChunkCoordinates(terrain, 1, 1)).toBe(true);
    expect(validateTerrainChunkCoordinates(terrain, 2, 1)).toBe(false);
    expect(validateTerrainChunkCoordinates(terrain, -1, 0)).toBe(false);
  });

  it("accepts only the advertised LOD values instead of silently downgrading invalid requests", () => {
    expect(parseWorldTerrainLod(undefined)).toBe(1);
    expect(["1", "2", "4"].map(parseWorldTerrainLod)).toEqual([1, 2, 4]);
    expect(parseWorldTerrainLod("3")).toBeNull();
    expect(parseWorldTerrainLod("NaN")).toBeNull();
  });
});
