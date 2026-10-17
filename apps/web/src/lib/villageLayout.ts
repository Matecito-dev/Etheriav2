import { STARTER_BUILDING_LAYOUT, type BuildingType } from "@etheria/shared";
import { BUILDING_SIZES } from "@/lib/constants";

export interface VillageLayoutAnchor {
  x: number;
  y: number;
  scale?: number;
  rotation?: number;
}

export type VillageRoadKind = "main" | "secondary" | "trail";
export type VillageRoadMaterial = "dirt" | "stone" | "cobble";
export type VillageTerrainMaterial = "grass" | "dirt" | "stone" | "mud" | "cobble";
export const VILLAGE_TERRAIN_RESOLUTION = 33;
export const VILLAGE_TERRAIN_MATERIALS: VillageTerrainMaterial[] = ["grass", "dirt", "stone", "mud", "cobble"];
export const VILLAGE_LAYOUT_WORLD_WIDTH = 42.64;
export const VILLAGE_LAYOUT_WORLD_DEPTH = 26.9;
export type VillageDecorationAsset = "barrel" | "crate" | "cart" | "well" | "house" | "garden" | "tree" | "bush";
export type VillageLayoutPoint = { x: number; z: number };

export interface VillageLayoutRoad {
  id: string;
  kind: VillageRoadKind;
  material: VillageRoadMaterial;
  width: number;
  points: VillageLayoutPoint[];
  source?: "manual" | "generated";
  locked?: boolean;
}

export interface VillageLayoutDecoration extends VillageLayoutPoint {
  id: string;
  asset: VillageDecorationAsset;
  scale: number;
  rotation: number;
  locked?: boolean;
}

export type VillageAmbientEffectType = "smoke" | "fireflies" | "embers" | "leaves" | "mist";

export interface VillageSceneObject extends VillageLayoutPoint {
  id: string;
  kind: "decoration" | "lamp" | "npc_spawn" | "ambient_effect";
  asset?: VillageDecorationAsset;
  assetId?: string;
  npcType?: "guard";
  effectType?: VillageAmbientEffectType;
  intensity?: number;
  scale: number;
  rotation: number;
  source: "manual" | "generated";
  replacesGeneratedId?: string;
  locked?: boolean;
  light?: { color: string; intensity: number; distance: number };
}

export interface VillageLayoutWall {
  enabled: boolean;
  clearanceX: number;
  clearanceZ: number;
  width?: number;
  depth?: number;
  gateSide: "north" | "south" | "east" | "west";
}

export interface VillageLayoutPlaza {
  enabled: boolean;
  size: number;
}

export type VillageLightingPreview = "real-time" | "day" | "night" | "custom";

export interface VillageLayoutLighting {
  sunIntensity: number;
  ambientIntensity: number;
  windowIntensity: number;
  lanternIntensity: number;
  shadows: boolean;
}

export interface VillageLayoutInteriorLight {
  id: string;
  /** Normalized position within the selected building model bounds. */
  x: number;
  y: number;
  z: number;
  color: string;
  intensity: number;
  distance: number;
  alwaysOn: boolean;
}

export interface VillageLayoutModelSelection {
	assetId: string;
	/** Optional local Godot resource path; web clients continue to load `url`. */
	assetPath?: string;
	name: string;
  url: string;
  resourceBaseUrl: string;
  format: "GLB" | "GLTF";
  origin: "En juego" | "Pack local";
}

export interface VillageLayoutEditorBuildingMeta {
  locked?: boolean;
  hidden?: boolean;
  note?: string;
  foundation?: "none" | "stone" | "wood";
  entrySide?: "north" | "south" | "east" | "west";
  interiorLights?: VillageLayoutInteriorLight[];
}

export interface VillageLayoutTerrain {
  resolution: number;
  /** Height offsets in world units, stored row-major. */
  heights: number[];
  /** Indices into VILLAGE_TERRAIN_MATERIALS, stored row-major. */
  materials: number[];
}

export interface VillageLayoutVirtualBuilding {
  id: string;
  type: BuildingType;
  level: number;
  positionX: number;
  positionY: number;
  anchor: VillageLayoutAnchor;
  modelSelection?: VillageLayoutModelSelection;
}

export interface VillageLayoutEditorData {
  buildings?: Record<string, VillageLayoutEditorBuildingMeta>;
  virtualBuildings?: VillageLayoutVirtualBuilding[];
  /** Global visual scale applied to people walking around the village. */
  walkerScale?: number;
  lastSelected?: string | null;
  camera?: { x: number; y: number; zoom: number };
  cameraPreset?: "overview" | "city" | "detail";
  showGrid?: boolean;
  showSafeAreas?: boolean;
  snapToGrid?: boolean;
  snapToRoads?: boolean;
  snapToBuildings?: boolean;
  snapToObjects?: boolean;
  lightingPreview?: VillageLightingPreview;
  lightingPreviewHour?: number;
  /** Persisted custom positions for the four movable village night lamps. */
  lampPositions?: Record<string, VillageLayoutPoint>;
  /** Saved scale and yaw for the four movable village night lamps. */
  lampTransforms?: Record<string, { scale: number; rotation: number }>;
  suppressedGeneratedObjectIds?: string[];
  layers?: { buildings?: boolean; roads?: boolean; decorations?: boolean; terrain?: boolean; lighting?: boolean; npcSpawns?: boolean; effects?: boolean };
}

