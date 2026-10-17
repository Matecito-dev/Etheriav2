import type { WorldPOI } from "@etheria/shared";
import type { TerrainKind } from "./worldTerrainConfigData.js";
import type { TerrainCache } from "./worldTerrainRuntime.js";

export type WorldRoadPoint = { x: number; y: number };
export type WorldRoad = { id: string; kind: "KING'S_ROAD" | "TRAIL"; points: WorldRoadPoint[] };
type CityNode = { id: string; x: number; y: number; power: number };

const TERRAIN_KINDS: TerrainKind[] = ["PLAINS", "FOREST", "MOUNTAIN", "WATER", "ROAD", "COAST", "DESERT", "SWAMP", "TUNDRA", "HILLS", "JUNGLE", "SAVANNA", "TAIGA"];
const ROUTE_POI_TYPES = new Set(["MOUNTAIN_PASS", "RIVER_CROSSING", "FERTILE_VALLEY", "NATURAL_HARBOR", "RESOURCE_DEPOSIT", "RUINS"]);
const MAX_ROAD_CITIES = 120;
const GRID_MAX = 144;
const WALK_COST: Record<TerrainKind, number> = {
  PLAINS: 1, FOREST: 1.28, MOUNTAIN: Infinity, WATER: Infinity, ROAD: 0.72, COAST: 1.06,
  DESERT: 1.12, SWAMP: 1.75, TUNDRA: 1.34, HILLS: 1.42, JUNGLE: 1.58, SAVANNA: 1.05, TAIGA: 1.38,
};

type RoadGrid = { cols: number; rows: number; cost: Float32Array; river: Uint8Array };
type HeapItem = { index: number; priority: number };

class MinHeap {
  private items: HeapItem[] = [];
  get length() { return this.items.length; }
  push(item: HeapItem) {
    const items = this.items;
    items.push(item);
    let i = items.length - 1;
    while (i > 0) {
      const parent = (i - 1) >> 1;
      if (items[parent].priority <= item.priority) break;
      items[i] = items[parent];
      i = parent;
    }
    items[i] = item;
  }
  pop(): HeapItem | undefined {
    const items = this.items;
    if (!items.length) return undefined;
    const first = items[0];
    const last = items.pop()!;
    if (items.length) {
      let i = 0;
      while (true) {
        const left = i * 2 + 1, right = left + 1;
        if (left >= items.length) break;
        const child = right < items.length && items[right].priority < items[left].priority ? right : left;
        if (items[child].priority >= last.priority) break;
        items[i] = items[child];
        i = child;
      }
      items[i] = last;
    }
    return first;
  }
}

function makeRoadGrid(terrain: TerrainCache): RoadGrid {
  const cols = Math.min(GRID_MAX, terrain.cols);
  const rows = Math.min(GRID_MAX, terrain.rows);
  const sourceKinds = terrain.cellsCode;
  const cost = new Float32Array(cols * rows);
  const river = new Uint8Array(cols * rows);

  for (let row = 0; row < rows; row++) {
    for (let col = 0; col < cols; col++) {
      const counts = new Uint8Array(TERRAIN_KINDS.length);
      let riverStrength = 0;
      for (let sy = 0; sy < 3; sy++) {
        const sourceY = Math.min(terrain.rows - 1, Math.floor((row + (sy + 0.5) / 3) * terrain.rows / rows));
        for (let sx = 0; sx < 3; sx++) {
          const sourceX = Math.min(terrain.cols - 1, Math.floor((col + (sx + 0.5) / 3) * terrain.cols / cols));
          const sourceIndex = sourceY * terrain.cols + sourceX;
          const code = sourceKinds[sourceIndex];
          if (code < counts.length) counts[code]++;
          riverStrength = Math.max(riverStrength, terrain.riverFlow?.[sourceIndex] ?? 0);
        }
      }
      let dominant = 0;
      for (let i = 1; i < counts.length; i++) if (counts[i] > counts[dominant]) dominant = i;
      const kind = TERRAIN_KINDS[dominant] ?? "PLAINS";
      const blockedShare = counts[2] + counts[3]; // mountain + water
      const index = row * cols + col;
      cost[index] = blockedShare >= 5 ? Infinity : WALK_COST[kind];
      river[index] = riverStrength;
    }
  }
  return { cols, rows, cost, river };
}

