export type VillageRoadNode = {
  id: string;
  type: string;
  x: number;
  z: number;
  /** Optional world-space radius for scaled buildings or custom blockers. */
  radius?: number;
};

export type VillageNavigationBounds = { minX: number; maxX: number; minZ: number; maxZ: number };

export type VillageRoadKind = "main" | "secondary" | "trail";

export type VillageRoad = {
  id: string;
  from: string;
  to: string;
  kind: VillageRoadKind;
  width: number;
  points: Array<{ x: number; z: number }>;
};

export type RoadGeneratorOptions = {
  worldWidth: number;
  worldDepth: number;
  visualTier?: number;
  cellSize?: number;
  clearance?: number;
  bounds?: VillageNavigationBounds;
  heightAt: (x: number, z: number) => number;
};

type HeapEntry = { index: number; score: number };

class MinHeap {
  private values: HeapEntry[] = [];

  push(value: HeapEntry) {
    this.values.push(value);
    let index = this.values.length - 1;
    while (index > 0) {
      const parent = Math.floor((index - 1) / 2);
      if (this.values[parent].score <= value.score) break;
      this.values[index] = this.values[parent];
      index = parent;
    }
    this.values[index] = value;
  }

  pop() {
    if (this.values.length === 0) return undefined;
    const first = this.values[0];
    const last = this.values.pop()!;
    if (this.values.length > 0) {
      let index = 0;
      while (index * 2 + 1 < this.values.length) {
        let child = index * 2 + 1;
        if (child + 1 < this.values.length && this.values[child + 1].score < this.values[child].score) child++;
        if (this.values[child].score >= last.score) break;
        this.values[index] = this.values[child];
        index = child;
      }
      this.values[index] = last;
    }
    return first;
  }

  get length() { return this.values.length; }
}

const NEIGHBORS = [
  [-1, -1, Math.SQRT2], [0, -1, 1], [1, -1, Math.SQRT2],
  [-1, 0, 1], [1, 0, 1],
  [-1, 1, Math.SQRT2], [0, 1, 1], [1, 1, Math.SQRT2],
] as const;

function hashNoise(x: number, z: number) {
  let value = Math.imul(Math.floor(x * 173.3) ^ Math.floor(z * 251.7), 0x45d9f3b);
  value = Math.imul(value ^ (value >>> 16), 0x45d9f3b);
  value ^= value >>> 16;
  return (value >>> 0) / 0xffffffff;
}

function euclidean(a: VillageRoadNode, b: VillageRoadNode) {
  return Math.hypot(a.x - b.x, a.z - b.z);
}

function buildingRadius(type: string) {
  if (type === "CITY_GATE") return 0;
  if (type === "TOWN_HALL") return 3.55;
  if (["MINE", "GOLD_MINE", "BARRACKS", "MARKET", "TOWER", "SAWMILL", "LUMBER_MILL", "ALLIANCE_CENTER"].includes(type)) return 2.55;
  return 1.95;
}

function nodeRadius(node: VillageRoadNode) {
  return node.radius ?? buildingRadius(node.type);
}

export { buildingRadius as villageNavigationRadius };

function connectPoint(node: VillageRoadNode, toward: VillageRoadNode) {
  const dx = toward.x - node.x;
  const dz = toward.z - node.z;
  const length = Math.max(0.001, Math.hypot(dx, dz));
  // Keep routes outside each building's navigation clearance so walkers have
  // a safe place to turn without routing through the model center.
  const radius = nodeRadius(node) + 0.4;
  return { x: node.x + (dx / length) * radius, z: node.z + (dz / length) * radius };
}

function simplify(points: Array<{ x: number; z: number }>, tolerance = 0.18): Array<{ x: number; z: number }> {
  if (points.length <= 2) return points;
  const first = points[0];
  const last = points[points.length - 1];
  const dx = last.x - first.x;
  const dz = last.z - first.z;
  const lengthSq = dx * dx + dz * dz;
  let maxDistance = tolerance;
  let split = -1;
  for (let index = 1; index < points.length - 1; index++) {
    const point = points[index];
    const projection = lengthSq > 0
      ? Math.max(0, Math.min(1, ((point.x - first.x) * dx + (point.z - first.z) * dz) / lengthSq))
      : 0;
    const distance = Math.hypot(point.x - first.x - projection * dx, point.z - first.z - projection * dz);
    if (distance > maxDistance) {
      maxDistance = distance;
      split = index;
    }
  }
  if (split < 0) return [first, last];
  const left = simplify(points.slice(0, split + 1), tolerance);
  const right = simplify(points.slice(split), tolerance);
  return [...left.slice(0, -1), ...right];
}