export interface VillageLayoutData {
  version: number;
  /** PostgreSQL publication revision; unlike `version`, this changes per save. */
  revision: number;
  backgroundAssetPath: string;
  referenceWidth: number;
  referenceHeight: number;
  anchors: Record<string, VillageLayoutAnchor>;
  roads: VillageLayoutRoad[];
  decorations: VillageLayoutDecoration[];
  /** Stable scene identity for authored props and lamps; legacy projections remain readable. */
  sceneObjects: VillageSceneObject[];
  wall: VillageLayoutWall;
  plaza: VillageLayoutPlaza;
  modelSelections?: Record<string, VillageLayoutModelSelection>;
  /** Optional visual model override for a specific rendered building tier (1-5). */
  modelSelectionsByLevel?: Record<string, Record<string, VillageLayoutModelSelection>>;
  /** Appearance overrides are keyed by faction while placement remains shared. */
  modelSelectionsByRace?: Record<string, Record<string, VillageLayoutModelSelection>>;
  modelSelectionsByRaceAndLevel?: Record<string, Record<string, Record<string, VillageLayoutModelSelection>>>;
  lighting?: VillageLayoutLighting;
  terrain?: VillageLayoutTerrain;
  editor?: VillageLayoutEditorData;
}

const DEFAULT_LAYOUT: VillageLayoutData = {
  version: 4,
  revision: 0,
  backgroundAssetPath: "/assets/backgrounds/village-fullscreen.webp",
  referenceWidth: 1672,
  referenceHeight: 941,
  anchors: {},
  roads: [],
  decorations: [],
  sceneObjects: [],
  terrain: {
    resolution: VILLAGE_TERRAIN_RESOLUTION,
    heights: Array(VILLAGE_TERRAIN_RESOLUTION ** 2).fill(0),
    materials: Array(VILLAGE_TERRAIN_RESOLUTION ** 2).fill(0),
  },
  wall: { enabled: true, clearanceX: 1.4, clearanceZ: 1.3, gateSide: "south" },
  lighting: { sunIntensity: 1, ambientIntensity: 1, windowIntensity: 1, lanternIntensity: 1, shadows: true },
  plaza: { enabled: false, size: 1 },
  editor: {
    buildings: {},
    lastSelected: null,
    walkerScale: 0.75,
    showGrid: true,
    showSafeAreas: true,
    snapToGrid: false,
    lightingPreview: "real-time",
    lightingPreviewHour: 12,
  },
};

const ISO_MAP_SIZE = 24;
const ISO_TILE_W = 36;
const ISO_TILE_H = 18;

export function getVillageTileKey(tileX: number, tileY: number) {
  return `${tileX}:${tileY}`;
}

export function getVillageVisualTier(level: number) {
  return Math.max(1, Math.min(5, Math.ceil(Math.max(1, level) / 5)));
}

function isVercelBlobUrl(value: string) {
  try {
    const url = new URL(value);
    return url.protocol === "https:" && /^[a-z0-9-]+\.public\.blob\.vercel-storage\.com$/i.test(url.hostname);
  } catch { return false; }
}

export function resolveVillageRenderableBuildings<T extends { id: string; type: BuildingType; level: number; positionX: number; positionY: number; createdAt?: string; upgradedAt?: string }>(inputBuildings: T[]) {
  const sorted = [...inputBuildings].sort((a, b) => {
    const aTime = new Date(a.upgradedAt ?? a.createdAt ?? 0).getTime();
    const bTime = new Date(b.upgradedAt ?? b.createdAt ?? 0).getTime();
    if (aTime === bTime) return b.level - a.level;
    return bTime - aTime;
  });
  const occupied = new Set<string>();
  const chosen: T[] = [];
  const seenIds = new Set<string>();
  const starterPositions = new Map(STARTER_BUILDING_LAYOUT.map(({ type, x, y }) => [type, { x, y }]));
  const footprintAt = (building: T, positionX = building.positionX, positionY = building.positionY) => {
    const size = BUILDING_SIZES[building.type] ?? { w: 1, h: 1 };
    const tiles: string[] = [];
    for (let dx = 0; dx < size.w; dx++) {
      for (let dy = 0; dy < size.h; dy++) {
        const x = positionX + dx;
        const y = positionY + dy;
        if (x < 0 || y < 0 || x >= ISO_MAP_SIZE || y >= ISO_MAP_SIZE) continue;
        tiles.push(`${x}:${y}`);
      }
    }
    return tiles;
  };
  for (const building of sorted) {
    // Bad legacy snapshots and editor imports can repeat a record ID. A
    // duplicate ID cannot be selected or moved independently, so render it
    // once instead of producing two models that look like a drag copy.
    if (seenIds.has(building.id)) continue;
    seenIds.add(building.id);

    // Older race-created cities stored every race bonus building at (0, 0).
    // Use the normal starter slot for those upgraded buildings so the editor
    // and village show the complete faction-specific city in the right places.
    const legacyRaceStart = building.positionX === 0 && building.positionY === 0 && building.level > 1
      ? starterPositions.get(building.type)
      : undefined;
    let renderableBuilding = legacyRaceStart
      ? { ...building, positionX: legacyRaceStart.x, positionY: legacyRaceStart.y }
      : building;
    let tiles = footprintAt(renderableBuilding);
    if (tiles.length > 0 && tiles.some((tile) => occupied.has(tile))) {
      const size = BUILDING_SIZES[building.type] ?? { w: 1, h: 1 };
      const preferred = starterPositions.get(building.type) ?? { x: building.positionX, y: building.positionY };
      const candidates: Array<{ x: number; y: number }> = [{ ...preferred }];
      for (let y = 0; y <= ISO_MAP_SIZE - size.h; y++) {
        for (let x = 0; x <= ISO_MAP_SIZE - size.w; x++) candidates.push({ x, y });
      }
      candidates.sort((a, b) => {
        const distanceA = Math.abs(a.x - preferred.x) + Math.abs(a.y - preferred.y);
        const distanceB = Math.abs(b.x - preferred.x) + Math.abs(b.y - preferred.y);
        return distanceA - distanceB || a.y - b.y || a.x - b.x;
      });
      const freePosition = candidates.find((position) => {
        const candidateTiles = footprintAt(building, position.x, position.y);
        return candidateTiles.length === size.w * size.h && !candidateTiles.some((tile) => occupied.has(tile));
      });
      if (!freePosition) continue;
      renderableBuilding = { ...building, positionX: freePosition.x, positionY: freePosition.y };
      tiles = footprintAt(renderableBuilding);
    }
    tiles.forEach((tile) => occupied.add(tile));
    chosen.push(renderableBuilding);
  }
  return chosen.sort((a, b) => (a.positionY - b.positionY) || (a.positionX - b.positionX));
}