function nearestWalkable(grid: RoadGrid, start: number): number | null {
  if (Number.isFinite(grid.cost[start])) return start;
  const col = start % grid.cols, row = Math.floor(start / grid.cols);
  for (let radius = 1; radius <= 8; radius++) {
    let best: number | null = null, bestDistance = Infinity;
    for (let dy = -radius; dy <= radius; dy++) {
      const y = row + dy;
      if (y < 0 || y >= grid.rows) continue;
      for (let dx = -radius; dx <= radius; dx++) {
        if (Math.max(Math.abs(dx), Math.abs(dy)) !== radius) continue;
        const x = col + dx;
        if (x < 0 || x >= grid.cols) continue;
        const index = y * grid.cols + x;
        if (!Number.isFinite(grid.cost[index])) continue;
        const distance = dx * dx + dy * dy;
        if (distance < bestDistance) { best = index; bestDistance = distance; }
      }
    }
    if (best !== null) return best;
  }
  return null;
}

function routeCells(grid: RoadGrid, start: number, goal: number): number[] | null {
  const open = new MinHeap();
  const previous = new Int32Array(grid.cost.length).fill(-1);
  const score = new Float32Array(grid.cost.length).fill(Infinity);
  const closed = new Uint8Array(grid.cost.length);
  const goalX = goal % grid.cols, goalY = Math.floor(goal / grid.cols);
  const heuristic = (index: number) => Math.hypot(index % grid.cols - goalX, Math.floor(index / grid.cols) - goalY);
  score[start] = 0;
  open.push({ index: start, priority: heuristic(start) });

  while (open.length) {
    const current = open.pop()!.index;
    if (closed[current]) continue;
    if (current === goal) {
      const result: number[] = [];
      for (let cursor = goal; cursor >= 0; cursor = previous[cursor]) {
        result.push(cursor);
        if (cursor === start) break;
      }
      return result.reverse();
    }
    closed[current] = 1;
    const x = current % grid.cols, y = Math.floor(current / grid.cols);
    for (let dy = -1; dy <= 1; dy++) {
      const ny = y + dy;
      if (ny < 0 || ny >= grid.rows) continue;
      for (let dx = -1; dx <= 1; dx++) {
        if (!dx && !dy) continue;
        const nx = x + dx;
        if (nx < 0 || nx >= grid.cols) continue;
        const next = ny * grid.cols + nx;
        if (closed[next] || !Number.isFinite(grid.cost[next])) continue;
        if (dx && dy && (!Number.isFinite(grid.cost[y * grid.cols + nx]) || !Number.isFinite(grid.cost[ny * grid.cols + x]))) continue;
        const diagonal = dx && dy ? Math.SQRT2 : 1;
        const riverPenalty = (grid.river[next] / 255) * 1.25;
        const candidate = score[current] + diagonal * (grid.cost[current] + grid.cost[next]) * 0.5 + riverPenalty;
        if (candidate >= score[next]) continue;
        previous[next] = current;
        score[next] = candidate;
        open.push({ index: next, priority: candidate + heuristic(next) });
      }
    }
  }
  return null;
}

function simplifyCells(cells: number[], cols: number) {
  if (cells.length < 3) return cells;
  const result = [cells[0]];
  let prevDx = Math.sign(cells[1] % cols - cells[0] % cols);
  let prevDy = Math.sign(Math.floor(cells[1] / cols) - Math.floor(cells[0] / cols));
  for (let i = 2; i < cells.length; i++) {
    const dx = Math.sign(cells[i] % cols - cells[i - 1] % cols);
    const dy = Math.sign(Math.floor(cells[i] / cols) - Math.floor(cells[i - 1] / cols));
    if (dx !== prevDx || dy !== prevDy) result.push(cells[i - 1]);
    prevDx = dx; prevDy = dy;
  }
  result.push(cells[cells.length - 1]);
  return result;
}