function findTerrainRoute(
  start: { x: number; z: number },
  end: { x: number; z: number },
  obstacles: VillageRoadNode[],
  options: RoadGeneratorOptions,
) {
  const cell = options.cellSize ?? 0.58;
  const margin = 1.4;
  const minX = Math.min(-options.worldWidth / 2, start.x, end.x) - margin;
  const maxX = Math.max(options.worldWidth / 2, start.x, end.x) + margin;
  const minZ = Math.min(-options.worldDepth / 2, start.z, end.z) - margin;
  const maxZ = Math.max(options.worldDepth / 2, start.z, end.z) + margin;
  const columns = Math.ceil((maxX - minX) / cell) + 1;
  const rows = Math.ceil((maxZ - minZ) / cell) + 1;
  const size = columns * rows;
  const pointAt = (index: number) => ({ x: minX + (index % columns) * cell, z: minZ + Math.floor(index / columns) * cell });
  const gridIndex = (point: { x: number; z: number }) => {
    const column = Math.max(0, Math.min(columns - 1, Math.round((point.x - minX) / cell)));
    const row = Math.max(0, Math.min(rows - 1, Math.round((point.z - minZ) / cell)));
    return row * columns + column;
  };
  const startIndex = gridIndex(start);
  const endIndex = gridIndex(end);
  const costs = new Float32Array(size);
  const heights = new Float32Array(size);
  const blocked = new Uint8Array(size);
  for (let index = 0; index < size; index++) {
    const point = pointAt(index);
    if (options.bounds && (point.x < options.bounds.minX || point.x > options.bounds.maxX || point.z < options.bounds.minZ || point.z > options.bounds.maxZ)) {
      blocked[index] = 1;
      continue;
    }
    heights[index] = options.heightAt(point.x, point.z);
    for (const node of obstacles) {
      if (Math.hypot(point.x - node.x, point.z - node.z) < nodeRadius(node) + (options.clearance ?? 0.32)) {
        blocked[index] = 1;
        break;
      }
    }
  }
  blocked[startIndex] = 0;
  blocked[endIndex] = 0;

  const distance = new Float32Array(size);
  distance.fill(Number.POSITIVE_INFINITY);
  const previous = new Int32Array(size);
  previous.fill(-1);
  const closed = new Uint8Array(size);
  const heap = new MinHeap();
  const endPoint = pointAt(endIndex);
  distance[startIndex] = 0;
  heap.push({ index: startIndex, score: Math.hypot(start.x - end.x, start.z - end.z) });

  while (heap.length) {
    const current = heap.pop()!.index;
    if (closed[current]) continue;
    if (current === endIndex) break;
    closed[current] = 1;
    const x = current % columns;
    const z = Math.floor(current / columns);
    const currentPoint = pointAt(current);
    for (const [dx, dz, length] of NEIGHBORS) {
      const nx = x + dx;
      const nz = z + dz;
      if (nx < 0 || nz < 0 || nx >= columns || nz >= rows) continue;
      const next = nz * columns + nx;
      if (closed[next] || blocked[next]) continue;
      // Prevent diagonal steps from squeezing through the corner of a blocked cell.
      if (dx !== 0 && dz !== 0) {
        const horizontal = z * columns + nx;
        const vertical = nz * columns + x;
        if (blocked[horizontal] || blocked[vertical]) continue;
      }
      const nextPoint = pointAt(next);
      const grade = Math.abs(heights[next] - heights[current]) / cell;
      const warpedX = nextPoint.x + Math.sin(nextPoint.z * 0.17) * 1.3;
      const warpedZ = nextPoint.z + Math.sin(nextPoint.x * 0.15) * 1.1;
      const field = Math.sin(warpedX * 0.28 + Math.sin(warpedZ * 0.18)) * Math.cos(warpedZ * 0.24 - warpedX * 0.1);
      const grain = (hashNoise(nextPoint.x, nextPoint.z) - 0.5) * 0.035;
      // Keep the route close to its direct connection. Heavy noise made the
      // streets meander visibly even when there was no terrain to avoid.
      const stepCost = cell * length * (1 + grade * 2.4 + field * 0.045 + grain * 0.12);
      const nextDistance = distance[current] + stepCost;
      if (nextDistance >= distance[next]) continue;
      distance[next] = nextDistance;
      previous[next] = current;
      const heuristic = Math.hypot(nextPoint.x - endPoint.x, nextPoint.z - endPoint.z);
      heap.push({ index: next, score: nextDistance + heuristic });
    }
  }

  if (previous[endIndex] === -1 && endIndex !== startIndex) return [];
  const result: Array<{ x: number; z: number }> = [];
  let current = endIndex;
  while (current !== -1) {
    result.push(pointAt(current));
    if (current === startIndex) break;
    current = previous[current];
  }
  result.reverse();
  if (result.length) {
    result[0] = start;
    result[result.length - 1] = end;
  }
  const simplified = simplify(result);
  const routeIsClear = (points: Array<{ x: number; z: number }>) => {
    const clearance = options.clearance ?? 0.32;
    for (let index = 1; index < points.length; index++) {
      const before = points[index - 1];
      const after = points[index];
      const segmentLength = Math.hypot(after.x - before.x, after.z - before.z);
      const steps = Math.max(1, Math.ceil(segmentLength / (cell * 0.35)));
      for (let step = 0; step <= steps; step++) {
        const t = step / steps;
        const x = before.x + (after.x - before.x) * t;
        const z = before.z + (after.z - before.z) * t;
        if (options.bounds && (x < options.bounds.minX || x > options.bounds.maxX || z < options.bounds.minZ || z > options.bounds.maxZ)) return false;
        for (const node of obstacles) {
          if (Math.hypot(x - node.x, z - node.z) < nodeRadius(node) + clearance) return false;
        }
      }
    }
    return true;
  };
  if (routeIsClear(simplified)) return simplified;
  return routeIsClear(result) ? result : [];
}