export function normalizeVillageLayout(input?: Partial<VillageLayoutData> | null): VillageLayoutData {
  const referenceWidth = Number(input?.referenceWidth);
  const referenceHeight = Number(input?.referenceHeight);
  const editor = input?.editor && typeof input.editor === "object" ? input.editor : {};
  const lightingInput = input?.lighting && typeof input.lighting === "object" ? input.lighting : DEFAULT_LAYOUT.lighting!;
  const roads: VillageLayoutRoad[] = Array.isArray(input?.roads) ? input.roads.flatMap((road, index) => {
    if (!road || typeof road !== "object" || !Array.isArray(road.points)) return [];
    const points = road.points.flatMap((point) => {
      const x = Number(point?.x);
      const z = Number(point?.z);
      return Number.isFinite(x) && Number.isFinite(z)
        ? [{ x: Math.min(1, Math.max(0, x)), z: Math.min(1, Math.max(0, z)) }]
        : [];
    }).slice(0, 64);
    if (points.length < 2) return [];
    const kind: VillageRoadKind = road.kind === "main" || road.kind === "trail" ? road.kind : "secondary";
    const material: VillageRoadMaterial = road.material === "stone" || road.material === "cobble" ? road.material : "dirt";
    return [{
      id: typeof road.id === "string" && road.id.length ? road.id : `road-${index + 1}`,
      kind,
      material,
      width: Math.min(3, Math.max(0.35, Number.isFinite(Number(road.width)) ? Number(road.width) : 0.8)),
      points,
      source: road.source === "generated" ? "generated" as const : "manual" as const,
      locked: Boolean(road.locked),
    }];
  }) : DEFAULT_LAYOUT.roads;
  const decorationAssets = new Set<VillageDecorationAsset>(["barrel", "crate", "cart", "well", "house", "garden", "tree", "bush"]);
  const decorations = Array.isArray(input?.decorations) ? input.decorations.flatMap((item, index) => {
    if (!item || typeof item !== "object" || !decorationAssets.has(item.asset)) return [];
    const x = Number(item.x);
    const z = Number(item.z);
    if (!Number.isFinite(x) || !Number.isFinite(z)) return [];
    return [{
      id: typeof item.id === "string" && item.id.length ? item.id : `decoration-${index + 1}`,
      asset: item.asset,
      x: Math.min(1, Math.max(0, x)),
      z: Math.min(1, Math.max(0, z)),
      scale: Math.min(2.5, Math.max(0.25, Number.isFinite(Number(item.scale)) ? Number(item.scale) : 1)),
      rotation: Number.isFinite(Number(item.rotation)) ? Number(item.rotation) : 0,
      locked: Boolean(item.locked),
    }];
  }) : DEFAULT_LAYOUT.decorations;
  const wallInput = input?.wall && typeof input.wall === "object" ? input.wall : DEFAULT_LAYOUT.wall;
  const gateSide = wallInput.gateSide === "north" || wallInput.gateSide === "east" || wallInput.gateSide === "west" ? wallInput.gateSide : "south";
  const wallClearanceX = Math.min(6, Math.max(0.75, Number.isFinite(Number(wallInput.clearanceX)) ? Number(wallInput.clearanceX) : DEFAULT_LAYOUT.wall.clearanceX));
  const wallClearanceZ = Math.min(6, Math.max(0.75, Number.isFinite(Number(wallInput.clearanceZ)) ? Number(wallInput.clearanceZ) : DEFAULT_LAYOUT.wall.clearanceZ));
  const wallWidth = Number.isFinite(Number(wallInput.width))
    ? Math.min(VILLAGE_LAYOUT_WORLD_WIDTH - wallClearanceX * 2, Math.max(8, Number(wallInput.width)))
    : undefined;
  const wallDepth = Number.isFinite(Number(wallInput.depth))
    ? Math.min(VILLAGE_LAYOUT_WORLD_DEPTH - wallClearanceZ * 2, Math.max(6, Number(wallInput.depth)))
    : undefined;
  const plazaInput = input?.plaza && typeof input.plaza === "object" ? input.plaza : DEFAULT_LAYOUT.plaza;
  const modelSelections = input?.modelSelections && typeof input.modelSelections === "object"
    ? Object.fromEntries(Object.entries(input.modelSelections).flatMap(([tileKey, selection]) => {
      if (!selection || typeof selection !== "object") return [];
      if (selection.format !== "GLB" && selection.format !== "GLTF") return [];
      if (selection.origin !== "En juego" && selection.origin !== "Pack local") return [];
      if (typeof selection.assetId !== "string" || typeof selection.url !== "string" || typeof selection.resourceBaseUrl !== "string") return [];
      if (selection.origin === "En juego" && !selection.url.startsWith("/assets/village/") && !isVercelBlobUrl(selection.url)) return [];
      if (selection.origin === "Pack local" && !selection.url.startsWith("/api/dev/3d-assets?file=")) return [];
      if (selection.origin === "En juego" && !selection.resourceBaseUrl.startsWith("/assets/village/") && !isVercelBlobUrl(selection.resourceBaseUrl)) return [];
      if (selection.origin === "En juego" && isVercelBlobUrl(selection.url) !== isVercelBlobUrl(selection.resourceBaseUrl)) return [];
      if (selection.origin === "Pack local" && !selection.resourceBaseUrl.startsWith("/api/dev/3d-assets?file=")) return [];
      return [[tileKey, {
        assetId: selection.assetId.slice(0, 500),
        ...(typeof selection.assetPath === "string" ? { assetPath: selection.assetPath.slice(0, 2000) } : {}),
        name: typeof selection.name === "string" ? selection.name.slice(0, 180) : "Modelo 3D",
        url: selection.url.slice(0, 2000),
        resourceBaseUrl: selection.resourceBaseUrl.slice(0, 2000),
        format: selection.format,
        origin: selection.origin,
      } satisfies VillageLayoutModelSelection]];
    }))
    : undefined;
  const normalizeSelection = (selection: unknown): VillageLayoutModelSelection | null => {
    if (!selection || typeof selection !== "object") return null;
    const candidate = selection as Partial<VillageLayoutModelSelection>;
    if (candidate.format !== "GLB" && candidate.format !== "GLTF") return null;
    if (candidate.origin !== "En juego" && candidate.origin !== "Pack local") return null;
    if (typeof candidate.assetId !== "string" || typeof candidate.url !== "string" || typeof candidate.resourceBaseUrl !== "string") return null;
    if (candidate.origin === "En juego" && ((!candidate.url.startsWith("/assets/village/") && !isVercelBlobUrl(candidate.url)) || (!candidate.resourceBaseUrl.startsWith("/assets/village/") && !isVercelBlobUrl(candidate.resourceBaseUrl)))) return null;
    if (candidate.origin === "En juego" && isVercelBlobUrl(candidate.url) !== isVercelBlobUrl(candidate.resourceBaseUrl)) return null;
    if (candidate.origin === "Pack local" && (!candidate.url.startsWith("/api/dev/3d-assets?file=") || !candidate.resourceBaseUrl.startsWith("/api/dev/3d-assets?file="))) return null;
    return {
      assetId: candidate.assetId.slice(0, 500),
      ...(typeof candidate.assetPath === "string" ? { assetPath: candidate.assetPath.slice(0, 2000) } : {}),
      name: typeof candidate.name === "string" ? candidate.name.slice(0, 180) : "Modelo 3D",
      url: candidate.url.slice(0, 2000),
      resourceBaseUrl: candidate.resourceBaseUrl.slice(0, 2000),
      format: candidate.format,
      origin: candidate.origin,
    };
  };
  const modelSelectionsByLevel = input?.modelSelectionsByLevel && typeof input.modelSelectionsByLevel === "object"
    ? Object.fromEntries(Object.entries(input.modelSelectionsByLevel).flatMap(([tileKey, levels]) => {
      if (!levels || typeof levels !== "object") return [];
      const normalizedLevels = Object.fromEntries(Object.entries(levels).flatMap(([level, selection]) => {
        if (!/^[1-5]$/.test(level)) return [];
        const normalized = normalizeSelection(selection);
        return normalized ? [[level, normalized]] : [];
      }));
      return Object.keys(normalizedLevels).length ? [[tileKey, normalizedLevels]] : [];
    }))
    : undefined;
  const normalizeRaceSelections = (value: unknown, byLevel: boolean) => {
    if (!value || typeof value !== "object" || Array.isArray(value)) return undefined;
    const result: Record<string, Record<string, VillageLayoutModelSelection> | Record<string, Record<string, VillageLayoutModelSelection>>> = {};
    for (const [raceInput, buildings] of Object.entries(value)) {
      const race = raceInput.toUpperCase();
      if (!/^(HUMAN|ELF|ORC|DWARF)$/.test(race) || !buildings || typeof buildings !== "object" || Array.isArray(buildings)) continue;
      if (!byLevel) {
        result[race] = Object.fromEntries(Object.entries(buildings).flatMap(([tileKey, selection]) => {
          if (!/^\-?\d+:\-?\d+$/.test(tileKey)) return [];
          const normalized = normalizeSelection(selection);
          return normalized ? [[tileKey, normalized]] : [];
        }));
      } else {
        result[race] = Object.fromEntries(Object.entries(buildings).flatMap(([tileKey, levels]) => {
          if (!/^\-?\d+:\-?\d+$/.test(tileKey) || !levels || typeof levels !== "object" || Array.isArray(levels)) return [];
          const normalizedLevels = Object.fromEntries(Object.entries(levels).flatMap(([level, selection]) => {
            if (!/^[1-5]$/.test(level)) return [];
            const normalized = normalizeSelection(selection);
            return normalized ? [[level, normalized]] : [];
          }));
          return Object.keys(normalizedLevels).length ? [[tileKey, normalizedLevels]] : [];
        }));
      }
    }
    return result;
  };
  const modelSelectionsByRace = normalizeRaceSelections(input?.modelSelectionsByRace, false) as VillageLayoutData["modelSelectionsByRace"];
  const modelSelectionsByRaceAndLevel = normalizeRaceSelections(input?.modelSelectionsByRaceAndLevel, true) as VillageLayoutData["modelSelectionsByRaceAndLevel"];
  const normalizeInteriorLights = (value: unknown): VillageLayoutInteriorLight[] => Array.isArray(value)
    ? value.slice(0, 8).flatMap((item, index) => {
      if (!item || typeof item !== "object") return [];
      const light = item as Partial<VillageLayoutInteriorLight>;
      const color = typeof light.color === "string" && /^#[0-9a-f]{6}$/i.test(light.color) ? light.color : "#ffc56b";
      return [{
        id: typeof light.id === "string" && light.id.trim() ? light.id.slice(0, 100) : `interior-light-${index + 1}`,
        x: Math.min(1, Math.max(0, Number.isFinite(Number(light.x)) ? Number(light.x) : 0.5)),
        y: Math.min(1, Math.max(0, Number.isFinite(Number(light.y)) ? Number(light.y) : 0.55)),
        z: Math.min(1, Math.max(0, Number.isFinite(Number(light.z)) ? Number(light.z) : 0.5)),
        color,
        intensity: Math.min(8, Math.max(0.1, Number.isFinite(Number(light.intensity)) ? Number(light.intensity) : 2.2)),
        distance: Math.min(40, Math.max(1, Number.isFinite(Number(light.distance)) ? Number(light.distance) : 9)),
        alwaysOn: Boolean(light.alwaysOn),
      }];
    })
    : [];
  const editorBuildings = editor.buildings && typeof editor.buildings === "object"
    ? Object.fromEntries(Object.entries(editor.buildings).map(([tileKey, value]) => {
      const meta = value && typeof value === "object" ? value : {};
      return [tileKey, { ...meta, interiorLights: normalizeInteriorLights(meta.interiorLights) }];
    }))
    : {};
  const terrainInput = input?.terrain && typeof input.terrain === "object" ? input.terrain : DEFAULT_LAYOUT.terrain!;
  const terrainSize = VILLAGE_TERRAIN_RESOLUTION ** 2;
  const heights = Array.isArray(terrainInput.heights)
    ? Array.from({ length: terrainSize }, (_, index) => Math.min(2.5, Math.max(-2.5, Number.isFinite(Number(terrainInput.heights?.[index])) ? Number(terrainInput.heights?.[index]) : 0)))
    : [...DEFAULT_LAYOUT.terrain!.heights];
  const materials = Array.isArray(terrainInput.materials)
    ? Array.from({ length: terrainSize }, (_, index) => Math.min(VILLAGE_TERRAIN_MATERIALS.length - 1, Math.max(0, Math.floor(Number(terrainInput.materials?.[index]) || 0))))
    : [...DEFAULT_LAYOUT.terrain!.materials];
  const virtualBuildings = Array.isArray(editor.virtualBuildings) ? editor.virtualBuildings.flatMap((item, index) => {
    if (!item || typeof item !== "object" || typeof item.id !== "string" || !item.id.trim()) return [];
    if (!item.type || !BUILDING_SIZES[item.type as BuildingType] || !Number.isFinite(Number(item.level))) return [];
    const x = Number(item.anchor?.x);
    const y = Number(item.anchor?.y);
    if (!Number.isFinite(x) || !Number.isFinite(y)) return [];
    const positionX = Number(item.positionX);
    const positionY = Number(item.positionY);
    const modelSelection = normalizeSelection(item.modelSelection);
    return [{
      id: item.id.slice(0, 120) || `planning-building-${index + 1}`,
      type: item.type as BuildingType,
      level: Math.min(25, Math.max(1, Math.floor(Number(item.level)))),
      positionX: Number.isFinite(positionX) ? Math.min(-1, Math.max(-100000, Math.floor(positionX))) : -90000 - index,
      positionY: Number.isFinite(positionY) ? Math.min(-1, Math.max(-100000, Math.floor(positionY))) : -90000 - index,
      anchor: { x: Math.min(1, Math.max(0, x)), y: Math.min(1, Math.max(0, y)), scale: Math.min(3, Math.max(0.35, Number(item.anchor?.scale) || 1)), rotation: Number(item.anchor?.rotation) || 0 },
      ...(modelSelection ? { modelSelection } : {}),
    }];
  }).slice(0, 100) : [];
  const lampPositions = editor.lampPositions && typeof editor.lampPositions === "object"
    ? Object.fromEntries(Object.entries(editor.lampPositions).flatMap(([id, point]) => {
      const x = Number(point?.x);
      const z = Number(point?.z);
      return /^night-lamp-[0-3]$/.test(id) && Number.isFinite(x) && Number.isFinite(z)
        ? [[id, { x: Math.min(1, Math.max(0, x)), z: Math.min(1, Math.max(0, z)) }]]
        : [];
    }))
    : {};
  const lampTransforms = editor.lampTransforms && typeof editor.lampTransforms === "object"
    ? Object.fromEntries(Object.entries(editor.lampTransforms).flatMap(([id, transform]) => {
      if (!/^night-lamp-[0-3]$/.test(id) || !transform || typeof transform !== "object") return [];
      return [[id, {
        scale: Math.min(3, Math.max(0.25, Number.isFinite(Number(transform.scale)) ? Number(transform.scale) : 1)),
        rotation: Math.min(Math.PI * 100, Math.max(-Math.PI * 100, Number.isFinite(Number(transform.rotation)) ? Number(transform.rotation) : 0)),
      }]];
    }))
    : {};
  const suppliedSceneObjects = Array.isArray(input?.sceneObjects) ? input.sceneObjects : null;
  const sceneObjects: VillageSceneObject[] = suppliedSceneObjects
    ? suppliedSceneObjects.flatMap((item, index) => {
      if (!item || typeof item !== "object" || typeof item.id !== "string") return [];
      const x = Number(item.x); const z = Number(item.z);
      const supportedKind = item.kind === "decoration" || item.kind === "lamp" || item.kind === "npc_spawn" || item.kind === "ambient_effect";
      if (!Number.isFinite(x) || !Number.isFinite(z) || !supportedKind) return [];
      const effectTypes: VillageAmbientEffectType[] = ["smoke", "fireflies", "embers", "leaves", "mist"];
      if (item.kind === "npc_spawn" && item.npcType !== undefined && item.npcType !== "guard") return [];
      if (item.kind === "ambient_effect" && !effectTypes.includes(item.effectType as VillageAmbientEffectType)) return [];
      const asset = decorationAssets.has(item.asset as VillageDecorationAsset) ? item.asset as VillageDecorationAsset : undefined;
      const lightInput = item.light && typeof item.light === "object" ? item.light : undefined;
      const lightColor = typeof lightInput?.color === "string" && /^#[0-9a-f]{6}$/i.test(lightInput.color) ? lightInput.color : "#ffc56b";
      return [{
        id: item.id.slice(0, 160) || `scene-object-${index}`,
        kind: item.kind,
        ...(asset ? { asset } : {}),
        ...(typeof item.assetId === "string" ? { assetId: item.assetId.slice(0, 160) } : {}),
        ...(item.kind === "npc_spawn" ? { npcType: "guard" as const } : {}),
        ...(item.kind === "ambient_effect" ? {
          effectType: item.effectType as VillageAmbientEffectType,
          intensity: Math.min(2, Math.max(0.25, Number.isFinite(Number(item.intensity)) ? Number(item.intensity) : 1)),
        } : {}),
        x: Math.min(1, Math.max(0, x)), z: Math.min(1, Math.max(0, z)),
        scale: Math.min(3, Math.max(0.1, Number.isFinite(Number(item.scale)) ? Number(item.scale) : 1)),
        rotation: Number.isFinite(Number(item.rotation)) ? Number(item.rotation) : 0,
        source: item.source === "generated" ? "generated" : "manual",
        ...(typeof item.replacesGeneratedId === "string" ? { replacesGeneratedId: item.replacesGeneratedId.slice(0, 160) } : {}),
        locked: Boolean(item.locked),
        ...(item.kind === "lamp" ? { light: {
          color: lightColor,
          intensity: Math.min(8, Math.max(0.1, Number.isFinite(Number(lightInput?.intensity)) ? Number(lightInput?.intensity) : 2.4)),
          distance: Math.min(40, Math.max(1, Number.isFinite(Number(lightInput?.distance)) ? Number(lightInput?.distance) : 10)),
        } } : {}),
      }];
    })
    : [
      ...decorations.map((item) => ({ ...item, kind: "decoration" as const, source: item.id.startsWith("generated-") ? "generated" as const : "manual" as const, ...(item.id.startsWith("generated-") ? { replacesGeneratedId: item.id } : {}) })),
      ...Object.entries(lampPositions).map(([id, point]) => ({ id, kind: "lamp" as const, ...point, ...(lampTransforms[id] ?? { scale: 1, rotation: 0 }), source: "manual" as const, light: { color: "#ffc56b", intensity: 2.4, distance: 10 } })),
    ];
  const sceneDecorations = suppliedSceneObjects
    ? sceneObjects.filter((item): item is VillageSceneObject & { asset: VillageDecorationAsset } => item.kind === "decoration" && Boolean(item.asset))
      .map(({ id, asset, x, z, scale, rotation, locked }) => ({ id, asset, x, z, scale, rotation, locked }))
    : decorations;
  const normalizedLampPositions = suppliedSceneObjects
    ? Object.fromEntries(sceneObjects.filter((item) => item.kind === "lamp").map(({ id, x, z }) => [id, { x, z }]))
    : lampPositions;
  const normalizedLampTransforms = suppliedSceneObjects
    ? Object.fromEntries(sceneObjects.filter((item) => item.kind === "lamp").map(({ id, scale, rotation }) => [id, { scale, rotation }]))
    : lampTransforms;
  const suppressedGeneratedObjectIds = Array.isArray(editor.suppressedGeneratedObjectIds)
    ? [...new Set(editor.suppressedGeneratedObjectIds.filter((id): id is string => typeof id === "string" && /^generated-[a-z0-9_-]{1,120}$/i.test(id)))].slice(0, 500)
    : [];
  return {
    version: 4,
    revision: Math.max(0, Math.floor(Number.isFinite(Number(input?.revision)) ? Number(input?.revision) : 0)),
    backgroundAssetPath: typeof input?.backgroundAssetPath === "string" && input.backgroundAssetPath.trim().length > 0
      ? input.backgroundAssetPath
      : DEFAULT_LAYOUT.backgroundAssetPath,
    referenceWidth: Number.isFinite(referenceWidth) && referenceWidth > 32 ? referenceWidth : DEFAULT_LAYOUT.referenceWidth,
    referenceHeight: Number.isFinite(referenceHeight) && referenceHeight > 32 ? referenceHeight : DEFAULT_LAYOUT.referenceHeight,
    anchors: input?.anchors && typeof input.anchors === "object" ? input.anchors : DEFAULT_LAYOUT.anchors,
    roads,
    decorations: sceneDecorations,
    sceneObjects,
    terrain: { resolution: VILLAGE_TERRAIN_RESOLUTION, heights, materials },
    wall: {
      enabled: typeof wallInput.enabled === "boolean" ? wallInput.enabled : DEFAULT_LAYOUT.wall.enabled,
      clearanceX: wallClearanceX,
      clearanceZ: wallClearanceZ,
      ...(wallWidth === undefined ? {} : { width: wallWidth }),
      ...(wallDepth === undefined ? {} : { depth: wallDepth }),
      gateSide,
    },
    plaza: {
      enabled: typeof plazaInput.enabled === "boolean" ? plazaInput.enabled : DEFAULT_LAYOUT.plaza.enabled,
      size: Math.min(1.6, Math.max(0.65, Number.isFinite(Number(plazaInput.size)) ? Number(plazaInput.size) : DEFAULT_LAYOUT.plaza.size)),
    },
    modelSelections,
    modelSelectionsByLevel,
    modelSelectionsByRace,
    modelSelectionsByRaceAndLevel,
    lighting: {
      sunIntensity: Math.min(2, Math.max(0, Number.isFinite(Number(lightingInput.sunIntensity)) ? Number(lightingInput.sunIntensity) : 1)),
      ambientIntensity: Math.min(2, Math.max(0, Number.isFinite(Number(lightingInput.ambientIntensity)) ? Number(lightingInput.ambientIntensity) : 1)),
      windowIntensity: Math.min(3, Math.max(0, Number.isFinite(Number(lightingInput.windowIntensity)) ? Number(lightingInput.windowIntensity) : 1)),
      lanternIntensity: Math.min(3, Math.max(0, Number.isFinite(Number(lightingInput.lanternIntensity)) ? Number(lightingInput.lanternIntensity) : 1)),
      shadows: typeof lightingInput.shadows === "boolean" ? lightingInput.shadows : true,
    },
    editor: {
      buildings: editorBuildings,
      virtualBuildings,
      walkerScale: Math.min(2, Math.max(0.4, Number.isFinite(Number(editor.walkerScale)) ? Number(editor.walkerScale) : DEFAULT_LAYOUT.editor!.walkerScale!)),
      lastSelected: typeof editor.lastSelected === "string" ? editor.lastSelected : null,
      cameraPreset: editor.cameraPreset === "city" || editor.cameraPreset === "detail" ? editor.cameraPreset : "overview",
      showGrid: typeof editor.showGrid === "boolean" ? editor.showGrid : DEFAULT_LAYOUT.editor!.showGrid,
      showSafeAreas: typeof editor.showSafeAreas === "boolean" ? editor.showSafeAreas : DEFAULT_LAYOUT.editor!.showSafeAreas,
      snapToGrid: typeof editor.snapToGrid === "boolean" ? editor.snapToGrid : DEFAULT_LAYOUT.editor!.snapToGrid,
      snapToRoads: typeof editor.snapToRoads === "boolean" ? editor.snapToRoads : true,
      snapToBuildings: typeof editor.snapToBuildings === "boolean" ? editor.snapToBuildings : true,
      snapToObjects: typeof editor.snapToObjects === "boolean" ? editor.snapToObjects : true,
      lightingPreview: editor.lightingPreview === "day" || editor.lightingPreview === "night" || editor.lightingPreview === "custom" ? editor.lightingPreview : "real-time",
      lightingPreviewHour: Math.min(23.99, Math.max(0, Number.isFinite(Number(editor.lightingPreviewHour)) ? Number(editor.lightingPreviewHour) : 12)),
      lampPositions: normalizedLampPositions,
      lampTransforms: normalizedLampTransforms,
      suppressedGeneratedObjectIds,
      layers: {
        buildings: editor.layers?.buildings !== false,
        roads: editor.layers?.roads !== false,
        decorations: editor.layers?.decorations !== false,
        terrain: editor.layers?.terrain !== false,
        lighting: editor.layers?.lighting !== false,
        npcSpawns: editor.layers?.npcSpawns !== false,
        effects: editor.layers?.effects !== false,
      },
    },
  };
}

