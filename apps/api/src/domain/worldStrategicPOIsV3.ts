import type { WorldPOI, WorldPOIType } from "@etheria/shared";
import type { TerrainKind } from "./worldTerrainConfigData.js";
import { generatePOIs } from "./worldPOIs.js";

type Candidate = { index: number; score: number };
type StrategicTerrain = {
  cells: TerrainKind[];
  heights: Uint8Array;
  riverFlow: Uint8Array;
  moisture: Uint8Array;
  mountainStrength: Uint8Array;
};

const STRATEGIC_NAMES: Record<
  "MOUNTAIN_PASS" | "RIVER_CROSSING" | "FERTILE_VALLEY" | "NATURAL_HARBOR" | "RESOURCE_DEPOSIT",
  string[]
> = {
  MOUNTAIN_PASS: ["Paso del Cuervo", "Paso del Trueno", "Puerta de Piedra", "Paso de la Corona", "Senda de las Cumbres"],
  RIVER_CROSSING: ["Vado de los Robles", "Cruce del Río Gris", "Puente de Piedra", "Vado del Rey", "Paso de las Aguas"],
  FERTILE_VALLEY: ["Valle de la Cosecha", "Valle Verde", "Tierras del Río", "Valle Dorado", "Praderas Fértiles"],
  NATURAL_HARBOR: ["Puerto del Lago", "Ensenada Serena", "Abrigo de las Aguas", "Puerto Escondido"],
  RESOURCE_DEPOSIT: ["Veta de la Cordillera", "Mina de las Cumbres", "Yacimiento de Hierro", "Filón del Dragón", "Cantera Alta"],
};

