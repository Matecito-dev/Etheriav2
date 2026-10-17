import { describe, expect, it } from "vitest";
import {
  pathIntersectsViewport,
  validateWorldMapViewport,
  viewportSectorRange,
  worldPositionToCell,
} from "../worldMapSpatial.js";
import type { WorldConfigDoc } from "../worldConfigData.js";

const config = {
  id: "fixture", version: 1,
  map: { width: 80_000, height: 80_000, terrainCols: 1_200, terrainRows: 1_200 },
} as WorldConfigDoc;

describe("world map spatial indexing", () => {
  it("maps world coordinates to the same 64-cell sectors as the terrain grid", () => {
    expect(worldPositionToCell(-40_000, -40_000, config)).toMatchObject({ col: 0, row: 0, sectorX: 0, sectorY: 0 });
    expect(worldPositionToCell(40_000, 40_000, config)).toMatchObject({ col: 1_199, row: 1_199, sectorX: 18, sectorY: 18 });
    expect(worldPositionToCell(0, 0, config).sectorX).toBe(9);
  });

  it("clips partial edge viewports to the finite map and rejects empty areas", () => {
    const viewport = validateWorldMapViewport({ minX: -5_000, minY: -5_000, maxX: 5_000, maxY: 5_000, zoom: 0.1 }, config);
    expect(viewport).not.toBeNull();
    expect(viewportSectorRange(viewport!, config)).toMatchObject({ minX: 8, minY: 8, maxX: 10, maxY: 10 });
    expect(validateWorldMapViewport({ minX: -50_000, minY: -1, maxX: 1, maxY: 1, zoom: 0.1 }, config)).toMatchObject({ minX: -40_000, maxX: 1 });
    expect(validateWorldMapViewport({ minX: -50_000, minY: -1, maxX: -41_000, maxY: 1, zoom: 0.1 }, config)).toBeNull();
  });

  it("detects routes crossing the viewport when both endpoints are outside", () => {
    const viewport = { minX: -10, minY: -10, maxX: 10, maxY: 10, zoom: 0.1 };
    expect(pathIntersectsViewport([{ x: -100, y: 0 }, { x: 100, y: 0 }], viewport)).toBe(true);
    expect(pathIntersectsViewport([{ x: -100, y: 30 }, { x: 100, y: 30 }], viewport)).toBe(false);
    expect(pathIntersectsViewport([{ x: "bad", y: 0 }, { x: 0, y: 0 }], viewport)).toBe(true);
  });
});