export function getVillageTerrainHeightOffset(layout: Pick<VillageLayoutData, "terrain">, x: number, z: number) {
  const terrain = layout.terrain;
  const resolution = terrain?.resolution ?? VILLAGE_TERRAIN_RESOLUTION;
  const heights = terrain?.heights;
  if (!heights?.length || resolution < 2) return 0;
  const fx = Math.min(1, Math.max(0, x)) * (resolution - 1);
  const fz = Math.min(1, Math.max(0, z)) * (resolution - 1);
  const x0 = Math.floor(fx); const z0 = Math.floor(fz);
  const x1 = Math.min(resolution - 1, x0 + 1); const z1 = Math.min(resolution - 1, z0 + 1);
  const tx = fx - x0; const tz = fz - z0;
  const at = (ix: number, iz: number) => heights[iz * resolution + ix] ?? 0;
  const top = at(x0, z0) * (1 - tx) + at(x1, z0) * tx;
  const bottom = at(x0, z1) * (1 - tx) + at(x1, z1) * tx;
  return top * (1 - tz) + bottom * tz;
}

export function getVillageTerrainMaterialAt(layout: Pick<VillageLayoutData, "terrain">, x: number, z: number): VillageTerrainMaterial {
  const terrain = layout.terrain;
  const resolution = terrain?.resolution ?? VILLAGE_TERRAIN_RESOLUTION;
  const materials = terrain?.materials;
  if (!materials?.length || resolution < 2) return "grass";
  const ix = Math.round(Math.min(1, Math.max(0, x)) * (resolution - 1));
  const iz = Math.round(Math.min(1, Math.max(0, z)) * (resolution - 1));
  return VILLAGE_TERRAIN_MATERIALS[materials[iz * resolution + ix] ?? 0] ?? "grass";
}