function mulberry32(seed: number) {
  let state = seed | 0;
  return () => {
    state = (state + 0x6d2b79f5) | 0;
    let t = Math.imul(state ^ (state >>> 15), 1 | state);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function strategicScore(type: WorldPOIType, terrain: StrategicTerrain, cols: number, rows: number, i: number): number {
  const { cells, heights, riverFlow, moisture, mountainStrength } = terrain;
  const height = heights[i];
  const kind = cells[i];
  const row = Math.floor(i / cols), col = i - row * cols;

  if (type === "MOUNTAIN_PASS") {
    if ((kind !== "HILLS" && kind !== "MOUNTAIN") || height < 55 || height > 88) return 0;
    let saddleRelief = 0;
    for (const [dr, dc] of [[3, 0], [0, 3], [2, 2], [2, -2]] as const) {
      const beforeRow = row - dr, beforeCol = col - dc;
      const afterRow = row + dr, afterCol = col + dc;
      if (beforeRow < 0 || beforeRow >= rows || beforeCol < 0 || beforeCol >= cols
        || afterRow < 0 || afterRow >= rows || afterCol < 0 || afterCol >= cols) continue;
      const before = heights[beforeRow * cols + beforeCol];
      const after = heights[afterRow * cols + afterCol];
      saddleRelief = Math.max(saddleRelief, Math.min(before - height, after - height));
    }
    if (saddleRelief < 2 || mountainStrength[i] < 80) return 0;
    return saddleRelief * 24 + mountainStrength[i] * 0.16 + (88 - height) * 0.2;
  }

  if (type === "RIVER_CROSSING") {
    if (!riverFlow[i] || kind === "WATER" || kind === "COAST" || kind === "MOUNTAIN") return 0;
    return riverFlow[i] + (kind === "PLAINS" || kind === "HILLS" ? 12 : 0);
  }

  if (type === "FERTILE_VALLEY") {
    if (kind !== "PLAINS" && kind !== "FOREST" && kind !== "SWAMP") return 0;
    if (height > 56 || moisture[i] < 72) return 0;
    let nearbyFlow = 0;
    for (let dr = -2; dr <= 2; dr++) {
      const nr = row + dr;
      if (nr < 0 || nr >= rows) continue;
      for (let dc = -2; dc <= 2; dc++) {
        const nc = col + dc;
        if (nc < 0 || nc >= cols) continue;
        nearbyFlow = Math.max(nearbyFlow, riverFlow[nr * cols + nc]);
      }
    }
    if (!nearbyFlow) return 0;
    return moisture[i] * 0.55 + nearbyFlow * 0.35 - height * 0.15;
  }

  if (type === "NATURAL_HARBOR") {
    if (kind !== "COAST") return 0;
    let waterNeighbors = 0;
    for (let dr = -1; dr <= 1; dr++) {
      const nr = row + dr;
      if (nr < 0 || nr >= rows) continue;
      for (let dc = -1; dc <= 1; dc++) {
        if (!dr && !dc) continue;
        const nc = col + dc;
        if (nc >= 0 && nc < cols && cells[nr * cols + nc] === "WATER") waterNeighbors++;
      }
    }
    if (!waterNeighbors) return 0;
    return 100 - Math.abs(waterNeighbors - 2) * 24 + moisture[i] * 0.12;
  }

  if (type === "RESOURCE_DEPOSIT") {
    if (kind !== "MOUNTAIN" || height < 78) return 0;
    return height + mountainStrength[i] * 0.20;
  }

  return 0;
}

/** Add map-only strategic discoveries; these do not create or mutate game entities. */
export function generateWorldPOIsV3(
  terrain: StrategicTerrain,
  cols: number,
  rows: number,
  worldWidth: number,
  worldHeight: number,
  seed: number,
): WorldPOI[] {
  const base = generatePOIs(terrain.cells, terrain.heights, cols, rows, worldWidth, worldHeight, seed)
    .map((poi) => poi.type === "HARBOR" ? { ...poi, type: "NATURAL_HARBOR" as const } : poi);
  const occupied = base.map((poi) => ({
    x: ((poi.x + worldWidth / 2) / worldWidth) * cols,
    y: ((poi.y + worldHeight / 2) / worldHeight) * rows,
  }));
  const placed: WorldPOI[] = [...base];
  const rng = mulberry32(seed ^ 0x53545241);
  const spacing = Math.max(24, Math.round(Math.min(cols, rows) * 0.035));
  const spacingSq = spacing * spacing;
  const targets: Array<[WorldPOIType, number]> = [
    ["MOUNTAIN_PASS", 4],
    ["RIVER_CROSSING", 5],
    ["FERTILE_VALLEY", 5],
    ["NATURAL_HARBOR", 3],
    ["RESOURCE_DEPOSIT", 5],
  ];

  for (const [type, target] of targets) {
    // Keep only each coarse region's best cell. That preserves map-wide spread
    // without sorting millions of equally valid terrain cells for every type.
    const regionsPerAxis = 32;
    const bestByRegion = new Array<Candidate | undefined>(regionsPerAxis * regionsPerAxis);
    for (let i = 0; i < terrain.cells.length; i++) {
      const score = strategicScore(type, terrain, cols, rows, i);
      if (score <= 0) continue;
      const x = i % cols;
      const y = Math.floor(i / cols);
      const regionX = Math.min(regionsPerAxis - 1, Math.floor(x * regionsPerAxis / cols));
      const regionY = Math.min(regionsPerAxis - 1, Math.floor(y * regionsPerAxis / rows));
      const regionIndex = regionY * regionsPerAxis + regionX;
      if (!bestByRegion[regionIndex] || score > bestByRegion[regionIndex]!.score) {
        bestByRegion[regionIndex] = { index: i, score };
      }
    }
    const candidates = bestByRegion.filter((candidate): candidate is Candidate => Boolean(candidate));
    candidates.sort((a, b) => b.score - a.score || a.index - b.index);

    let accepted = 0;
    for (const candidate of candidates) {
      const xCell = candidate.index % cols;
      const yCell = Math.floor(candidate.index / cols);
      if (occupied.some(p => (p.x - xCell) ** 2 + (p.y - yCell) ** 2 < spacingSq)) continue;
      occupied.push({ x: xCell, y: yCell });
      const names = STRATEGIC_NAMES[type as keyof typeof STRATEGIC_NAMES];
      const name = names[Math.floor(rng() * names.length)];
      placed.push({
        id: `poi-v3-${type.toLowerCase()}-${accepted}`,
        type,
        name,
        x: Math.round((xCell / cols) * worldWidth - worldWidth / 2),
        y: Math.round((yCell / rows) * worldHeight - worldHeight / 2),
      });
      accepted++;
      if (accepted >= target) break;
    }
  }

  return placed;
}