function makeRoad(
  id: string,
  kind: WorldRoad["kind"],
  from: WorldRoadPoint,
  to: WorldRoadPoint,
  grid: RoadGrid,
  width: number,
  height: number,
): WorldRoad | null {
  const startCol = Math.min(grid.cols - 1, Math.max(0, Math.floor(((from.x + width / 2) / width) * grid.cols)));
  const startRow = Math.min(grid.rows - 1, Math.max(0, Math.floor(((from.y + height / 2) / height) * grid.rows)));
  const endCol = Math.min(grid.cols - 1, Math.max(0, Math.floor(((to.x + width / 2) / width) * grid.cols)));
  const endRow = Math.min(grid.rows - 1, Math.max(0, Math.floor(((to.y + height / 2) / height) * grid.rows)));
  const start = nearestWalkable(grid, startRow * grid.cols + startCol);
  const end = nearestWalkable(grid, endRow * grid.cols + endCol);
  if (start === null || end === null) return null;
  const cells = routeCells(grid, start, end);
  if (!cells?.length) return null;
  const path = simplifyCells(cells, grid.cols).map((index) => ({
    x: ((index % grid.cols + 0.5) / grid.cols) * width - width / 2,
    y: ((Math.floor(index / grid.cols) + 0.5) / grid.rows) * height - height / 2,
  }));
  if (Math.hypot(path[0].x - from.x, path[0].y - from.y) > 1) path.unshift(from);
  if (Math.hypot(path[path.length - 1].x - to.x, path[path.length - 1].y - to.y) > 1) path.push(to);
  return { id, kind, points: path };
}

function chooseRepresentativeCities(cities: CityNode[], width: number, height: number): CityNode[] {
  if (cities.length <= MAX_ROAD_CITIES) return cities;
  const buckets = new Map<string, CityNode>();
  const sorted = [...cities].sort((a, b) => b.power - a.power || a.id.localeCompare(b.id));
  for (const city of sorted) {
    const x = Math.min(19, Math.max(0, Math.floor(((city.x + width / 2) / width) * 20)));
    const y = Math.min(19, Math.max(0, Math.floor(((city.y + height / 2) / height) * 20)));
    const key = `${x}:${y}`;
    if (!buckets.has(key)) buckets.set(key, city);
  }
  const selected = new Set([...buckets.values()].map((city) => city.id));
  for (const city of sorted) {
    if (selected.size >= MAX_ROAD_CITIES) break;
    selected.add(city.id);
  }
  return cities.filter((city) => selected.has(city.id));
}

/** Deterministic, terrain-aware roads between major cities and strategic landmarks. */
export function generateWorldRoads(
  terrain: TerrainCache,
  inputCities: CityNode[],
  worldWidth: number,
  worldHeight: number,
): WorldRoad[] {
  const grid = makeRoadGrid(terrain);
  const cities = chooseRepresentativeCities(
    inputCities.filter((city) => Number.isFinite(city.x) && Number.isFinite(city.y)),
    worldWidth,
    worldHeight,
  ).sort((a, b) => a.id.localeCompare(b.id));
  if (!cities.length) return [];

  const roads: WorldRoad[] = [];
  const connected = new Uint8Array(cities.length);
  const nearestDistance = new Float64Array(cities.length).fill(Infinity);
  const nearestParent = new Int32Array(cities.length).fill(-1);
  connected[0] = 1;
  for (let i = 1; i < cities.length; i++) {
    nearestDistance[i] = Math.hypot(cities[i].x - cities[0].x, cities[i].y - cities[0].y);
    nearestParent[i] = 0;
  }
  for (let step = 1; step < cities.length; step++) {
    let next = -1;
    for (let i = 0; i < cities.length; i++) {
      if (connected[i]) continue;
      if (next < 0 || nearestDistance[i] < nearestDistance[next]) next = i;
    }
    if (next < 0) break;
    connected[next] = 1;
    const parent = nearestParent[next];
    if (parent >= 0) {
      const from = cities[parent], to = cities[next];
      const road = makeRoad(`road-city-${from.id}-${to.id}`, "KING'S_ROAD", from, to, grid, worldWidth, worldHeight);
      if (road) roads.push(road);
    }
    for (let i = 0; i < cities.length; i++) {
      if (connected[i]) continue;
      const distance = Math.hypot(cities[i].x - cities[next].x, cities[i].y - cities[next].y);
      if (distance < nearestDistance[i]) { nearestDistance[i] = distance; nearestParent[i] = next; }
    }
  }

  const landmarks = terrain.pois.filter((poi) => ROUTE_POI_TYPES.has(poi.type)).slice(0, 12);
  for (const poi of landmarks) {
    let closest: CityNode | null = null;
    let closestDistance = Infinity;
    for (const city of cities) {
      const distance = Math.hypot(city.x - poi.x, city.y - poi.y);
      if (distance < closestDistance) { closest = city; closestDistance = distance; }
    }
    if (!closest) continue;
    const road = makeRoad(`road-poi-${poi.id}-${closest.id}`, "TRAIL", closest, { x: poi.x, y: poi.y }, grid, worldWidth, worldHeight);
    if (road) roads.push(road);
  }
  return roads;
}