export function getVillageWorldPosition(layout: VillageLayoutData, anchor: VillageLayoutAnchor, worldScale = 1) {
  return {
    x: anchor.x * layout.referenceWidth * worldScale - (layout.referenceWidth * worldScale) / 2,
    y: anchor.y * layout.referenceHeight * worldScale - (layout.referenceHeight * worldScale) / 2,
  };
}

export function getVillageAnchorFromWorld(layout: VillageLayoutData, x: number, y: number, worldScale = 1): VillageLayoutAnchor {
  const worldWidth = layout.referenceWidth * worldScale;
  const worldHeight = layout.referenceHeight * worldScale;
  return {
    x: Math.min(1, Math.max(0, (x + worldWidth / 2) / worldWidth)),
    y: Math.min(1, Math.max(0, (y + worldHeight / 2) / worldHeight)),
  };
}

export function getDefaultVillageAnchor(
  layout: Pick<VillageLayoutData, "referenceWidth" | "referenceHeight">,
  tileX: number,
  tileY: number,
  buildingType: BuildingType
): VillageLayoutAnchor {
  const size = BUILDING_SIZES[buildingType] ?? { w: 1, h: 1 };
  const centerX = (ISO_MAP_SIZE * ISO_TILE_W) / 2;
  const isoX = (tileX - tileY) * (ISO_TILE_W / 2) + centerX;
  const isoY = (tileX + tileY) * (ISO_TILE_H / 2) + 36;
  const footprintWidth = Math.max(44, (size.w + size.h) * (ISO_TILE_W / 2));
  const footprintHeight = Math.max(28, (size.w + size.h) * (ISO_TILE_H / 2));

  return {
    x: (isoX - footprintWidth / 2) / layout.referenceWidth,
    y: (isoY - footprintHeight / 2 - 18) / layout.referenceHeight,
    scale: 1,
  };
}