export function findSafeVillagePath(fromId: string, toId: string, nodes: VillageRoadNode[], options: RoadGeneratorOptions) {
  const from = nodes.find((node) => node.id === fromId);
  const to = nodes.find((node) => node.id === toId);
  if (!from || !to || from.id === to.id) return [];
  return findTerrainRoute(connectPoint(from, to), connectPoint(to, from), nodes, options);
}

function roadKind(a: VillageRoadNode, b: VillageRoadNode): VillageRoadKind {
  if (a.type === "CITY_GATE" || b.type === "CITY_GATE") return "main";
  if ((a.type === "TOWN_HALL" && b.type === "MARKET") || (b.type === "TOWN_HALL" && a.type === "MARKET")) return "main";
  const resourceBuildings = ["FARM", "MINE", "GOLD_MINE", "SAWMILL", "LUMBER_MILL", "QUARRY"];
  if (resourceBuildings.includes(a.type) || resourceBuildings.includes(b.type)) return "trail";
  return "secondary";
}

export function generateVillageRoadNetwork(input: VillageRoadNode[], options: RoadGeneratorOptions): VillageRoad[] {
  const nodes = [...input];
  const townHall = nodes.find((node) => node.type === "TOWN_HALL");
  if (!townHall || nodes.length < 2) return [];
  if (!nodes.some((node) => node.type === "CITY_GATE")) {
    nodes.push({ id: "__south_gate", type: "CITY_GATE", x: 0, z: options.worldDepth * 0.43 });
  }

  const gate = nodes.find((node) => node.type === "CITY_GATE");
  const visualTier = Math.max(1, Math.min(5, options.visualTier ?? 1));
  const widthGrowth = visualTier - 1;
  const widthFor = (kind: VillageRoadKind) => kind === "main"
    ? 0.98 + widthGrowth * 0.075
    : kind === "secondary" ? 0.74 + widthGrowth * 0.055 : 0.55 + widthGrowth * 0.035;
  const buildings = nodes.filter((node) => node.type !== "CITY_GATE");
  const roads: VillageRoad[] = [];
  const market = buildings.find((node) => node.type === "MARKET");
  const library = buildings.find((node) => node.type === "LIBRARY");
  const landmarks = [townHall, market, library].filter((node): node is VillageRoadNode => Boolean(node));
  const route = (from: VillageRoadNode, to: VillageRoadNode, kind: VillageRoadKind) => {
    if (from.id === to.id) return;
    const obstacles = buildings.filter((node) => node.id !== from.id && node.id !== to.id);
    const points = findTerrainRoute(
      connectPoint(from, to),
      connectPoint(to, from),
      obstacles,
      { ...options, clearance: 0.38 },
    );
    if (points.length >= 2) roads.push({
      id: `${from.id}__${to.id}`,
      from: from.id,
      to: to.id,
      kind,
      width: widthFor(kind),
      points,
    });
  };

  // A clear entrance street leads from the south gate into the Town Hall
  // square. The market and library form the first civic block around it.
  if (gate) route(gate, townHall, "main");
  if (market) route(townHall, market, "main");
  if (library) route(townHall, library, "secondary");

  // Every remaining gameplay building gets a short branch to the nearest
  // landmark street, avoiding all other building footprints with A*.
  for (const building of buildings) {
    if (landmarks.some((landmark) => landmark.id === building.id)) continue;
    const target = landmarks.reduce((nearest, candidate) =>
      euclidean(building, candidate) < euclidean(building, nearest) ? candidate : nearest,
    townHall);
    route(building, target, roadKind(building, target));
  }
  return roads;
}

