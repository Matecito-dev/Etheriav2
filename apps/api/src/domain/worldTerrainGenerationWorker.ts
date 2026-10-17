import { parentPort } from "node:worker_threads";
import { buildWorldTerrain } from "./worldTerrainBuilder.js";
import type { TerrainCache } from "./worldTerrainBuilder.js";
import type { getWorldConfig } from "./worldConfig.js";
import type { WorldTerrainPreset } from "./worldTerrainPresets.js";

type BuildRequest = {
  id: number;
  worldConfig: Awaited<ReturnType<typeof getWorldConfig>>;
  preset: WorldTerrainPreset;
};

parentPort?.on("message", ({ id, worldConfig, preset }: BuildRequest) => {
  try {
    const terrain: TerrainCache = buildWorldTerrain(worldConfig, preset);
    const transfer = [
      terrain.cellsCode.buffer,
      terrain.heights.buffer,
      terrain.riverFlow.buffer,
      terrain.lakeMask.buffer,
      terrain.moisture.buffer,
      terrain.mountainStrength.buffer,
    ] as ArrayBuffer[];
    parentPort?.postMessage({ id, terrain }, transfer);
  } catch (error) {
    parentPort?.postMessage({ id, error: error instanceof Error ? error.message : String(error) });
  }
});