export function resolveVillageAnchor(
  layout: VillageLayoutData,
  tileX: number,
  tileY: number,
  buildingType: BuildingType
) {
  return layout.anchors[getVillageTileKey(tileX, tileY)] ?? getDefaultVillageAnchor(layout, tileX, tileY, buildingType);
}

export function getVillageBuildingFrame(
  layout: VillageLayoutData,
  renderWidth: number,
  renderHeight: number,
  tileX: number,
  tileY: number,
  buildingType: BuildingType,
  worldScale = 1
) {
  const size = BUILDING_SIZES[buildingType] ?? { w: 1, h: 1 };
  const anchor = resolveVillageAnchor(layout, tileX, tileY, buildingType);
  const scale = anchor.scale ?? 1;
  const scaleX = renderWidth / layout.referenceWidth;
  const scaleY = renderHeight / layout.referenceHeight;
  const footprintWidth = (Math.max(44, (size.w + size.h) * (ISO_TILE_W / 2)) * scaleX) / worldScale;
  const footprintHeight = (Math.max(28, (size.w + size.h) * (ISO_TILE_H / 2)) * scaleY) / worldScale;
  const spriteScale = Math.min(3, Math.max(0.35, (0.72 + (size.w + size.h) * 0.08) * scale));
  const sceneSpriteScale = spriteScale * 0.72;
  const estimatedSpriteWidth = (96 * sceneSpriteScale * scaleX) / worldScale;
  const estimatedSpriteHeight = (96 * sceneSpriteScale * scaleY) / worldScale;
  const spriteLeft = anchor.x * renderWidth + footprintWidth / 2 - estimatedSpriteWidth / 2;
  const spriteTop = anchor.y * renderHeight + footprintHeight / 2 - estimatedSpriteHeight * 0.72;

  return {
    left: spriteLeft,
    top: spriteTop,
    width: estimatedSpriteWidth,
    height: estimatedSpriteHeight,
    zIndex: 10 + tileX + tileY,
    spriteScale,
    scale,
    anchorLeft: anchor.x * renderWidth,
    anchorTop: anchor.y * renderHeight,
    footprintWidth,
    footprintHeight,
  };
}