export function findVillageRoadPath(roads: VillageRoad[], fromId: string, toId: string) {
  const adjacency = new Map<string, Array<{ road: VillageRoad; next: string; cost: number }>>();
  const add = (node: string, edge: { road: VillageRoad; next: string; cost: number }) => {
    const entries = adjacency.get(node) ?? [];
    entries.push(edge);
    adjacency.set(node, entries);
  };
  for (const road of roads) {
    let cost = 0;
    for (let index = 1; index < road.points.length; index++) {
      const before = road.points[index - 1];
      const after = road.points[index];
      cost += Math.hypot(after.x - before.x, after.z - before.z);
    }
    add(road.from, { road, next: road.to, cost });
    add(road.to, { road, next: road.from, cost });
  }
  const distance = new Map<string, number>([[fromId, 0]]);
  const previous = new Map<string, { node: string; road: VillageRoad }>();
  const pending = new Set(adjacency.keys());
  pending.add(fromId);
  while (pending.size) {
    let current: string | undefined;
    let currentDistance = Number.POSITIVE_INFINITY;
    for (const node of pending) {
      const candidate = distance.get(node) ?? Number.POSITIVE_INFINITY;
      if (candidate < currentDistance) {
        current = node;
        currentDistance = candidate;
      }
    }
    if (current === undefined || currentDistance === Number.POSITIVE_INFINITY) break;
    pending.delete(current);
    if (current === toId) break;
    for (const edge of adjacency.get(current) ?? []) {
      const candidate = currentDistance + edge.cost;
      if (candidate >= (distance.get(edge.next) ?? Number.POSITIVE_INFINITY)) continue;
      distance.set(edge.next, candidate);
      previous.set(edge.next, { node: current, road: edge.road });
      pending.add(edge.next);
    }
  }
  if (fromId !== toId && !previous.has(toId)) return [];
  const legs: Array<{ road: VillageRoad; from: string; to: string }> = [];
  let cursor = toId;
  while (cursor !== fromId) {
    const step = previous.get(cursor);
    if (!step) return [];
    legs.push({ road: step.road, from: step.node, to: cursor });
    cursor = step.node;
  }
  legs.reverse();
  const points: Array<{ x: number; z: number }> = [];
  for (const leg of legs) {
    const legPoints = leg.road.from === leg.from ? leg.road.points : [...leg.road.points].reverse();
    points.push(...(points.length ? legPoints.slice(1) : legPoints));
  }
  return points;
}
