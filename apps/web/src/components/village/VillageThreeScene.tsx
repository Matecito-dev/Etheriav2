"use client";

import { memo, useCallback, useEffect, useMemo, useRef, useState } from "react";
import * as THREE from "three";
import { GLTFLoader, type GLTF } from "three/addons/loaders/GLTFLoader.js";
import { OrbitControls } from "three/addons/controls/OrbitControls.js";
import { clone as cloneSkeleton } from "three/addons/utils/SkeletonUtils.js";
import { STARTER_BUILDING_LAYOUT, createHeraldrySvg, type BuildingType, type BuildQueue } from "@etheria/shared";
import { BUILDING_INFO } from "@/lib/constants";
import {
  getVillageVisualTier,
  getVillageTileKey,
  getVillageTerrainHeightOffset,
  VILLAGE_TERRAIN_MATERIALS,
  normalizeVillageLayout,
  resolveVillageAnchor,
  resolveVillageRenderableBuildings,
  type VillageLayoutAnchor,
  type VillageDecorationAsset,
  type VillageLayoutData,
  type VillageLayoutInteriorLight,
  type VillageLayoutModelSelection,
  type VillageRoadKind,
  type VillageRoadMaterial,
} from "@/lib/villageLayout";
import { useI18n } from "@/i18n";
import { useGameStore } from "@/stores/gameStore";
import { useHeraldryStore } from "@/stores/heraldryStore";
import {
  findSafeVillagePath,
  villageNavigationRadius,
  type VillageNavigationBounds,
  type VillageRoadNode,
} from "./villageRoadNetwork";
import {
  playVillageBuildingAccent,
  playVillageConstructionStep,
  setVillageAudioListener,
  setVillageAudioZoom,
  startVillageAmbience,
  updateVillageConstructionSite,
} from "@/lib/VillageAmbience";
import { generateVillageDecorations } from "./villageGenerator";

interface VillageBuilding {
  id: string;
  type: BuildingType;
  level: number;
  positionX: number;
  positionY: number;
  displayName?: string;
  cityId?: string;
  createdAt?: string;
  upgradedAt?: string;
}

interface Props {
  layout: VillageLayoutData;
  buildings: VillageBuilding[];
  cityId?: string | null;
  race?: string | null;
  selectedBuildingId: string | null;
  onSelectBuilding: (id: string, additive?: boolean) => void;
  selectedDecorationId?: string | null;
  onSelectDecoration?: (payload: { id: string; asset?: VillageDecorationAsset; point?: { x: number; z: number }; scale?: number; rotation?: number; additive?: boolean }) => void;
  onDecorationPositionChange?: (payload: { id: string; point: { x: number; z: number }; asset?: VillageDecorationAsset; scale?: number; rotation?: number; mode?: "translate" | "rotate" | "scale" }) => void;
  interactionsDisabled?: boolean;
  editorMode?: boolean;
  editorTool?: "buildings" | "roads" | "decorations" | "terrain";
  showEditorGrid?: boolean;
  showEditorSafeAreas?: boolean;
  snapEditorToGrid?: boolean;
  editorTransformMode?: "translate" | "rotate" | "scale";
  editorLayerVisibility?: { buildings: boolean; roads: boolean; decorations: boolean; terrain: boolean; lighting: boolean };
  cameraPreset?: "overview" | "city" | "detail";
  modelOverrides?: Record<string, VillageLayoutModelSelection>;
  onAnchorChange?: (payload: { tileKey: string; anchor: VillageLayoutAnchor }) => void;
  onEditorGroundClick?: (point: { x: number; z: number }) => void;
  editorBrushActive?: boolean;
  onEditorBrushStroke?: (points: Array<{ x: number; z: number }>) => void;
  onRoadPointChange?: (payload: { roadId: string; pointIndex: number; point: { x: number; z: number } }) => void;
}

type ServerClockRuntime = {
  serverEpochMs: number;
  timeZone: string;
  utcOffsetMinutes: number;
  syncedAtPerformance: number;
};

function serverLocalHour(clock: ServerClockRuntime | null, allowEditorLocalFallback: boolean) {
  if (!clock) {
    if (!allowEditorLocalFallback) return 12;
    const local = new Date();
    return local.getHours() + local.getMinutes() / 60 + local.getSeconds() / 3600;
  }
  const elapsed = Math.max(0, performance.now() - clock.syncedAtPerformance);
  const timestamp = clock.serverEpochMs + elapsed;
  if (clock.timeZone) {
    try {
      const parts = new Intl.DateTimeFormat("en-GB", {
        timeZone: clock.timeZone,
        hour: "2-digit",
        minute: "2-digit",
        second: "2-digit",
        hourCycle: "h23",
      }).formatToParts(new Date(timestamp));
      const value = (type: string) => Number(parts.find((part) => part.type === type)?.value ?? 0);
      return value("hour") + value("minute") / 60 + value("second") / 3600;
    } catch {
      // Use the transmitted UTC offset if this runtime lacks the IANA zone.
    }
  }
  const shiftedUtc = new Date(timestamp + clock.utcOffsetMinutes * 60_000);
  return shiftedUtc.getUTCHours() + shiftedUtc.getUTCMinutes() / 60 + shiftedUtc.getUTCSeconds() / 3600;
}

type ModelFamily = "buildings" | "props" | "nature" | "tiles" | "modular" | "quaterniusNature";
type ModelRef = { family: ModelFamily; name: string; color?: string };

const ASSET_ROOT = "/assets/village/kaykit-medieval-hex/gltf";
const MODULAR_ASSET_ROOT = "/assets/village/quaternius-medieval-modular/glTF";
const QUATERNIUS_NATURE_ROOT = "/assets/village/quaternius-stylized-nature/glTF";
const VILLAGE_WORKER_MODEL = "/assets/village/kaykit-adventurers/Knight.glb";
const VILLAGE_WALKER_MODELS = [
  "/assets/village/kaykit-adventurers/Knight.glb",
];
const COLORS = ["blue", "green", "red", "yellow"] as const;
// The settlement has a wider, shallower playing area so its buildings and
// roads read as a town plan instead of a tall cluster.
const WORLD_WIDTH = 52;
const VILLAGE_LAYOUT_X_SCALE = 0.82;
const WORLD_DEPTH = WORLD_WIDTH * (941 / 1672) * 0.76;
const BASE_CAMERA_HEIGHT = 17.5;
const MAX_CAMERA_ZOOM = 1.48;
const MIN_CAMERA_ZOOM = 0.24;
const VILLAGE_FIT_SCALE = 0.92;
const TERRAIN_SIZE = 360;
const CAMERA_POLAR = 0.78;
const GROUND_DEPTH = WORLD_DEPTH / Math.cos(CAMERA_POLAR);
function cameraHeightForAspect(aspect: number) {
  if (aspect < 0.8) return 20.5;
  if (aspect > 2.15) return 16.5;
  return BASE_CAMERA_HEIGHT;
}

function villageFrame(layout?: VillageLayoutData, buildings?: VillageBuilding[]) {
  if (!layout || !buildings?.length) {
    const width = WORLD_WIDTH + 3.6;
    return { x: 0, z: 0, width, fitWidth: width, projectedHeight: GROUND_DEPTH * Math.cos(CAMERA_POLAR) + 5.8 };
  }
  const positions = buildings.map((building) => worldPosition(layout, building));
  const minX = Math.min(...positions.map((position) => position.x));
  const maxX = Math.max(...positions.map((position) => position.x));
  const minZ = Math.min(...positions.map((position) => position.z));
  const maxZ = Math.max(...positions.map((position) => position.z));
  const townHall = buildings.find((building) => building.type === "TOWN_HALL");
  const focus = townHall ? worldPosition(layout, townHall) : null;
  const width = maxX - minX + 7.2;
  return {
    x: focus?.x ?? (minX + maxX) / 2,
    z: focus?.z ?? (minZ + maxZ) / 2,
    width,
    // Keep the camera fit based on the previous wider layout. This preserves
    // the buildings' apparent size while the perimeter moves inward.
    fitWidth: (maxX - minX) / VILLAGE_LAYOUT_X_SCALE + 7.2,
    projectedHeight: (maxZ - minZ + 4.8) * Math.cos(CAMERA_POLAR) + 7,
  };
}

function sceneZoom(aspect: number, layout?: VillageLayoutData, buildings?: VillageBuilding[]) {
  const cameraHeight = cameraHeightForAspect(aspect);
  // Leave a small breathing margin around the settlement, especially on wide
  // screens where the previous fit made the city feel stretched edge to edge.
  const frame = villageFrame(layout, buildings);
  const widthFit = (cameraHeight * aspect) / frame.fitWidth;
  const heightFit = cameraHeight / frame.projectedHeight;
  return Math.max(MIN_CAMERA_ZOOM, Math.min(MAX_CAMERA_ZOOM, widthFit, heightFit) * VILLAGE_FIT_SCALE);
}

function initialSceneZoom(aspect: number, layout?: VillageLayoutData, buildings?: VillageBuilding[]) {
  // Start with a little side margin while keeping the whole village visible.
  return sceneZoom(aspect, layout, buildings);
}
const CONSTRUCTION_PHASES = [
  { limit: 0.15, label: "Cimientos", sound: "foundation" },
  { limit: 0.45, label: "Estructura", sound: "frame" },
  { limit: 0.75, label: "Paredes", sound: "structure" },
  { limit: 0.95, label: "Techo", sound: "roof" },
  { limit: 1, label: "Acabados", sound: "finishing" },
] as const;

const BUILDING_PROGRESS: Record<BuildingType, readonly string[]> = {
  TOWN_HALL: ["building_castle", "building_castle", "building_castle", "building_castle", "building_castle"],
  GOLD_MINE: ["building_mine", "building_mine", "building_mine", "building_mine", "building_mine"],
  LUMBER_MILL: ["building_lumbermill", "building_lumbermill", "building_lumbermill", "building_watermill", "building_watermill"],
  QUARRY: ["building_mine", "building_mine", "building_mine", "building_mine", "building_mine"],
  FARM: ["building_well", "building_home_A", "building_windmill", "building_windmill", "building_windmill"],
  // Keep the barracks recognizable at the first visual tier too. The small
  // archery range was easy to mistake for a missing building, especially for
  // the Orc starting city where this building begins at level two.
  BARRACKS: ["building_barracks", "building_barracks", "building_barracks", "building_barracks", "building_castle"],
  STABLE: ["building_home_A", "building_home_B", "building_home_B", "building_home_B", "building_home_B"],
  ALLIANCE_CENTER: ["building_church", "building_church", "building_church", "building_church", "building_castle"],
  LIBRARY: ["building_home_A", "building_home_B", "building_church", "building_church", "building_church"],
  STORAGE: ["building_home_A", "building_market", "building_blacksmith", "building_blacksmith", "building_market"],
  TOWER: ["building_tower_base", "building_tower_A", "building_tower_B", "building_tower_catapult", "building_castle"],
  MARKET: ["building_market", "building_market", "building_market", "building_tavern", "building_tavern"],
};

const MODEL_CACHE = new Map<string, Promise<THREE.Group>>();
const MODEL_LOADER = new GLTFLoader();
let walkerModelsPromise: Promise<Array<GLTF | null>> | null = null;
let workerModelPromise: Promise<GLTF> | null = null;
const EDITOR_DECORATION_PICK_GEOMETRY = new THREE.CylinderGeometry(1, 1, 1, 12);
const EDITOR_DECORATION_PICK_MATERIAL = new THREE.MeshBasicMaterial({
  color: 0xffffff,
  transparent: true,
  opacity: 0,
  colorWrite: false,
  depthWrite: false,
  side: THREE.DoubleSide,
});

function loadWalkerModels() {
  walkerModelsPromise ??= Promise.all([
    loadWorkerModel().catch((error) => {
      console.warn(`[Village3D] No se pudo cargar el modelo de patrulla ${VILLAGE_WALKER_MODELS[0]}.`, error);
      return null;
    }),
  ]);
  return walkerModelsPromise;
}

function loadWorkerModel() {
  workerModelPromise ??= MODEL_LOADER.loadAsync(VILLAGE_WORKER_MODEL).catch((error) => {
    workerModelPromise = null;
    throw error;
  });
  return workerModelPromise;
}
const BUILDING_FOUNDATION_GEOMETRY = new THREE.CylinderGeometry(0.48, 0.55, 0.035, 12);
const BUILDING_FOUNDATION_MATERIAL = new THREE.MeshStandardMaterial({ color: 0x555b40, roughness: 0.99 });
const NEUTRAL_BUILDINGS = new Set([
  "building_bridge_A", "building_bridge_B", "building_destroyed", "building_dirt", "building_grain",
  "building_scaffolding", "building_stage_A", "building_stage_B", "building_stage_C",
  "fence_stone_straight_gate", "fence_stone_straight", "fence_wood_straight_gate", "fence_wood_straight",
  "projectile_catapult", "wall_corner_A_gate", "wall_corner_A_inside", "wall_corner_A_outside",
  "wall_corner_B_inside", "wall_corner_B_outside", "wall_straight_gate", "wall_straight",
]);

function modelPath(ref: ModelRef) {
  if (ref.family === "modular") return `${MODULAR_ASSET_ROOT}/${ref.name}.gltf`;
  if (ref.family === "quaterniusNature") return `${QUATERNIUS_NATURE_ROOT}/${ref.name}.gltf`;
  if (ref.family === "buildings") {
    if (NEUTRAL_BUILDINGS.has(ref.name)) return `${ASSET_ROOT}/buildings/neutral/${ref.name}.gltf`;
    const color = ref.color ?? "blue";
    return `${ASSET_ROOT}/buildings/${color}/${ref.name}_${color}.gltf`;
  }
  if (ref.family === "props") return `${ASSET_ROOT}/decoration/props/${ref.name}.gltf`;
  if (ref.family === "nature") return `${ASSET_ROOT}/decoration/nature/${ref.name}.gltf`;
  return `${ASSET_ROOT}/tiles/base/${ref.name}.gltf`;
}

function loadModel(ref: ModelRef) {
  const url = modelPath(ref);
  let pending = MODEL_CACHE.get(url);
  if (!pending) {
    pending = MODEL_LOADER.loadAsync(url).then((gltf) => gltf.scene).catch((error) => {
      MODEL_CACHE.delete(url);
      throw error;
    });
    MODEL_CACHE.set(url, pending);
  }
  return pending;
}

const CATALOG_MODEL_CACHE = new Map<string, Promise<THREE.Group>>();

function loadCatalogModel(selection: VillageLayoutModelSelection) {
  const cacheKey = `${selection.url}|${selection.resourceBaseUrl}`;
  let pending = CATALOG_MODEL_CACHE.get(cacheKey);
  if (!pending) {
    const loader = new GLTFLoader();
    loader.setResourcePath(selection.resourceBaseUrl);
    pending = loader.loadAsync(selection.url).then((gltf) => gltf.scene).catch((error) => {
      CATALOG_MODEL_CACHE.delete(cacheKey);
      throw error;
    });
    CATALOG_MODEL_CACHE.set(cacheKey, pending);
  }
  return pending;
}

function tintOrcBuilding(root: THREE.Object3D) {
  const gold = new THREE.Color(0xe1b642);
  root.traverse((node) => {
    if (!(node instanceof THREE.Mesh)) return;
    const recolor = (source: THREE.Material) => {
      const material = source.clone();
      if (material instanceof THREE.MeshStandardMaterial) {
        const name = material.name.toLowerCase();
        const hsl = { h: 0, s: 0, l: 0 };
        material.color.getHSL(hsl);
        if (/(roof|cloth|banner|flag|shield|accent|paint|trim)/.test(name)) material.color.lerp(gold, 0.72);
        else if (hsl.s > 0.3 && hsl.l > 0.12 && hsl.l < 0.88 && (hsl.h < 0.12 || (hsl.h > 0.2 && hsl.h < 0.75))) {
          hsl.h = 0.12;
          material.color.setHSL(hsl.h, Math.min(0.95, hsl.s), hsl.l);
        }
        material.needsUpdate = true;
      }
      return material;
    };
    node.material = Array.isArray(node.material) ? node.material.map(recolor) : recolor(node.material);
  });
}

function stableHash(value: string) {
  let hash = 2166136261;
  for (let i = 0; i < value.length; i++) {
    hash ^= value.charCodeAt(i);
    hash = Math.imul(hash, 16777619);
  }
  return hash >>> 0;
}

function createRandom(seed: number) {
  let state = seed >>> 0;
  return () => {
    state += 0x6d2b79f5;
    let value = state;
    value = Math.imul(value ^ (value >>> 15), value | 1);
    value ^= value + Math.imul(value ^ (value >>> 7), value | 61);
    return ((value ^ (value >>> 14)) >>> 0) / 0x1_0000_0000;
  };
}

function modelForBuilding(building: VillageBuilding, cityId: string, race: string | null) {
  const tier = getVillageVisualTier(building.level);
  const color = race?.toUpperCase() === "ORC" ? "yellow" : COLORS[stableHash(cityId) % COLORS.length];
  return { tier, color, model: BUILDING_PROGRESS[building.type][tier - 1] };
}

function setConstructionReveal(root: THREE.Object3D, progress: number) {
  root.traverse((node) => {
    const revealAt = node.userData.constructionReveal;
    if (typeof revealAt === "number") node.visible = progress >= revealAt;
  });
}

type NaturePlacement = { position: THREE.Vector3; rotationY: number; scale: number };
type NightVegetationMaterial = { material: THREE.MeshStandardMaterial; intensity: number };
type VillagePerformanceSample = {
  fps: number;
  targetFps: number;
  walkers: number;
  frameMs: number;
  drawCalls: number;
  triangles: number;
  geometries: number;
  textures: number;
  pixelRatio: number;
  jsHeapMb: number | null;
  sceneLoadMs: number | null;
};

function createInstancedNature(
  template: THREE.Group,
  placements: NaturePlacement[],
  nightMaterials?: NightVegetationMaterial[],
) {
  const root = new THREE.Group();
  if (!placements.length) return root;
  template.updateMatrixWorld(true);
  const parts: Array<{ mesh: THREE.Mesh; relativeMatrix: THREE.Matrix4 }> = [];
  template.traverse((node) => {
    if (node instanceof THREE.Mesh) parts.push({ mesh: node, relativeMatrix: node.matrixWorld.clone() });
  });
  const rotation = new THREE.Quaternion();
  const scale = new THREE.Vector3();
  const placementMatrix = new THREE.Matrix4();
  for (const { mesh, relativeMatrix } of parts) {
    const brighten = (source: THREE.Material) => {
      const material = source.clone();
      if (material instanceof THREE.MeshStandardMaterial) {
        material.color.lerp(new THREE.Color(0xdce7b9), 0.16);
        material.emissive.copy(material.color).multiplyScalar(0.08);
        const materialName = source.name.toLowerCase();
        const isFoliage = /leaf|leaves|flower|grass/.test(materialName);
        const isBark = /bark|trunk|wood/.test(materialName);
        if (isFoliage || isBark) {
          // Reuse the real albedo texture as a restrained night emission map.
          // This keeps foliage colors legible under moonlight without lighting rocks or terrain.
          material.emissive.set(0xffffff);
          material.emissiveMap = material.map;
          material.emissiveIntensity = 0;
          material.needsUpdate = true;
          nightMaterials?.push({ material, intensity: isFoliage ? 0.62 : 0.24 });
        }
      }
      return material;
    };
    const material = Array.isArray(mesh.material) ? mesh.material.map(brighten) : brighten(mesh.material);
    const instances = new THREE.InstancedMesh(mesh.geometry, material, placements.length);
    instances.instanceMatrix.setUsage(THREE.StaticDrawUsage);
    instances.castShadow = mesh.castShadow;
    instances.receiveShadow = mesh.receiveShadow;
    instances.userData.pickThrough = true;
    placements.forEach((placement, index) => {
      rotation.setFromEuler(new THREE.Euler(0, placement.rotationY, 0));
      scale.setScalar(placement.scale);
      placementMatrix.compose(placement.position, rotation, scale).multiply(relativeMatrix);
      instances.setMatrixAt(index, placementMatrix);
    });
    instances.instanceMatrix.needsUpdate = true;
    instances.computeBoundingBox();
    instances.computeBoundingSphere();
    root.add(instances);
  }
  root.userData.pickThrough = true;
  return root;
}

function disposeBuildingInstance(root: THREE.Object3D) {
  root.traverse((node) => {
    if (!(node instanceof THREE.Mesh)) return;
    if (node.geometry.userData.etheriaInstanceGeometry || node.geometry.userData.etheriaOwnedGeometry) node.geometry.dispose();
    const materials = Array.isArray(node.material) ? node.material : [node.material];
    for (const material of materials) {
      if (material.userData.etheriaOwnedMaterial) {
        for (const value of Object.values(material)) {
          if (value instanceof THREE.Texture && value.userData.etheriaOwnedTexture) value.dispose();
        }
      }
      if (material.userData.etheriaInstanceMaterial || material.userData.etheriaOwnedMaterial) material.dispose();
    }
  });
}

function worldPosition(layout: VillageLayoutData, building: VillageBuilding) {
  const anchor = resolveVillageAnchor(layout, building.positionX, building.positionY, building.type);
  const visualOffset = building.type === "GOLD_MINE" ? { x: -0.9, z: 0 } : { x: 0, z: 0 };
  return {
    x: ((anchor.x - 0.5) * WORLD_WIDTH + visualOffset.x) * VILLAGE_LAYOUT_X_SCALE,
    z: (anchor.y - 0.5) * GROUND_DEPTH + visualOffset.z,
  };
}

function snapEditorPosition(
  layout: VillageLayoutData,
  buildings: VillageBuilding[],
  candidate: { x: number; z: number },
  excludeDecorationId: string,
  snapToGrid: boolean,
) {
  const width = WORLD_WIDTH * VILLAGE_LAYOUT_X_SCALE;
  let { x, z } = candidate;
  const toNormalized = (value: number, span: number) => THREE.MathUtils.clamp(value / span + 0.5, 0, 1);
  if (snapToGrid) {
    x = (Math.round(toNormalized(x, width) * 24) / 24 - 0.5) * width;
    z = (Math.round(toNormalized(z, GROUND_DEPTH) * 24) / 24 - 0.5) * GROUND_DEPTH;
  }

  if (layout.editor?.snapToRoads !== false) {
    let nearest: { x: number; z: number; distance: number } | null = null;
    for (const road of layout.roads) {
      for (let index = 1; index < road.points.length; index++) {
        const from = road.points[index - 1]; const to = road.points[index];
        const ax = (from.x - 0.5) * width; const az = (from.z - 0.5) * GROUND_DEPTH;
        const bx = (to.x - 0.5) * width; const bz = (to.z - 0.5) * GROUND_DEPTH;
        const vx = bx - ax; const vz = bz - az;
        const amount = THREE.MathUtils.clamp(((x - ax) * vx + (z - az) * vz) / Math.max(0.001, vx * vx + vz * vz), 0, 1);
        const pointX = ax + vx * amount; const pointZ = az + vz * amount;
        const distance = Math.hypot(x - pointX, z - pointZ);
        if (!nearest || distance < nearest.distance) nearest = { x: pointX, z: pointZ, distance };
      }
    }
    if (nearest && nearest.distance < 0.65) { x = nearest.x; z = nearest.z; }
  }

  if (layout.editor?.snapToBuildings !== false) {
    let nearest: { x: number; z: number; distance: number; target: number } | null = null;
    for (const building of buildings) {
      const position = worldPosition(layout, building);
      const distance = Math.hypot(x - position.x, z - position.z);
      const target = villageNavigationRadius(building.type) * 0.68 + 0.62;
      if ((!nearest || distance < nearest.distance) && distance < target + 0.7) nearest = { ...position, distance, target };
    }
    if (nearest) {
      const dx = x - nearest.x; const dz = z - nearest.z; const length = Math.max(0.001, Math.hypot(dx, dz));
      x = nearest.x + dx / length * nearest.target;
      z = nearest.z + dz / length * nearest.target;
    }
  }

  if (layout.editor?.snapToObjects !== false) {
    const decorations = layout.decorations.filter((item) => item.id !== excludeDecorationId);
    let nearest: { x: number; z: number; distance: number } | null = null;
    for (const item of decorations) {
      const px = (item.x - 0.5) * width; const pz = (item.z - 0.5) * GROUND_DEPTH;
      const distance = Math.hypot(x - px, z - pz);
      if ((!nearest || distance < nearest.distance) && distance < 1.05) nearest = { x: px, z: pz, distance };
    }
    if (nearest) {
      const dx = x - nearest.x; const dz = z - nearest.z; const length = Math.max(0.001, Math.hypot(dx, dz));
      x = nearest.x + dx / length * 0.72;
      z = nearest.z + dz / length * 0.72;
    }
  }
  return {
    x: THREE.MathUtils.clamp(x, -width / 2, width / 2),
    z: THREE.MathUtils.clamp(z, -GROUND_DEPTH / 2, GROUND_DEPTH / 2),
  };
}

function queueProgress(queue: BuildQueue, now: number) {
  const start = Date.parse(queue.startedAt);
  const end = Date.parse(queue.completesAt);
  if (!Number.isFinite(start) || !Number.isFinite(end) || end <= start) return 0;
  return Math.max(0, Math.min(1, (now - start) / (end - start)));
}

function constructionPhase(progress: number) {
  return CONSTRUCTION_PHASES.find((phase) => progress < phase.limit) ?? CONSTRUCTION_PHASES[CONSTRUCTION_PHASES.length - 1];
}

function countdown(seconds: number) {
  if (seconds < 60) return `${seconds}s`;
  if (seconds < 3600) return `${Math.floor(seconds / 60)}m ${seconds % 60}s`;
  return `${Math.floor(seconds / 3600)}h ${Math.floor((seconds % 3600) / 60)}m`;
}

function makePlaque(text: string, options: { color?: string; compact?: boolean; plain?: boolean } = {}) {
  const canvas = document.createElement("canvas");
  canvas.width = 512;
  canvas.height = options.compact ? 72 : 96;
  const context = canvas.getContext("2d");
  if (!context) return null;
  context.clearRect(0, 0, canvas.width, canvas.height);
  const inset = options.compact ? 8 : 5;
  const radius = options.compact ? 12 : 15;
  const paint = (value: string) => {
    context.clearRect(0, 0, canvas.width, canvas.height);
    if (!options.plain) {
      context.beginPath();
      context.roundRect(inset, inset, canvas.width - inset * 2, canvas.height - inset * 2, radius);
      context.fillStyle = "rgba(8, 17, 15, 0.88)";
      context.fill();
      context.strokeStyle = options.color ?? "rgba(214, 169, 79, 0.9)";
      context.lineWidth = 4;
      context.stroke();
    }
    context.fillStyle = "#fff9e8";
    context.textAlign = "center";
    context.textBaseline = "middle";
    context.font = `700 ${options.compact ? 36 : options.plain ? 44 : 46}px Georgia, serif`;
    context.shadowColor = "rgba(0, 0, 0, 0.95)";
    context.shadowBlur = options.plain ? 8 : 0;
    context.fillText(value, canvas.width / 2, canvas.height / 2, canvas.width - 36);
    context.shadowBlur = 0;
  };
  paint(text);
  const texture = new THREE.CanvasTexture(canvas);
  texture.colorSpace = THREE.SRGBColorSpace;
  const sprite = new THREE.Sprite(new THREE.SpriteMaterial({ map: texture, transparent: true, depthTest: false, depthWrite: false }));
  sprite.scale.set(options.compact ? 1.85 : options.plain ? 2.35 : 3.4, options.compact ? 0.29 : options.plain ? 0.46 : 0.68, 1);
  sprite.renderOrder = 20;
  (sprite.userData as { drawText?: (value: string) => void }).drawText = (value: string) => {
    paint(value);
    texture.needsUpdate = true;
  };
  return sprite;
}

function makeHeraldryFlag(config: unknown, display: "city-banner" | "alliance-standard", instanceId: string) {
  const flag = new THREE.Group();
  flag.userData.pickThrough = true;
  const poleMaterial = new THREE.MeshStandardMaterial({ color: 0x47301c, roughness: 0.88 });
  poleMaterial.userData.etheriaOwnedMaterial = true;
  const poleGeometry = new THREE.CylinderGeometry(0.035, 0.045, 1.12, 6);
  poleGeometry.userData.etheriaOwnedGeometry = true;
  const pole = new THREE.Mesh(poleGeometry, poleMaterial);
  pole.position.y = 0.56;
  pole.castShadow = true;
  flag.add(pole);

  const svg = createHeraldrySvg(config, display, 128, instanceId);
  const imageUrl = `data:image/svg+xml;charset=utf-8,${encodeURIComponent(svg)}`;
  const texture = new THREE.TextureLoader().load(imageUrl);
  texture.colorSpace = THREE.SRGBColorSpace;
  texture.userData.etheriaOwnedTexture = true;
  const clothMaterial = new THREE.MeshStandardMaterial({ map: texture, roughness: 0.84, side: THREE.DoubleSide, transparent: true });
  clothMaterial.userData.etheriaOwnedMaterial = true;
  const clothGeometry = new THREE.PlaneGeometry(0.62, 0.72, 1, 5);
  clothGeometry.userData.etheriaOwnedGeometry = true;
  const cloth = new THREE.Mesh(clothGeometry, clothMaterial);
  cloth.position.set(0.32, 0.75, 0);
  cloth.castShadow = true;
  cloth.userData.pickThrough = true;
  flag.add(cloth);
  return flag;
}

function createMeadowTexture() {
  const canvas = document.createElement("canvas");
  canvas.width = 1024;
  canvas.height = 1024;
  const context = canvas.getContext("2d");
  if (!context) return null;
  const random = createRandom(0x37e7a);
  context.fillStyle = "#78934f";
  context.fillRect(0, 0, canvas.width, canvas.height);

  const patches = ["#91a85a", "#647d44", "#9cab60", "#7f984b"];
  for (let i = 0; i < 1300; i++) {
    const x = random() * canvas.width;
    const y = random() * canvas.height;
    const radius = 5 + random() * 45;
    context.globalAlpha = 0.08 + random() * 0.19;
    context.fillStyle = patches[Math.floor(random() * patches.length)];
    context.beginPath();
    context.ellipse(x, y, radius * 1.6, radius, random() * Math.PI, 0, Math.PI * 2);
    context.fill();
  }
  const blades = ["#a3b66b", "#405b37", "#82995a", "#657d45"];
  for (let i = 0; i < 9500; i++) {
    const x = random() * canvas.width;
    const y = random() * canvas.height;
    const length = 2 + random() * 8;
    context.globalAlpha = 0.25 + random() * 0.28;
    context.strokeStyle = blades[Math.floor(random() * blades.length)];
    context.lineWidth = 0.6 + random();
    context.beginPath();
    context.moveTo(x, y);
    context.lineTo(x + (random() - 0.5) * length, y - length);
    context.stroke();
  }
  context.globalAlpha = 1;
  const texture = new THREE.CanvasTexture(canvas);
  texture.colorSpace = THREE.SRGBColorSpace;
  texture.anisotropy = 4;
  return texture;
}

function terrainHeight(x: number, z: number) {
  const distanceFromVillage = Math.hypot(x, z);
  const outerRise = Math.min(1, Math.max(0, (distanceFromVillage - 7) / 18));
  const rollingGround = Math.sin(x * 0.17 + Math.sin(z * 0.11)) * 0.22
    + Math.cos(z * 0.19 - x * 0.08) * 0.16
    + Math.sin((x + z) * 0.31) * 0.045;
  return rollingGround * outerRise;
}

const derivedTerrainCache = new WeakMap<VillageLayoutData, Float32Array>();
const DERIVED_TERRAIN_RESOLUTION = 65;

function terrainHeightForLayout(layout: VillageLayoutData, x: number, z: number) {
  const nx = x / (WORLD_WIDTH * VILLAGE_LAYOUT_X_SCALE) + 0.5;
  const nz = z / GROUND_DEPTH + 0.5;
  if (nx < 0 || nx > 1 || nz < 0 || nz > 1) return terrainHeight(x, z);
  let field = derivedTerrainCache.get(layout);
  if (!field) {
    const resolution = DERIVED_TERRAIN_RESOLUTION;
    const width = WORLD_WIDTH * VILLAGE_LAYOUT_X_SCALE;
    const baseAt = (sampleX: number, sampleZ: number) => {
      const edgeFade = smoothstep(0, 0.055, Math.min(sampleX, sampleZ, 1 - sampleX, 1 - sampleZ));
      return terrainHeight((sampleX - 0.5) * width, (sampleZ - 0.5) * GROUND_DEPTH)
        + getVillageTerrainHeightOffset(layout, sampleX, sampleZ) * edgeFade;
    };
    const pads = STARTER_BUILDING_LAYOUT.map((slot) => {
      const anchor = resolveVillageAnchor(layout, slot.x, slot.y, slot.type);
      const x = (anchor.x - 0.5) * width;
      const z = (anchor.y - 0.5) * GROUND_DEPTH;
      return { x, z, radius: villageNavigationRadius(slot.type) + 0.45, height: baseAt(anchor.x, anchor.y) };
    });
    const roadSegments = layout.roads.flatMap((road) => road.points.slice(1).map((point, index) => {
      const before = road.points[index];
      return {
        ax: (before.x - 0.5) * width,
        az: (before.z - 0.5) * GROUND_DEPTH,
        bx: (point.x - 0.5) * width,
        bz: (point.z - 0.5) * GROUND_DEPTH,
        width: road.width,
      };
    }));
    field = new Float32Array(resolution * resolution);
    for (let iz = 0; iz < resolution; iz++) {
      const sampleZ = iz / (resolution - 1);
      const worldZ = (sampleZ - 0.5) * GROUND_DEPTH;
      for (let ix = 0; ix < resolution; ix++) {
        const sampleX = ix / (resolution - 1);
        const worldX = (sampleX - 0.5) * width;
        const base = baseAt(sampleX, sampleZ);
        let value = base;
        let padWeight = 0;
        for (const pad of pads) {
          const distance = Math.hypot(worldX - pad.x, worldZ - pad.z);
          const weight = 1 - smoothstep(pad.radius * 0.68, pad.radius + 1.8, distance);
          if (weight > padWeight) {
            value = THREE.MathUtils.lerp(base, pad.height, weight);
            padWeight = weight;
          }
        }
        let roadWeight = 0;
        let roadHeight = value;
        for (const segment of roadSegments) {
          const vx = segment.bx - segment.ax;
          const vz = segment.bz - segment.az;
          const amount = THREE.MathUtils.clamp(((worldX - segment.ax) * vx + (worldZ - segment.az) * vz) / Math.max(0.001, vx * vx + vz * vz), 0, 1);
          const closestX = segment.ax + vx * amount;
          const closestZ = segment.az + vz * amount;
          const distance = Math.hypot(worldX - closestX, worldZ - closestZ);
          const weight = (1 - smoothstep(segment.width * 0.46, segment.width * 0.46 + 1.45, distance)) * 0.92;
          if (weight > roadWeight) {
            const closestNX = closestX / width + 0.5;
            const closestNZ = closestZ / GROUND_DEPTH + 0.5;
            roadHeight = THREE.MathUtils.lerp(value, baseAt(closestNX, closestNZ), weight);
            roadWeight = weight;
          }
        }
        field[iz * resolution + ix] = roadHeight;
      }
    }
    derivedTerrainCache.set(layout, field);
  }
  const fx = nx * (DERIVED_TERRAIN_RESOLUTION - 1);
  const fz = nz * (DERIVED_TERRAIN_RESOLUTION - 1);
  const x0 = Math.floor(fx); const z0 = Math.floor(fz);
  const x1 = Math.min(DERIVED_TERRAIN_RESOLUTION - 1, x0 + 1); const z1 = Math.min(DERIVED_TERRAIN_RESOLUTION - 1, z0 + 1);
  const tx = fx - x0; const tz = fz - z0;
  const at = (ix: number, iz: number) => field![iz * DERIVED_TERRAIN_RESOLUTION + ix] ?? 0;
  return THREE.MathUtils.lerp(
    THREE.MathUtils.lerp(at(x0, z0), at(x1, z0), tx),
    THREE.MathUtils.lerp(at(x0, z1), at(x1, z1), tx),
    tz,
  );
}

function smoothstep(edge0: number, edge1: number, value: number) {
  const amount = THREE.MathUtils.clamp((value - edge0) / (edge1 - edge0), 0, 1);
  return amount * amount * (3 - 2 * amount);
}

function daylightAtHour(localHour: number) {
  const dawn = smoothstep(5.5, 7, localHour);
  const dusk = 1 - smoothstep(17.5, 19, localHour);
  return dawn * dusk;
}

function createBuildingInteriorLights(bounds: THREE.Box3, lights: VillageLayoutInteriorLight[], showEditorMarkers = false) {
  if (!lights.length || bounds.isEmpty()) return null;
  const root = new THREE.Group();
  root.name = "building-interior-lights";
  root.userData.pickThrough = true;
  for (const config of lights) {
    const light = new THREE.PointLight(config.color, 0, config.distance, 2);
    light.position.set(
      THREE.MathUtils.lerp(bounds.min.x, bounds.max.x, config.x),
      THREE.MathUtils.lerp(bounds.min.y, bounds.max.y, config.y),
      THREE.MathUtils.lerp(bounds.min.z, bounds.max.z, config.z),
    );
    light.userData.etheriaInteriorLight = { intensity: config.intensity, alwaysOn: config.alwaysOn };
    light.userData.interiorLightId = config.id;
    root.add(light);
    if (showEditorMarkers) {
      const marker = new THREE.Mesh(
        new THREE.SphereGeometry(0.12, 8, 6),
        new THREE.MeshBasicMaterial({ color: config.color, depthTest: false, toneMapped: false }),
      );
      marker.geometry.userData.etheriaOwnedGeometry = true;
      marker.material.userData.etheriaOwnedMaterial = true;
      marker.position.copy(light.position);
      marker.renderOrder = 45;
      marker.userData.pickThrough = true;
      marker.userData.interiorLightMarker = true;
      root.add(marker);
    }
  }
  return root;
}

function replaceBuildingInteriorLights(architecture: THREE.Group | null, bounds: THREE.Box3 | null, lights: VillageLayoutInteriorLight[], nightAmount: number, showEditorMarkers: boolean) {
  if (!architecture) return;
  const existing = architecture.getObjectByName("building-interior-lights");
  if (existing) {
    existing.traverse((object) => {
      if (!(object instanceof THREE.Mesh)) return;
      object.geometry.dispose();
      const materials = Array.isArray(object.material) ? object.material : [object.material];
      materials.forEach((material) => material.dispose());
    });
    architecture.remove(existing);
  }
  if (!bounds || !lights.length) return;
  const lightRoot = createBuildingInteriorLights(bounds, lights, showEditorMarkers);
  if (!lightRoot) return;
  architecture.add(lightRoot);
  setBuildingInteriorLights(lightRoot, nightAmount);
}

function setBuildingInteriorLights(root: THREE.Object3D, nightAmount: number) {
  root.traverse((object) => {
    if (!(object instanceof THREE.PointLight)) return;
    const config = object.userData.etheriaInteriorLight as { intensity: number; alwaysOn: boolean } | undefined;
    if (!config) return;
    object.intensity = config.intensity * (config.alwaysOn ? 1 : nightAmount);
  });
}

function createVillageNightLamp(layout: VillageLayoutData, x: number, z: number) {
  const root = new THREE.Group();
  root.position.set(x, terrainHeightForLayout(layout, x, z), z);
  root.userData.terrainPosition = { x, z };
  root.userData.pickThrough = true;

  const wood = new THREE.MeshStandardMaterial({ color: 0x49321f, roughness: 0.92 });
  const iron = new THREE.MeshStandardMaterial({ color: 0x33383a, metalness: 0.48, roughness: 0.58 });
  const flame = new THREE.MeshStandardMaterial({
    color: 0xffd68a,
    emissive: 0xff8b35,
    emissiveIntensity: 0,
    roughness: 0.35,
  });
  const base = new THREE.Mesh(new THREE.CylinderGeometry(0.2, 0.24, 0.13, 8), iron);
  base.position.y = 0.07;
  const post = new THREE.Mesh(new THREE.CylinderGeometry(0.055, 0.09, 1.42, 8), wood);
  post.position.y = 0.82;
  const housing = new THREE.Mesh(new THREE.BoxGeometry(0.34, 0.32, 0.34), iron);
  housing.position.y = 1.57;
  const roof = new THREE.Mesh(new THREE.ConeGeometry(0.29, 0.2, 6), wood);
  roof.position.y = 1.83;
  const bulb = new THREE.Mesh(new THREE.SphereGeometry(0.105, 8, 6), flame);
  bulb.position.y = 1.56;
  for (const mesh of [base, post, housing, roof, bulb]) {
    mesh.castShadow = mesh !== bulb;
    mesh.receiveShadow = true;
    mesh.userData.pickThrough = true;
    root.add(mesh);
  }

  // Give the small lamp a generous editor hit area. It stays invisible in the
  // scene but lets the raycaster select it without requiring a pixel-perfect click.
  const editorHitArea = new THREE.Mesh(
    new THREE.CylinderGeometry(0.62, 0.62, 2.25, 12),
    new THREE.MeshBasicMaterial({ transparent: true, opacity: 0, colorWrite: false, depthWrite: false, side: THREE.DoubleSide }),
  );
  editorHitArea.position.y = 1.12;
  editorHitArea.userData.pickThrough = true;
  root.add(editorHitArea);

  const light = new THREE.PointLight(0xffb45f, 0, 10, 2);
  light.position.y = 1.62;
  light.castShadow = false;
  root.add(light);
  const selectionRing = new THREE.Mesh(
    new THREE.RingGeometry(0.72, 0.82, 32),
    new THREE.MeshBasicMaterial({ color: 0xffcc6b, transparent: true, opacity: 0.95, side: THREE.DoubleSide, depthWrite: false }),
  );
  selectionRing.geometry.userData.etheriaOwnedGeometry = true;
  selectionRing.material.userData.etheriaOwnedMaterial = true;
  selectionRing.rotation.x = -Math.PI / 2;
  selectionRing.position.y = 0.035;
  selectionRing.visible = false;
  selectionRing.userData.pickThrough = true;
  selectionRing.userData.decorationOwnerId = "";
  selectionRing.userData.editorDecorationSelectionRing = true;
  root.add(selectionRing);
  return { root, light, flame };
}

function createBuildingWindowLights(bounds: THREE.Box3, type: BuildingType, nightAmount: number) {
  if (type === "GOLD_MINE" || type === "QUARRY") return null;
  const size = bounds.getSize(new THREE.Vector3());
  if (size.x < 0.5 || size.y < 0.5 || size.z < 0.5) return null;

  const root = new THREE.Group();
  root.name = `building-window-lights-${type.toLowerCase()}`;
  root.userData.pickThrough = true;
  root.userData.constructionReveal = 0.48;
  const frameMaterial = new THREE.MeshStandardMaterial({ color: 0x392519, roughness: 0.86 });
  frameMaterial.userData.etheriaOwnedMaterial = true;
  const glassMaterial = new THREE.MeshStandardMaterial({
    color: 0x765332,
    emissive: 0xff983d,
    emissiveIntensity: nightAmount * 2.4,
    roughness: 0.48,
  });
  glassMaterial.userData.etheriaOwnedMaterial = true;
  glassMaterial.userData.etheriaWindowLight = true;

  const windowWidth = THREE.MathUtils.clamp(size.x * 0.095, 0.25, 0.5);
  const windowHeight = THREE.MathUtils.clamp(size.y * 0.095, 0.3, 0.56);
  const frontY = bounds.min.y + size.y * 0.38;
  const frontZ = bounds.max.z + 0.025;
  const frontCount = type === "TOWN_HALL" ? 3 : 2;
  const frontSpread = Math.min(size.x * 0.24, windowWidth * 1.5);

  const addWindow = (x: number, y: number, z: number, side = false) => {
    const window = new THREE.Group();
    window.position.set(x, y, z);
    if (side) window.rotation.y = Math.PI / 2;
    const frameGeometry = new THREE.BoxGeometry(windowWidth + 0.12, windowHeight + 0.12, 0.075);
    const glassGeometry = new THREE.BoxGeometry(windowWidth, windowHeight, 0.035);
    frameGeometry.userData.etheriaOwnedGeometry = true;
    glassGeometry.userData.etheriaOwnedGeometry = true;
    const frame = new THREE.Mesh(frameGeometry, frameMaterial);
    const glass = new THREE.Mesh(glassGeometry, glassMaterial);
    glass.position.z = 0.052;
    for (const mesh of [frame, glass]) {
      mesh.castShadow = false;
      mesh.receiveShadow = true;
      mesh.userData.pickThrough = true;
      window.add(mesh);
    }
    root.add(window);
  };

  for (let index = 0; index < frontCount; index++) {
    const centeredIndex = index - (frontCount - 1) / 2;
    addWindow(bounds.min.x + size.x / 2 + centeredIndex * frontSpread, frontY, frontZ);
  }
  addWindow(bounds.max.x + 0.025, frontY, bounds.min.z + size.z * 0.52, true);
  return root;
}

function setBuildingWindowGlow(root: THREE.Object3D, nightAmount: number, intensityScale = 1) {
  root.traverse((object) => {
    if (!(object instanceof THREE.Mesh)) return;
    const materials = Array.isArray(object.material) ? object.material : [object.material];
    for (const material of materials) {
      if (material.userData.etheriaWindowLight && material instanceof THREE.MeshStandardMaterial) {
        material.emissiveIntensity = nightAmount * 2.4 * intensityScale;
      }
    }
  });
}

function createVillageTerrain(layout: VillageLayoutData) {
  const texture = createMeadowTexture();
  if (texture) {
    texture.wrapS = THREE.RepeatWrapping;
    texture.wrapT = THREE.RepeatWrapping;
    texture.repeat.set(58, 58);
  }
  const material = new THREE.MeshStandardMaterial({
    map: texture ?? undefined,
    color: 0xffffff,
    // Grass needs a modest daylight fill of its own. Directional shadows and
    // the low-angle village camera otherwise leave the whole meadow muddy.
    emissive: new THREE.Color("#b1cb83"),
    emissiveMap: texture ?? undefined,
    emissiveIntensity: 0.48,
    roughness: 1,
    side: THREE.DoubleSide,
  });
  const geometry = new THREE.PlaneGeometry(TERRAIN_SIZE, TERRAIN_SIZE, 192, 192);
  const positions = geometry.attributes.position as THREE.BufferAttribute;
  for (let index = 0; index < positions.count; index++) {
    const x = positions.getX(index);
    const z = -positions.getY(index);
    positions.setZ(index, terrainHeightForLayout(layout, x, z));
  }
  positions.needsUpdate = true;
  geometry.computeVertexNormals();

  const terrain = new THREE.Mesh(geometry, material);
  terrain.rotation.x = -Math.PI / 2;
  terrain.receiveShadow = true;
  terrain.userData.pickThrough = true;
  return terrain;
}

function createTerrainPaintMesh(layout: VillageLayoutData) {
  const resolution = layout.terrain?.resolution ?? 33;
  const materials = layout.terrain?.materials ?? [];
  const canvas = document.createElement("canvas");
  canvas.width = 512;
  canvas.height = 256;
  const context = canvas.getContext("2d");
  if (!context) return null;
  const colors = ["transparent", "#86653f", "#88877c", "#564a3d", "#948268"];
  const cellWidth = canvas.width / resolution;
  const cellHeight = canvas.height / resolution;
  for (let row = 0; row < resolution; row++) {
    for (let column = 0; column < resolution; column++) {
      const material = VILLAGE_TERRAIN_MATERIALS[materials[row * resolution + column] ?? 0];
      const colorIndex = VILLAGE_TERRAIN_MATERIALS.indexOf(material);
      if (colorIndex <= 0) continue;
      context.globalAlpha = 0.58;
      context.fillStyle = colors[colorIndex] ?? colors[1];
      const inset = 0.3 + ((row * 17 + column * 29) % 13) / 13 * 1.25;
      context.beginPath();
      context.roundRect(column * cellWidth + inset, row * cellHeight + inset, cellWidth - inset * 2, cellHeight - inset * 2, Math.min(6, cellWidth * 0.16));
      context.fill();
      context.globalAlpha = 0.12;
      context.fillStyle = material === "cobble" ? "#e6d9bb" : "#2a241d";
      for (let fleck = 0; fleck < 3; fleck++) {
        const x = column * cellWidth + ((column * 17 + row * 23 + fleck * 31) % Math.max(1, Math.floor(cellWidth)));
        const y = row * cellHeight + ((row * 11 + column * 19 + fleck * 13) % Math.max(1, Math.floor(cellHeight)));
        context.fillRect(x, y, 2, 1.5);
      }
    }
  }
  context.globalAlpha = 1;
  const texture = new THREE.CanvasTexture(canvas);
  texture.colorSpace = THREE.SRGBColorSpace;
  texture.anisotropy = 4;
  const geometry = new THREE.PlaneGeometry(WORLD_WIDTH * VILLAGE_LAYOUT_X_SCALE, GROUND_DEPTH, 64, 40);
  const positions = geometry.attributes.position as THREE.BufferAttribute;
  for (let index = 0; index < positions.count; index++) {
    const x = positions.getX(index);
    const z = -positions.getY(index);
    positions.setZ(index, terrainHeightForLayout(layout, x, z) + 0.018);
  }
  positions.needsUpdate = true;
  geometry.computeVertexNormals();
  const overlay = new THREE.Mesh(geometry, new THREE.MeshStandardMaterial({ map: texture, transparent: true, roughness: 1, depthWrite: false, side: THREE.DoubleSide }));
  overlay.rotation.x = -Math.PI / 2;
  overlay.userData.pickThrough = true;
  overlay.userData.ownedEditorOverlay = true;
  return overlay;
}

function createGroundRibbon(curve: THREE.CatmullRomCurve3, width: number, material: THREE.Material, heightOffset: number, heightAt: (x: number, z: number) => number, segments = 180, textureRepeats = 12, edgeVariation = 0) {
  const positions = new Float32Array((segments + 1) * 2 * 3);
  const uvs = new Float32Array((segments + 1) * 2 * 2);
  const indices: number[] = [];
  const tangent = new THREE.Vector3();
  for (let index = 0; index <= segments; index++) {
    const t = index / segments;
    const point = curve.getPointAt(t);
    curve.getTangentAt(t, tangent);
    const normalX = -tangent.z;
    const normalZ = tangent.x;
    const edgeScale = 1 + edgeVariation * (
      Math.sin(t * 18.7 + 0.8) * 0.55
      + Math.sin(t * 37.1 + 2.4) * 0.25
      + Math.sin(t * 7.3 + 1.1) * 0.2
    );
    for (let side = 0; side < 2; side++) {
      const sign = side === 0 ? -1 : 1;
      const x = point.x + normalX * width * edgeScale * 0.5 * sign;
      const z = point.z + normalZ * width * edgeScale * 0.5 * sign;
      const vertex = index * 2 + side;
      positions[vertex * 3] = x;
      positions[vertex * 3 + 1] = heightAt(x, z) + heightOffset;
      positions[vertex * 3 + 2] = z;
      uvs[vertex * 2] = side;
      uvs[vertex * 2 + 1] = t * textureRepeats;
    }
    if (index < segments) {
      const start = index * 2;
      indices.push(start, start + 1, start + 2, start + 1, start + 3, start + 2);
    }
  }
  const geometry = new THREE.BufferGeometry();
  geometry.setAttribute("position", new THREE.BufferAttribute(positions, 3));
  geometry.setAttribute("uv", new THREE.BufferAttribute(uvs, 2));
  geometry.setIndex(indices);
  geometry.computeVertexNormals();
  const strip = new THREE.Mesh(geometry, material);
  strip.receiveShadow = true;
  strip.userData.pickThrough = true;
  return strip;
}

function createPackedEarthRoadMaterial(villageTier: number, style: VillageRoadMaterial = "dirt") {
  const canvas = document.createElement("canvas");
  canvas.width = 512;
  canvas.height = 256;
  const context = canvas.getContext("2d");
  if (!context) return new THREE.MeshStandardMaterial({ color: 0xa18b68, roughness: 1, side: THREE.DoubleSide });
  const random = createRandom(0xc0bb1e);
  context.fillStyle = style === "stone" ? "#77766d" : style === "cobble" ? "#8c785e" : "#9b8663";
  context.fillRect(0, 0, canvas.width, canvas.height);
  if (style !== "dirt") {
    const stones = style === "cobble" ? ["#aa9572", "#927d60", "#b3a083", "#81725e"] : ["#99968b", "#817f76", "#aaa79c", "#737168"];
    const blockWidth = style === "cobble" ? 52 : 72;
    const blockHeight = style === "cobble" ? 28 : 48;
    for (let row = 0; row < canvas.height / blockHeight + 1; row++) {
      for (let column = -1; column < canvas.width / blockWidth + 1; column++) {
        const x = column * blockWidth + (row % 2) * blockWidth * 0.5;
        const y = row * blockHeight;
        context.fillStyle = stones[Math.floor(random() * stones.length)];
        context.globalAlpha = 0.7 + random() * 0.2;
        context.beginPath();
        context.roundRect(x + 1.4, y + 1.4, blockWidth - 3, blockHeight - 3, style === "cobble" ? 8 : 3);
        context.fill();
        context.strokeStyle = style === "cobble" ? "#4c4135" : "#55544e";
        context.lineWidth = 2;
        context.stroke();
      }
    }
    context.globalAlpha = 1;
  }
  const soilPatches = ["#b39a70", "#867353", "#a58d65", "#78694f"];
  for (let index = 0; index < 70; index++) {
    context.globalAlpha = 0.09 + random() * 0.1;
    context.fillStyle = soilPatches[Math.floor(random() * soilPatches.length)];
    context.beginPath();
    context.ellipse(random() * canvas.width, random() * canvas.height, 12 + random() * 40, 4 + random() * 13, random() * Math.PI, 0, Math.PI * 2);
    context.fill();
  }
  context.globalAlpha = 0.22;
  const grainColors = ["#d2ba8d", "#655943", "#bba277", "#7c6d52"];
  for (let index = 0; index < 2800; index++) {
    context.fillStyle = grainColors[Math.floor(random() * grainColors.length)];
    const size = 0.5 + random() * 1.7;
    context.fillRect(random() * canvas.width, random() * canvas.height, size, size);
  }
  const pebbles = ["#6e624d", "#c1a97d", "#8d8065", "#d0bb94"];
  context.globalAlpha = 0.48;
  for (let index = 0; index < 65 + villageTier * 10; index++) {
    const x = random() * canvas.width;
    const y = random() * canvas.height;
    const size = 4 + random() * 9;
    context.beginPath();
    context.ellipse(x, y, size * (0.8 + random() * 0.65), 3 + random() * 5, random() * Math.PI, 0, Math.PI * 2);
    context.fillStyle = pebbles[Math.floor(random() * pebbles.length)];
    context.fill();
  }
  if (villageTier >= 3) {
    const paving = ["#b5a17d", "#a18f6f", "#c0ad88"];
    context.globalAlpha = Math.min(0.42, 0.18 + (villageTier - 2) * 0.07);
    for (let index = 0; index < 18 + villageTier * 8; index++) {
      const x = random() * canvas.width;
      const y = random() * canvas.height;
      const width = 5 + random() * 13;
      const height = 2 + random() * 4;
      context.beginPath();
      context.roundRect(x, y, width, height, 2 + random() * 3);
      context.fillStyle = paving[Math.floor(random() * paving.length)];
      context.fill();
    }
  }
  context.globalAlpha = 1;
  const texture = new THREE.CanvasTexture(canvas);
  texture.colorSpace = THREE.SRGBColorSpace;
  texture.wrapS = THREE.RepeatWrapping;
  texture.wrapT = THREE.RepeatWrapping;
  texture.anisotropy = 4;
  return new THREE.MeshStandardMaterial({ map: texture, roughness: 1, side: THREE.DoubleSide });
}

type SceneBuilding = {
  id: string;
  tileKey: string;
  root: THREE.Group;
  architecture: THREE.Group | null;
  modelBounds: THREE.Box3 | null;
  ring: THREE.Mesh;
  title: THREE.Sprite | null;
  timer: THREE.Sprite | null;
  workers: THREE.Group;
  workerMixers: THREE.AnimationMixer[];
  workersLoaded: boolean;
  position: THREE.Vector3;
  soundPhase: string | null;
};

type VillageWalker = {
  root: THREE.Group;
  mixer: THREE.AnimationMixer;
  route: THREE.Curve<THREE.Vector3>;
  distance: number;
  travel: number;
  speed: number;
  phase: number;
  fallbackLegs?: THREE.Object3D[];
};

function createFallbackVillager(variant: number) {
  const root = new THREE.Group();
  const tunic = new THREE.MeshStandardMaterial({ color: variant % 2 ? 0x315b70 : 0x8b4932, roughness: 0.82 });
  const leather = new THREE.MeshStandardMaterial({ color: 0x49352a, roughness: 0.92 });
  const skin = new THREE.MeshStandardMaterial({ color: 0xd4ad84, roughness: 0.9 });
  const body = new THREE.Mesh(new THREE.CylinderGeometry(0.22, 0.34, 0.9, 7), tunic);
  body.position.y = 1.08;
  root.add(body);
  const head = new THREE.Mesh(new THREE.SphereGeometry(0.22, 8, 6), skin);
  head.position.y = 1.72;
  root.add(head);
  const legs: THREE.Object3D[] = [];
  for (const side of [-1, 1]) {
    const leg = new THREE.Mesh(new THREE.CylinderGeometry(0.09, 0.12, 0.48, 6), leather);
    leg.position.set(side * 0.14, 0.38, 0);
    root.add(leg);
    legs.push(leg);
  }
  const cap = new THREE.Mesh(new THREE.ConeGeometry(0.26, 0.34, 6), variant % 2 ? leather : tunic);
  cap.position.y = 2.02;
  root.add(cap);
  root.traverse((part) => {
    part.userData.pickThrough = true;
    if (part instanceof THREE.Mesh) {
      part.castShadow = true;
      part.receiveShadow = true;
    }
  });
  return { root, legs };
}

function walkerNavigationBounds(layout: VillageLayoutData, buildings: VillageBuilding[]): VillageNavigationBounds {
  const worldWidth = WORLD_WIDTH * VILLAGE_LAYOUT_X_SCALE;
  if (!layout.wall.enabled || buildings.length <= 3) {
    return { minX: -worldWidth * 0.5 + 0.8, maxX: worldWidth * 0.5 - 0.8, minZ: -GROUND_DEPTH * 0.5 + 0.8, maxZ: GROUND_DEPTH * 0.5 - 0.8 };
  }
  // Match the wall footprint calculation used by the rendered perimeter, then
  // keep the walkers inside its inner face with room for their body radius.
  const extents = buildings.map((building) => {
    const point = worldPosition(layout, building);
    return { ...point, radius: Math.max(1.8, villageNavigationRadius(building.type) * 0.82) };
  });
  const minX = Math.min(...extents.map((point) => point.x - point.radius));
  const maxX = Math.max(...extents.map((point) => point.x + point.radius));
  const minZ = Math.min(...extents.map((point) => point.z - point.radius));
  const maxZ = Math.max(...extents.map((point) => point.z + point.radius));
  const centerX = (minX + maxX) * 0.5;
  const centerZ = (minZ + maxZ) * 0.5;
  const halfWidth = layout.wall.width !== undefined
    ? Math.max(5.8, layout.wall.width * 0.5)
    : Math.max(5.8, (maxX - minX) * 0.5 + layout.wall.clearanceX);
  const halfDepth = layout.wall.depth !== undefined
    ? Math.max(3.6, layout.wall.depth * (GROUND_DEPTH / 26.9) * 0.5)
    : Math.max(3.6, (maxZ - minZ) * 0.5 + layout.wall.clearanceZ);
  const innerFace = 1.2;
  return {
    minX: centerX - halfWidth + innerFace,
    maxX: centerX + halfWidth - innerFace,
    minZ: centerZ - halfDepth + innerFace,
    maxZ: centerZ + halfDepth - innerFace,
  };
}

function createSafeWalkerRoute(points: Array<{ x: number; z: number }>, obstacles: VillageRoadNode[], layout: VillageLayoutData, bounds: VillageNavigationBounds) {
  const vectors = points.map((point) => new THREE.Vector3(point.x, terrainHeightForLayout(layout, point.x, point.z) + 0.04, point.z));
  if (vectors.length < 2) return null;
  const clear = (route: THREE.Curve<THREE.Vector3>) => {
    const steps = Math.max(32, Math.ceil(route.getLength() / 0.16));
    for (let index = 0; index <= steps; index++) {
      const point = route.getPoint(index / steps);
      if (point.x < bounds.minX || point.x > bounds.maxX || point.z < bounds.minZ || point.z > bounds.maxZ) return false;
      for (const obstacle of obstacles) {
        const radius = obstacle.radius ?? villageNavigationRadius(obstacle.type);
        if (Math.hypot(point.x - obstacle.x, point.z - obstacle.z) < radius + 0.2) return false;
      }
    }
    return true;
  };

  const smooth = new THREE.CatmullRomCurve3(vectors, false, "centripetal", 0.38);
  if (clear(smooth)) return smooth;

  // Catmull-Rom can cut across the inside of a turn. Keep the exact A* route
  // whenever smoothing would take a walker through a building.
  const polyline = new THREE.CurvePath<THREE.Vector3>();
  for (let index = 1; index < vectors.length; index++) {
    polyline.add(new THREE.LineCurve3(vectors[index - 1], vectors[index]));
  }
  return clear(polyline) ? polyline : null;
}

function updatePlaque(sprite: THREE.Sprite | null, text: string) {
  const draw = sprite?.userData.drawText as ((value: string) => void) | undefined;
  draw?.(text);
}

export const VillageThreeScene = memo(function VillageThreeScene({
  layout,
  buildings,
  cityId: providedCityId,
  race: providedRace,
  selectedBuildingId,
  onSelectBuilding,
  selectedDecorationId = null,
  onSelectDecoration,
  onDecorationPositionChange,
  interactionsDisabled = false,
  editorMode = false,
  editorTool = "buildings",
  showEditorGrid = false,
  showEditorSafeAreas = false,
  snapEditorToGrid = false,
  editorTransformMode = "translate",
  editorLayerVisibility,
  cameraPreset = "overview",
  modelOverrides,
  onAnchorChange,
  onEditorGroundClick,
  editorBrushActive = false,
  onEditorBrushStroke,
  onRoadPointChange,
}: Props) {
  const { t } = useI18n();
  const storeCityId = useGameStore((state) => state.cityId);
  const storeRace = useGameStore((state) => state.race);
  const serverClock = useGameStore((state) => state.serverClock);
  const playerHeraldry = useHeraldryStore((state) => state.playerHeraldry);
  const allianceMembership = useGameStore((state) => state.allianceMembership);
  const cityId = providedCityId ?? storeCityId;
  const race = providedRace ?? storeRace;
  const buildQueues = useGameStore((state) => state.buildQueues);
  const hostRef = useRef<HTMLDivElement>(null);
  const serverClockRef = useRef<ServerClockRuntime | null>(null);
  const rendererRef = useRef<THREE.WebGLRenderer | null>(null);
  const sceneRef = useRef<THREE.Scene | null>(null);
  const cameraRef = useRef<THREE.OrthographicCamera | null>(null);
  const controlsRef = useRef<OrbitControls | null>(null);
  const buildingRootRef = useRef<THREE.Group | null>(null);
  const roadsRootRef = useRef<THREE.Group | null>(null);
  const terrainMeshRef = useRef<THREE.Mesh | null>(null);
  const terrainPaintRef = useRef<THREE.Mesh | null>(null);
  const environmentRootRef = useRef<THREE.Group | null>(null);
  const fallbackGroundRef = useRef<THREE.Mesh | null>(null);
  const nightLightingRootRef = useRef<THREE.Group | null>(null);
  const layoutFeaturesRootRef = useRef<THREE.Group | null>(null);
  const decorationsRootRef = useRef<THREE.Group | null>(null);
  const walkingRootRef = useRef<THREE.Group | null>(null);
  const villageRoadNodesRef = useRef<VillageRoadNode[]>([]);
  const walkersRef = useRef<VillageWalker[]>([]);
  const buildingNodesRef = useRef<Map<string, SceneBuilding>>(new Map());
  const generationRef = useRef(0);
  const readyRef = useRef(false);
  const selectedIdRef = useRef(selectedBuildingId);
  const selectedDecorationIdRef = useRef(selectedDecorationId);
  const interactionsDisabledRef = useRef(interactionsDisabled);
  const editorModeRef = useRef(editorMode);
  const editorToolRef = useRef(editorTool);
  const editorBrushActiveRef = useRef(editorBrushActive);
  const showEditorGridRef = useRef(showEditorGrid);
  const showEditorSafeAreasRef = useRef(showEditorSafeAreas);
  const snapEditorToGridRef = useRef(snapEditorToGrid);
  const editorTransformModeRef = useRef(editorTransformMode);
  const onSelectRef = useRef(onSelectBuilding);
  const onSelectDecorationRef = useRef(onSelectDecoration);
  const onDecorationPositionChangeRef = useRef(onDecorationPositionChange);
  const onAnchorChangeRef = useRef(onAnchorChange);
  const onEditorGroundClickRef = useRef(onEditorGroundClick);
  const onEditorBrushStrokeRef = useRef(onEditorBrushStroke);
  const onRoadPointChangeRef = useRef(onRoadPointChange);
  const nightLevelRef = useRef(0);
  const nightVegetationMaterialsRef = useRef<NightVegetationMaterial[]>([]);
  const [sceneReady, setSceneReady] = useState(false);
  const [sceneUnavailable, setSceneUnavailable] = useState(false);
  const [performancePanelOpen, setPerformancePanelOpen] = useState(false);
  const [performanceSample, setPerformanceSample] = useState<VillagePerformanceSample | null>(null);
  const performancePanelRef = useRef(false);
  const sceneLoadDurationRef = useRef<number | null>(null);
  const isDevelopment = process.env.NODE_ENV !== "production";
  performancePanelRef.current = performancePanelOpen;

  useEffect(() => startVillageAmbience(), []);

  useEffect(() => {
    if (!serverClock) {
      serverClockRef.current = null;
      return;
    }
    const serverEpochMs = Date.parse(serverClock.serverTime);
    if (!Number.isFinite(serverEpochMs)) return;
    serverClockRef.current = {
      serverEpochMs,
      timeZone: serverClock.serverTimeZone,
      utcOffsetMinutes: serverClock.serverUtcOffsetMinutes,
      syncedAtPerformance: performance.now(),
    };
  }, [serverClock?.serverTime, serverClock?.serverLocalTime, serverClock?.serverTimeZone, serverClock?.serverUtcOffsetMinutes]);

  useEffect(() => {
    const camera = cameraRef.current;
    const controls = controlsRef.current;
    if (!camera || !controls) return;
    controls.enablePan = !editorMode && camera.zoom > controls.minZoom * 1.015;
  }, [editorMode]);

  selectedIdRef.current = selectedBuildingId;
  selectedDecorationIdRef.current = selectedDecorationId;
  interactionsDisabledRef.current = interactionsDisabled;
  editorModeRef.current = editorMode;
  editorToolRef.current = editorTool;
  editorBrushActiveRef.current = editorBrushActive;
  showEditorGridRef.current = showEditorGrid;
  showEditorSafeAreasRef.current = showEditorSafeAreas;
  snapEditorToGridRef.current = snapEditorToGrid;
  editorTransformModeRef.current = editorTransformMode;
  onSelectRef.current = onSelectBuilding;
  onSelectDecorationRef.current = onSelectDecoration;
  onDecorationPositionChangeRef.current = onDecorationPositionChange;
  onAnchorChangeRef.current = onAnchorChange;
  onEditorGroundClickRef.current = onEditorGroundClick;
  onEditorBrushStrokeRef.current = onEditorBrushStroke;
  onRoadPointChangeRef.current = onRoadPointChange;

  const renderableBuildings = useMemo(() => resolveVillageRenderableBuildings(buildings), [buildings]);
  const normalizedLayout = useMemo(() => normalizeVillageLayout(layout), [layout]);
  const modelOverridesRef = useRef(modelOverrides);
  modelOverridesRef.current = modelOverrides;
  const queueMap = useMemo(() => new Map(buildQueues.map((queue) => [queue.buildingId, queue])), [buildQueues]);
  const renderableRef = useRef(renderableBuildings);
  renderableRef.current = renderableBuildings;
  const normalizedLayoutRef = useRef(normalizedLayout);
  normalizedLayoutRef.current = normalizedLayout;
  const terrainSignature = JSON.stringify(normalizedLayout.terrain);
  const buildingLayoutSignature = JSON.stringify({ models: normalizedLayout.modelSelections, tiers: normalizedLayout.modelSelectionsByLevel, raceModels: normalizedLayout.modelSelectionsByRace, raceTiers: normalizedLayout.modelSelectionsByRaceAndLevel, buildings: Object.fromEntries(Object.entries(normalizedLayout.editor?.buildings ?? {}).map(([key, meta]) => [key, { hidden: meta.hidden, foundation: meta.foundation, entrySide: meta.entrySide }])) });
  const anchorLayoutSignature = JSON.stringify(normalizedLayout.anchors);
  const interiorLightsSignature = JSON.stringify(Object.fromEntries(Object.entries(normalizedLayout.editor?.buildings ?? {}).map(([key, meta]) => [key, meta.interiorLights ?? []])));
  const decorationLayoutSignature = JSON.stringify({ decorations: normalizedLayout.decorations, anchors: normalizedLayout.anchors, terrainHeights: normalizedLayout.terrain?.heights });
  const lampPositionsSignature = JSON.stringify(normalizedLayout.editor?.lampPositions ?? {});
  const lampTransformsSignature = JSON.stringify(normalizedLayout.editor?.lampTransforms ?? {});
  const layoutFeatureSignature = JSON.stringify({ anchors: normalizedLayout.anchors, wall: normalizedLayout.wall, buildings: Object.fromEntries(Object.entries(normalizedLayout.editor?.buildings ?? {}).map(([key, meta]) => [key, { hidden: meta.hidden }])), showEditorGrid, showEditorSafeAreas });
  // Keep generated and authored road geometry in world space while buildings
  // are rearranged. Rebuilding from anchors made every street chase the hall.
  const roadLayoutSignature = JSON.stringify({ roads: normalizedLayout.roads, wall: normalizedLayout.wall, terrainHeights: normalizedLayout.terrain?.heights });
  const walkerLayoutSignature = JSON.stringify({ anchors: normalizedLayout.anchors, wall: normalizedLayout.wall, scale: normalizedLayout.editor?.walkerScale });
  const queueMapRef = useRef(queueMap);
  queueMapRef.current = queueMap;

  const render = useCallback(() => {
    const renderer = rendererRef.current;
    const scene = sceneRef.current;
    const camera = cameraRef.current;
    if (renderer && scene && camera) renderer.render(scene, camera);
  }, []);

  useEffect(() => {
    if (!editorMode || !sceneReady) return;
    const layers = editorLayerVisibility ?? { buildings: true, roads: true, decorations: true, terrain: true, lighting: true };
    if (buildingRootRef.current) buildingRootRef.current.visible = layers.buildings;
    if (roadsRootRef.current) roadsRootRef.current.visible = layers.roads;
    if (decorationsRootRef.current) decorationsRootRef.current.visible = layers.decorations;
    if (walkingRootRef.current) walkingRootRef.current.visible = layers.decorations;
    if (nightLightingRootRef.current) nightLightingRootRef.current.visible = layers.lighting;
    if (environmentRootRef.current) environmentRootRef.current.visible = layers.terrain;
    if (fallbackGroundRef.current) fallbackGroundRef.current.visible = layers.terrain;
    if (layoutFeaturesRootRef.current) layoutFeaturesRootRef.current.visible = layers.terrain;
    render();
  }, [editorLayerVisibility, editorMode, sceneReady, render]);

  useEffect(() => {
    const host = hostRef.current;
    if (!host) return;
    let disposed = false;
    let animationFrame = 0;
    let lastAnimatedFrame = 0;
    let lastAnimationTimestamp = 0;
    const sceneStartedAt = performance.now();
    let performanceWindowStartedAt = sceneStartedAt;
    let performanceFrameCount = 0;
    let resizeObserver: ResizeObserver | null = null;
    let renderer: THREE.WebGLRenderer;
    const deviceMemory = (navigator as Navigator & { deviceMemory?: number }).deviceMemory ?? 8;
    const compactDevice = host.clientWidth < 760 || deviceMemory <= 4;
    const maxPixelRatio = Math.min(window.devicePixelRatio || 1, compactDevice ? 1 : 1.35);
    const minPixelRatio = Math.min(maxPixelRatio, compactDevice ? 0.72 : 0.85);
    let currentPixelRatio = maxPixelRatio;
    try {
      renderer = new THREE.WebGLRenderer({ antialias: !compactDevice, alpha: false, powerPreference: "low-power" });
      setSceneUnavailable(false);
    } catch (error) {
      console.error("[Village3D] El navegador no pudo crear el contexto WebGL.", error);
      setSceneUnavailable(true);
      return;
    }
    renderer.outputColorSpace = THREE.SRGBColorSpace;
    renderer.toneMapping = THREE.ACESFilmicToneMapping;
    renderer.toneMappingExposure = 1.02;
    renderer.shadowMap.enabled = true;
    renderer.shadowMap.type = THREE.PCFSoftShadowMap;
    renderer.setPixelRatio(currentPixelRatio);
    renderer.setSize(host.clientWidth || 1280, host.clientHeight || 720);
    renderer.domElement.className = "absolute inset-0 block h-full w-full";
    // setSize writes fixed inline CSS dimensions; keep the canvas fitted to
    // its host while ResizeObserver updates the drawing buffer independently.
    renderer.domElement.style.width = "100%";
    renderer.domElement.style.height = "100%";
    renderer.domElement.style.touchAction = "none";
    host.appendChild(renderer.domElement);
    rendererRef.current = renderer;

    const scene = new THREE.Scene();
    const daySky = new THREE.Color("#536b43");
    const nightSky = new THREE.Color("#111a2a");
    const dayGround = new THREE.Color("#5c7048");
    // Keep the environment visibly nocturnal while avoiding a blue-only fill
    // that drains the greens and browns from decorative glTF assets.
    const nightGround = new THREE.Color("#30382b");
    const dayLightColor = new THREE.Color("#ffe2ae");
    const moonLightColor = new THREE.Color("#b9c2b2");
    const nightFillColor = new THREE.Color("#c9b58c");
    const dayFillColor = new THREE.Color("#c6e5ff");
    const dayHemisphereColor = new THREE.Color(0xeaf4dc);
    scene.background = daySky.clone();
    scene.fog = new THREE.Fog(daySky, 150, 310);
    sceneRef.current = scene;

    const aspect = (host.clientWidth || 1280) / (host.clientHeight || 720);
    let lastAspect = aspect;
    const frame = villageFrame(normalizedLayoutRef.current, renderableRef.current);
    setVillageAudioListener({ x: frame.x, z: frame.z });
    const initialCameraHeight = cameraHeightForAspect(aspect);
    const camera = new THREE.OrthographicCamera(
      (-initialCameraHeight * aspect) / 2,
      (initialCameraHeight * aspect) / 2,
      initialCameraHeight / 2,
      -initialCameraHeight / 2,
      0.1,
      150,
    );
    const azimuth = 0;
    const polar = CAMERA_POLAR;
    const distance = 34;
    camera.position.set(
      frame.x + Math.sin(azimuth) * Math.sin(polar) * distance,
      Math.cos(polar) * distance,
      frame.z + Math.cos(azimuth) * Math.sin(polar) * distance,
    );
    camera.lookAt(frame.x, 0, frame.z);
    scene.add(camera);
    cameraRef.current = camera;

    const hemisphere = new THREE.HemisphereLight(0xeaf4dc, 0x354733, 1.38);
    scene.add(hemisphere);
    const sun = new THREE.DirectionalLight(0xffe2ae, 1.8);
    sun.castShadow = true;
    sun.shadow.mapSize.set(compactDevice ? 512 : 1024, compactDevice ? 512 : 1024);
    sun.shadow.camera.left = -42;
    sun.shadow.camera.right = 42;
    sun.shadow.camera.top = 42;
    sun.shadow.camera.bottom = -42;
    sun.shadow.camera.near = 1;
    sun.shadow.camera.far = 90;
    sun.shadow.camera.updateProjectionMatrix();
    sun.shadow.bias = -0.00025;
    sun.shadow.normalBias = 0.035;
    sun.shadow.radius = compactDevice ? 2 : 3;
    scene.add(sun);
    scene.add(sun.target);
    const fill = new THREE.DirectionalLight(0xc6e5ff, 0.28);
    fill.position.set(15, 10, -12);
    scene.add(fill);

    const nightLightingRoot = new THREE.Group();
    nightLightingRootRef.current = nightLightingRoot;
    nightLightingRoot.name = "village-night-lanterns";
    const hall = renderableRef.current.find((building) => building.type === "TOWN_HALL");
    const hallPosition = hall ? worldPosition(normalizedLayoutRef.current, hall) : { x: frame.x, z: frame.z };
    const lanternOffsets = [{ x: -5.4, z: -3.1 }, { x: 5.4, z: -3.1 }, { x: -5.4, z: 3.1 }, { x: 5.4, z: 3.1 }];
    const lanterns = lanternOffsets.map(({ x, z }, index) => {
      const id = `night-lamp-${index}`;
      const savedPosition = normalizedLayoutRef.current.editor?.lampPositions?.[id];
      const position = savedPosition
        ? { x: (savedPosition.x - 0.5) * WORLD_WIDTH * VILLAGE_LAYOUT_X_SCALE, z: (savedPosition.z - 0.5) * GROUND_DEPTH }
        : { x: hallPosition.x + x, z: hallPosition.z + z };
      const lantern = createVillageNightLamp(normalizedLayoutRef.current, position.x, position.z);
      const transform = normalizedLayoutRef.current.editor?.lampTransforms?.[id] ?? { scale: 1, rotation: 0 };
      lantern.root.scale.setScalar(transform.scale);
      lantern.root.rotation.y = transform.rotation;
      lantern.root.name = id;
      lantern.root.userData.editorDecorationId = id;
      const selectionRing = lantern.root.children.find((child) => child.userData.editorDecorationSelectionRing);
      if (selectionRing) selectionRing.userData.decorationOwnerId = id;
      return lantern;
    });
    lanterns.forEach((lantern) => nightLightingRoot.add(lantern.root));
    scene.add(nightLightingRoot);

    const applyDayNightLighting = () => {
      const currentLayout = normalizedLayoutRef.current;
      const lighting = currentLayout.lighting ?? { sunIntensity: 1, ambientIntensity: 1, windowIntensity: 1, lanternIntensity: 1, shadows: true };
      const preview = editorModeRef.current ? currentLayout.editor?.lightingPreview ?? "real-time" : "real-time";
      const localHour = preview === "day" ? 12
        : preview === "night" ? 0
          : preview === "custom" ? currentLayout.editor?.lightingPreviewHour ?? 12
            : serverLocalHour(serverClockRef.current, editorModeRef.current);
      const daylight = daylightAtHour(localHour);
      const night = 1 - daylight;
      const isDay = localHour >= 6 && localHour < 18;
      const progress = isDay ? (localHour - 6) / 12 : localHour >= 18 ? (localHour - 18) / 12 : (localHour + 6) / 12;
      const angle = (isDay ? progress : 1 + progress) * Math.PI;
      const heightArc = isDay ? Math.sin(angle) : -Math.sin(angle);
      sun.position.set(frame.x + Math.cos(angle) * 30, 8 + Math.max(0, heightArc) * (isDay ? 20 : 15), frame.z + 12);
      sun.target.position.set(frame.x, 0, frame.z);
      sun.target.updateMatrixWorld();
      sun.color.lerpColors(moonLightColor, dayLightColor, daylight);
      sun.intensity = THREE.MathUtils.lerp(0.28, 2.05, daylight) * lighting.sunIntensity;
      sun.castShadow = lighting.shadows;
      renderer.shadowMap.enabled = lighting.shadows;
      const terrainMaterial = terrainMeshRef.current?.material;
      if (terrainMaterial instanceof THREE.MeshStandardMaterial) {
        terrainMaterial.emissiveIntensity = THREE.MathUtils.lerp(0.035, 0.58, daylight);
      }
      hemisphere.color.lerpColors(moonLightColor, dayHemisphereColor, daylight);
      hemisphere.groundColor.lerpColors(nightGround, dayGround, daylight);
      hemisphere.intensity = THREE.MathUtils.lerp(0.68, 1.62, daylight) * lighting.ambientIntensity;
      fill.color.lerpColors(nightFillColor, dayFillColor, daylight);
      fill.intensity = THREE.MathUtils.lerp(0.62, 0.34, daylight) * lighting.ambientIntensity;
      (scene.background as THREE.Color).lerpColors(nightSky, daySky, daylight);
      scene.fog?.color.lerpColors(nightSky, daySky, daylight);
      nightLevelRef.current = night;
      for (const { material, intensity } of nightVegetationMaterialsRef.current) {
        material.emissiveIntensity = night * intensity * lighting.ambientIntensity;
      }
      for (const node of buildingNodesRef.current.values()) {
        setBuildingWindowGlow(node.root, night, lighting.windowIntensity);
        if (node.architecture) setBuildingInteriorLights(node.architecture, night);
      }
      lanterns.forEach(({ light, flame }) => {
        light.intensity = night * 1.35 * lighting.lanternIntensity;
        flame.emissiveIntensity = night * 1.8 * lighting.lanternIntensity;
      });
    };
    applyDayNightLighting();

    const fallbackGround = new THREE.Mesh(
      new THREE.PlaneGeometry(600, 600),
      new THREE.MeshStandardMaterial({ color: 0x526940, roughness: 1 }),
    );
    fallbackGround.rotation.x = -Math.PI / 2;
    fallbackGround.position.y = -1.2;
    fallbackGroundRef.current = fallbackGround;
    scene.add(fallbackGround);

    const environmentRoot = new THREE.Group();
    environmentRootRef.current = environmentRoot;
    scene.add(environmentRoot);
    const layoutFeaturesRoot = new THREE.Group();
    layoutFeaturesRoot.name = "village-layout-features";
    scene.add(layoutFeaturesRoot);
    layoutFeaturesRootRef.current = layoutFeaturesRoot;
    const decorationsRoot = new THREE.Group();
    decorationsRoot.name = "village-decorations";
    scene.add(decorationsRoot);
    decorationsRootRef.current = decorationsRoot;
    const roadsRoot = new THREE.Group();
    scene.add(roadsRoot);
    roadsRootRef.current = roadsRoot;
    const buildingsRoot = new THREE.Group();
    scene.add(buildingsRoot);
    buildingRootRef.current = buildingsRoot;
    const walkingRoot = new THREE.Group();
    walkingRoot.name = "village-walkers";
    scene.add(walkingRoot);
    walkingRootRef.current = walkingRoot;

    const targetFrameInterval = compactDevice ? 1000 / 30 : 1000 / 60;
    const targetFrameRate = Math.round(1000 / targetFrameInterval);
    let lastLightingUpdate = 0;
    let lowPerformanceWindows = 0;
    let healthyPerformanceWindows = 0;
    const animate = (timestamp: number) => {
      if (disposed) return;
      if (document.hidden) {
        performanceWindowStartedAt = timestamp;
        performanceFrameCount = 0;
      }
      if (!document.hidden && timestamp - lastAnimatedFrame >= targetFrameInterval) {
          if (timestamp - lastLightingUpdate >= 1000) {
            applyDayNightLighting();
            lastLightingUpdate = timestamp;
          }
          const delta = lastAnimationTimestamp === 0 ? 1 / 24 : Math.min(0.1, Math.max(0, (timestamp - lastAnimationTimestamp) / 1000));
          lastAnimationTimestamp = timestamp;
          lastAnimatedFrame = timestamp;
          for (const node of buildingNodesRef.current.values()) {
            if (node.workers.visible) {
              for (const mixer of node.workerMixers) mixer.update(delta);
            }
          }
          for (const walker of walkersRef.current) {
            walker.travel = (walker.travel + delta * walker.speed) % (walker.distance * 2);
            const outbound = walker.travel <= walker.distance;
            const progress = outbound ? walker.travel / walker.distance : 2 - walker.travel / walker.distance;
            const position = walker.route.getPointAt(progress);
            const tangent = walker.route.getTangentAt(progress);
            const walkingBob = walker.fallbackLegs ? Math.abs(Math.sin(timestamp * 0.004 * walker.speed + walker.phase)) * 0.045 : 0;
            walker.root.position.set(position.x, terrainHeightForLayout(normalizedLayoutRef.current, position.x, position.z) + 0.035 + walkingBob, position.z);
            walker.root.rotation.y = Math.atan2(outbound ? tangent.x : -tangent.x, outbound ? tangent.z : -tangent.z);
            walker.fallbackLegs?.forEach((leg, index) => {
              leg.rotation.x = Math.sin(timestamp * 0.006 * walker.speed + walker.phase + index * Math.PI) * 0.48;
            });
            walker.mixer.update(delta);
          }
          renderer.render(scene, camera);
          performanceFrameCount++;
          const performanceElapsed = timestamp - performanceWindowStartedAt;
          if (performanceElapsed >= 1000) {
            const measuredFps = Math.round(performanceFrameCount * 1000 / performanceElapsed);
            if (measuredFps < targetFrameRate * 0.78) {
              lowPerformanceWindows++;
              healthyPerformanceWindows = 0;
              if (lowPerformanceWindows >= 3 && currentPixelRatio > minPixelRatio) {
                currentPixelRatio = Math.max(minPixelRatio, Math.round((currentPixelRatio - 0.1) * 100) / 100);
                renderer.setPixelRatio(currentPixelRatio);
                renderer.setSize(host.clientWidth, host.clientHeight, false);
                lowPerformanceWindows = 0;
              }
            } else if (measuredFps > targetFrameRate * 0.94) {
              healthyPerformanceWindows++;
              lowPerformanceWindows = 0;
              if (healthyPerformanceWindows >= 8 && currentPixelRatio < maxPixelRatio) {
                currentPixelRatio = Math.min(maxPixelRatio, Math.round((currentPixelRatio + 0.05) * 100) / 100);
                renderer.setPixelRatio(currentPixelRatio);
                renderer.setSize(host.clientWidth, host.clientHeight, false);
                healthyPerformanceWindows = 0;
              }
            } else {
              lowPerformanceWindows = 0;
              healthyPerformanceWindows = 0;
            }
            if (isDevelopment && editorModeRef.current && performancePanelRef.current) {
              const memory = (performance as Performance & { memory?: { usedJSHeapSize?: number } }).memory;
              setPerformanceSample({
                fps: measuredFps,
                targetFps: targetFrameRate,
                walkers: walkersRef.current.length,
                frameMs: Math.round(performanceElapsed / Math.max(1, performanceFrameCount) * 10) / 10,
                drawCalls: renderer.info.render.calls,
                triangles: renderer.info.render.triangles,
                geometries: renderer.info.memory.geometries,
                textures: renderer.info.memory.textures,
                pixelRatio: Math.round(renderer.getPixelRatio() * 100) / 100,
                jsHeapMb: memory?.usedJSHeapSize ? Math.round(memory.usedJSHeapSize / (1024 * 1024)) : null,
                sceneLoadMs: sceneLoadDurationRef.current,
              });
            }
            performanceWindowStartedAt = timestamp;
            performanceFrameCount = 0;
          }
      }
      animationFrame = window.requestAnimationFrame(animate);
    };
    animationFrame = window.requestAnimationFrame(animate);

    const controls = new OrbitControls(camera, renderer.domElement);
    controls.enableDamping = false;
    controls.enablePan = false;
    controls.enableRotate = false;
    controls.enableZoom = true;
    controls.screenSpacePanning = false;
    controls.mouseButtons.LEFT = THREE.MOUSE.PAN;
    controls.touches.ONE = THREE.TOUCH.PAN;
    controls.minZoom = sceneZoom(aspect, normalizedLayoutRef.current, renderableRef.current);
    controls.maxZoom = MAX_CAMERA_ZOOM * 1.75;
    camera.zoom = initialSceneZoom(aspect, normalizedLayoutRef.current, renderableRef.current);
    camera.updateProjectionMatrix();
    controls.target.set(frame.x, 0, frame.z);
    const onControlsChange = () => {
      const currentFrame = villageFrame(normalizedLayoutRef.current, renderableRef.current);
      const zoomedIn = camera.zoom > controls.minZoom * 1.015;
      controls.enablePan = zoomedIn && !editorModeRef.current;

      if (!zoomedIn && !editorModeRef.current) {
        const deltaX = currentFrame.x - controls.target.x;
        const deltaZ = currentFrame.z - controls.target.z;
        camera.position.x += deltaX;
        camera.position.z += deltaZ;
        controls.target.set(currentFrame.x, 0, currentFrame.z);
      } else {
        // Keep the camera within the playable village area while allowing the
        // full settlement to be explored at close zoom levels.
        const halfViewWidth = (camera.right - camera.left) / (2 * camera.zoom);
        const halfViewDepth = (camera.top - camera.bottom) / (2 * camera.zoom * Math.cos(CAMERA_POLAR));
        const maxPanX = Math.max(currentFrame.width * 0.06, currentFrame.width / 2 - halfViewWidth);
        const maxPanZ = Math.max(currentFrame.projectedHeight * 0.06 / Math.cos(CAMERA_POLAR), currentFrame.projectedHeight / (2 * Math.cos(CAMERA_POLAR)) - halfViewDepth);
        const targetX = THREE.MathUtils.clamp(controls.target.x, currentFrame.x - maxPanX, currentFrame.x + maxPanX);
        const targetZ = THREE.MathUtils.clamp(controls.target.z, currentFrame.z - maxPanZ, currentFrame.z + maxPanZ);
        const deltaX = targetX - controls.target.x;
        const deltaZ = targetZ - controls.target.z;
        camera.position.x += deltaX;
        camera.position.z += deltaZ;
        controls.target.x = targetX;
        controls.target.y = 0;
        controls.target.z = targetZ;
      }
      setVillageAudioZoom(camera.zoom / sceneZoom(lastAspect, normalizedLayoutRef.current, renderableRef.current));
      render();
    };
    controls.addEventListener("change", onControlsChange);
    controlsRef.current = controls;
    controls.update();
    setVillageAudioZoom(camera.zoom / sceneZoom(lastAspect, normalizedLayoutRef.current, renderableRef.current));

    let dragRenderFrame = 0;
    const queueDragRender = () => {
      if (dragRenderFrame) return;
      dragRenderFrame = window.requestAnimationFrame(() => {
        dragRenderFrame = 0;
        render();
      });
    };
    let pointerDown: {
      pointerId: number;
      x: number;
      y: number;
      anchor: VillageLayoutAnchor | null;
      buildingId: string | null;
      cameraX: number;
      cameraZ: number;
      targetX: number;
      targetZ: number;
      panGesture: boolean;
      roadPoint: { roadId: string; pointIndex: number; point: { x: number; z: number } } | null;
      brushPoints: Array<{ x: number; z: number }> | null;
      brushGesture: boolean;
      lastBrushX: number;
      lastBrushY: number;
      dragPlane: THREE.Plane | null;
      dragStartWorld: THREE.Vector3 | null;
      dragStartPosition: THREE.Vector3 | null;
      dragAnchor: VillageLayoutAnchor | null;
      dragNode: SceneBuilding | null;
      dragTransformMode: "translate" | "rotate" | "scale";
      dragActive: boolean;
      decoration: { id: string; root: THREE.Object3D; asset?: VillageDecorationAsset; scale: number; rotation: number; startScale: number; startRotation: number; startPosition: THREE.Vector3; startWorld: THREE.Vector3 | null; dragActive: boolean; additive: boolean; transformMode: "translate" | "rotate" | "scale" } | null;
      additive: boolean;
      controlsEnabled: boolean;
    } | null = null;
    const raycaster = new THREE.Raycaster();
    const pointer = new THREE.Vector2();
    const onPointerDown = (event: PointerEvent) => {
      if (editorModeRef.current && event.pointerType === "mouse" && event.button !== 0) return;
      if (editorModeRef.current && pointerDown) return;
      if (editorModeRef.current && editorToolRef.current === "buildings") {
        // Keep OrbitControls and other canvas listeners from interpreting an
        // editor object gesture as a second drag. We still handle selection
        // and movement below in this one pointer gesture.
        event.preventDefault();
        event.stopImmediatePropagation();
      }
      const decorationToolGesture = editorModeRef.current && editorToolRef.current === "decorations";
      if (decorationToolGesture) {
        event.preventDefault();
        event.stopImmediatePropagation();
      }
      const rect = renderer.domElement.getBoundingClientRect();
      try { renderer.domElement.setPointerCapture(event.pointerId); } catch { /* pointer may already be released */ }
      pointerDown = {
        pointerId: event.pointerId,
        x: event.clientX,
        y: event.clientY,
        anchor: null,
        buildingId: null,
        cameraX: camera.position.x,
        cameraZ: camera.position.z,
        targetX: controls.target.x,
        targetZ: controls.target.z,
        panGesture: false,
        roadPoint: null,
        brushPoints: null,
        brushGesture: false,
        lastBrushX: event.clientX,
        lastBrushY: event.clientY,
        dragPlane: null,
        dragStartWorld: null,
        dragStartPosition: null,
        dragAnchor: null,
        dragNode: null,
        dragTransformMode: editorTransformModeRef.current,
        dragActive: false,
        decoration: null,
        additive: event.shiftKey,
        controlsEnabled: controls.enabled,
      };
      if (editorModeRef.current) {
        pointer.set(((event.clientX - rect.left) / rect.width) * 2 - 1, -((event.clientY - rect.top) / rect.height) * 2 + 1);
        raycaster.setFromCamera(pointer, camera);
        const activeTool = editorToolRef.current;
        if (activeTool === "roads") {
          const roadRoot = roadsRootRef.current;
          const roadHit = roadRoot ? raycaster.intersectObjects(roadRoot.children, true).find((entry) => findRoadEditorPoint(entry.object)) : null;
          const roadPoint = roadHit ? findRoadEditorPoint(roadHit.object) : null;
          if (roadPoint) {
            pointerDown.roadPoint = roadPoint;
          }
          return;
        }
        if (activeTool === "decorations" && editorBrushActiveRef.current) {
          pointerDown.brushPoints = [];
          const groundHit = terrainMeshRef.current
            ? raycaster.intersectObject(terrainMeshRef.current, false)[0]?.point
            : raycaster.ray.intersectPlane(new THREE.Plane(new THREE.Vector3(0, 1, 0), 0), new THREE.Vector3());
          if (groundHit) pointerDown.brushPoints.push({
            x: THREE.MathUtils.clamp(groundHit.x / (WORLD_WIDTH * VILLAGE_LAYOUT_X_SCALE) + 0.5, 0, 1),
            z: THREE.MathUtils.clamp(groundHit.z / GROUND_DEPTH + 0.5, 0, 1),
          });
          return;
        }
        if (activeTool === "decorations") {
          const decorationRoots = [decorationsRootRef.current, nightLightingRootRef.current].filter((root): root is THREE.Group => Boolean(root));
          const decorationHit = raycaster.intersectObjects(decorationRoots, true).find((entry) => findEditorDecoration(entry.object));
          const decoration = decorationHit ? findEditorDecoration(decorationHit.object) : null;
          if (decoration) {
            const dragPlane = new THREE.Plane(new THREE.Vector3(0, 1, 0), -decoration.root.position.y);
            const startWorld = raycaster.ray.intersectPlane(dragPlane, new THREE.Vector3());
            pointerDown.decoration = {
              id: decoration.id,
              root: decoration.root,
              asset: decoration.root.userData.decorationAsset as VillageDecorationAsset | undefined,
              scale: typeof decoration.root.userData.decorationScale === "number" ? decoration.root.userData.decorationScale : decoration.root.scale.x,
              rotation: typeof decoration.root.userData.decorationRotation === "number" ? decoration.root.userData.decorationRotation : decoration.root.rotation.y,
              startScale: decoration.root.scale.x,
              startRotation: decoration.root.rotation.y,
              startPosition: decoration.root.position.clone(),
              startWorld,
              dragActive: false,
              additive: event.shiftKey,
              transformMode: editorTransformModeRef.current,
            };
            controls.enabled = false;
          }
          // Keep decoration clicks and misses inside this tool. A miss is
          // handled as a ground placement on pointer-up; it must never start
          // dragging a building underneath it.
          return;
        }
        if (activeTool === "terrain") {
          if (editorBrushActiveRef.current) {
            pointerDown.brushPoints = [];
            const groundHit = terrainMeshRef.current
              ? raycaster.intersectObject(terrainMeshRef.current, false)[0]?.point
              : raycaster.ray.intersectPlane(new THREE.Plane(new THREE.Vector3(0, 1, 0), 0), new THREE.Vector3());
            if (groundHit) pointerDown.brushPoints.push({
              x: THREE.MathUtils.clamp(groundHit.x / (WORLD_WIDTH * VILLAGE_LAYOUT_X_SCALE) + 0.5, 0, 1),
              z: THREE.MathUtils.clamp(groundHit.z / GROUND_DEPTH + 0.5, 0, 1),
            });
          }
          return;
        }
        if (activeTool !== "buildings") return;
        const hits = raycaster.intersectObjects(buildingsRoot.children, true);
        const hit = hits.find((entry) => findBuildingId(entry.object));
        const id = hit ? findBuildingId(hit.object) : null;
        const building = id ? renderableRef.current.find((item) => item.id === id) : undefined;
        if (id && building) {
          event.preventDefault();
          event.stopImmediatePropagation();
          pointerDown.buildingId = id;
          const tileKey = getVillageTileKey(building.positionX, building.positionY);
          const locked = normalizedLayoutRef.current.editor?.buildings?.[tileKey]?.locked;
          if (!locked) {
            const node = buildingNodesRef.current.get(id);
            const anchor = resolveVillageAnchor(normalizedLayoutRef.current, building.positionX, building.positionY, building.type);
            if (node) {
              pointerDown.anchor = anchor;
              pointerDown.dragAnchor = anchor;
              pointerDown.dragNode = node;
              pointerDown.dragStartPosition = node.root.position.clone();
              pointerDown.dragPlane = new THREE.Plane(new THREE.Vector3(0, 1, 0), -node.root.position.y);
              pointerDown.dragStartWorld = raycaster.ray.intersectPlane(pointerDown.dragPlane, new THREE.Vector3());
              pointerDown.controlsEnabled = controls.enabled;
              controls.enabled = false;
            }
          }
        }
      } else if (event.pointerType === "touch" && !interactionsDisabledRef.current) {
        // A finger tap on a building selects it. Camera panning starts on open
        // ground, while two-finger zoom remains handled by OrbitControls.
        pointer.set(((event.clientX - rect.left) / rect.width) * 2 - 1, -((event.clientY - rect.top) / rect.height) * 2 + 1);
        raycaster.setFromCamera(pointer, camera);
        const hit = raycaster.intersectObjects(buildingsRoot.children, true).find((entry) => findBuildingId(entry.object));
        const buildingId = hit ? findBuildingId(hit.object) : null;
        if (buildingId) {
          pointerDown.buildingId = buildingId;
          controls.enabled = false;
        }
      }
    };
    const onPointerUp = (event: PointerEvent) => {
      if (editorModeRef.current && editorToolRef.current === "decorations") {
        event.preventDefault();
        event.stopImmediatePropagation();
      }
      if (!pointerDown || (editorModeRef.current && pointerDown.pointerId !== event.pointerId)) return;
      const gesture = pointerDown;
      if (editorModeRef.current && editorToolRef.current === "buildings" && gesture.buildingId) {
        event.preventDefault();
        event.stopImmediatePropagation();
      }
      if (renderer.domElement.hasPointerCapture(event.pointerId)) renderer.domElement.releasePointerCapture(event.pointerId);
      controls.enabled = gesture.controlsEnabled;
      const deltaX = event.clientX - pointerDown.x;
      const deltaY = event.clientY - pointerDown.y;
      const moved = Math.hypot(deltaX, deltaY) > 7;
      if (gesture.brushGesture && gesture.brushPoints?.length) {
        onEditorBrushStrokeRef.current?.(gesture.brushPoints);
        pointerDown = null;
        return;
      }
      if (gesture.panGesture) {
        pointerDown = null;
        return;
      }
      if (gesture.decoration) {
        if (moved && gesture.decoration.dragActive) {
          const snap = (value: number) => snapEditorToGridRef.current ? Math.round(value * 24) / 24 : value;
          const point = {
            x: THREE.MathUtils.clamp(snap(gesture.decoration.root.position.x / (WORLD_WIDTH * VILLAGE_LAYOUT_X_SCALE) + 0.5), 0, 1),
            z: THREE.MathUtils.clamp(snap(gesture.decoration.root.position.z / GROUND_DEPTH + 0.5), 0, 1),
          };
          onDecorationPositionChangeRef.current?.({
            id: gesture.decoration.id,
            point,
            asset: gesture.decoration.asset,
            scale: Number(gesture.decoration.root.userData.decorationScale ?? gesture.decoration.root.scale.x),
            rotation: Number(gesture.decoration.root.userData.decorationRotation ?? gesture.decoration.root.rotation.y),
            mode: gesture.decoration.transformMode,
          });
        } else if (!moved) {
          const location = gesture.decoration.root.userData.terrainPosition as { x?: number; z?: number } | undefined;
          const point = location && Number.isFinite(location.x) && Number.isFinite(location.z)
            ? { x: location.x! / (WORLD_WIDTH * VILLAGE_LAYOUT_X_SCALE) + 0.5, z: location.z! / GROUND_DEPTH + 0.5 }
            : undefined;
          onSelectDecorationRef.current?.({ id: gesture.decoration.id, asset: gesture.decoration.asset, point, scale: gesture.decoration.scale, rotation: gesture.decoration.rotation, additive: gesture.decoration.additive });
        }
        pointerDown = null;
        return;
      }
      if (moved && gesture.roadPoint) {
        const rect = renderer.domElement.getBoundingClientRect();
        const snap = (value: number) => snapEditorToGridRef.current ? Math.round(value * 24) / 24 : value;
        const point = {
          x: THREE.MathUtils.clamp(snap(gesture.roadPoint.point.x + deltaX * WORLD_WIDTH * VILLAGE_LAYOUT_X_SCALE / Math.max(1, rect.width * camera.zoom)), 0, 1),
          z: THREE.MathUtils.clamp(snap(gesture.roadPoint.point.z + deltaY * GROUND_DEPTH / Math.max(1, rect.height * camera.zoom * Math.cos(CAMERA_POLAR))), 0, 1),
        };
        onRoadPointChangeRef.current?.({ ...gesture.roadPoint, point });
        pointerDown = null;
        return;
      }
      if (moved && editorModeRef.current && gesture.dragActive && gesture.dragAnchor && gesture.buildingId) {
        const building = renderableRef.current.find((item) => item.id === gesture.buildingId);
        if (building) onAnchorChangeRef.current?.({ tileKey: getVillageTileKey(building.positionX, building.positionY), anchor: gesture.dragAnchor });
        pointerDown = null;
        return;
      }
      if (!moved && editorModeRef.current) {
        const rect = renderer.domElement.getBoundingClientRect();
        pointer.set(((event.clientX - rect.left) / rect.width) * 2 - 1, -((event.clientY - rect.top) / rect.height) * 2 + 1);
        raycaster.setFromCamera(pointer, camera);
        const hit = editorToolRef.current === "buildings"
          ? raycaster.intersectObjects(buildingsRoot.children, true).find((entry) => findBuildingId(entry.object))
          : null;
        const buildingId = hit ? findBuildingId(hit.object) : null;
        if (buildingId) {
          onSelectRef.current(buildingId, gesture.additive);
        } else if (!pointerDown.roadPoint && (editorToolRef.current === "roads" || editorToolRef.current === "decorations" || editorToolRef.current === "terrain")) {
          const terrainHit = terrainMeshRef.current ? raycaster.intersectObject(terrainMeshRef.current, false)[0] : null;
          const groundPoint = terrainHit?.point ?? raycaster.ray.intersectPlane(new THREE.Plane(new THREE.Vector3(0, 1, 0), 0), new THREE.Vector3());
          if (groundPoint) {
            let snapped = { x: groundPoint.x, z: groundPoint.z };
            if (editorToolRef.current !== "terrain" && normalizedLayoutRef.current.editor?.snapToBuildings !== false) {
              let nearestBuilding: { building: VillageBuilding; position: { x: number; z: number }; distance: number } | null = null;
              for (const building of renderableRef.current) {
                const position = worldPosition(normalizedLayoutRef.current, building);
                const distance = Math.hypot(groundPoint.x - position.x, groundPoint.z - position.z);
                if (!nearestBuilding || distance < nearestBuilding.distance) nearestBuilding = { building, position, distance };
              }
              if (nearestBuilding && nearestBuilding.distance < villageNavigationRadius(nearestBuilding.building.type) + 0.9) {
                const dx = groundPoint.x - nearestBuilding.position.x;
                const dz = groundPoint.z - nearestBuilding.position.z;
                const length = Math.max(0.001, Math.hypot(dx, dz));
                const radius = villageNavigationRadius(nearestBuilding.building.type) + 0.42;
                snapped = { x: nearestBuilding.position.x + dx / length * radius, z: nearestBuilding.position.z + dz / length * radius };
              }
            }
            const snap = (value: number) => editorToolRef.current !== "terrain" && snapEditorToGridRef.current ? Math.round(value * 24) / 24 : value;
            const x = THREE.MathUtils.clamp(snap(snapped.x / (WORLD_WIDTH * VILLAGE_LAYOUT_X_SCALE) + 0.5), 0, 1);
            const z = THREE.MathUtils.clamp(snap(snapped.z / GROUND_DEPTH + 0.5), 0, 1);
            const snappedPoint = { x, z };
            if (editorToolRef.current !== "terrain") {
              let closestRoadPoint: { point: { x: number; z: number }; distance: number } | null = null;
              for (const road of normalizedLayoutRef.current.roads) {
                for (let index = 0; index < road.points.length - 1; index++) {
                  const from = road.points[index];
                  const to = road.points[index + 1];
                  const ax = (from.x - 0.5) * WORLD_WIDTH * VILLAGE_LAYOUT_X_SCALE;
                  const az = (from.z - 0.5) * GROUND_DEPTH;
                  const bx = (to.x - 0.5) * WORLD_WIDTH * VILLAGE_LAYOUT_X_SCALE;
                  const bz = (to.z - 0.5) * GROUND_DEPTH;
                  const vx = bx - ax; const vz = bz - az;
                  const amount = THREE.MathUtils.clamp(((snapped.x - ax) * vx + (snapped.z - az) * vz) / Math.max(0.001, vx * vx + vz * vz), 0, 1);
                  const x = ax + vx * amount; const z = az + vz * amount;
                  const distance = Math.hypot(snapped.x - x, snapped.z - z);
                  if (!closestRoadPoint || distance < closestRoadPoint.distance) closestRoadPoint = {
                    point: { x: THREE.MathUtils.lerp(from.x, to.x, amount), z: THREE.MathUtils.lerp(from.z, to.z, amount) },
                    distance,
                  };
                }
              }
              if (normalizedLayoutRef.current.editor?.snapToRoads !== false && closestRoadPoint && closestRoadPoint.distance < 0.72) Object.assign(snappedPoint, closestRoadPoint.point);
            }
            onEditorGroundClickRef.current?.(snappedPoint);
          }
        }
      }
      if (!moved && !interactionsDisabledRef.current && !editorModeRef.current) {
        const rect = renderer.domElement.getBoundingClientRect();
        pointer.set(((event.clientX - rect.left) / rect.width) * 2 - 1, -((event.clientY - rect.top) / rect.height) * 2 + 1);
        raycaster.setFromCamera(pointer, camera);
        const hits = raycaster.intersectObjects(buildingsRoot.children, true);
        const hit = hits.find((entry) => findBuildingId(entry.object));
        const buildingId = hit ? findBuildingId(hit.object) : null;
        if (buildingId) {
          onSelectRef.current(buildingId);
          const building = renderableRef.current.find((item) => item.id === buildingId);
          if (building) {
            const position = worldPosition(normalizedLayoutRef.current, building);
            playVillageBuildingAccent(building.type, position);
          }
        }
      }
      pointerDown = null;
    };
    const onPointerCancel = (event: PointerEvent) => {
      if (editorModeRef.current && editorToolRef.current === "decorations") {
        event.preventDefault();
        event.stopImmediatePropagation();
      }
      if (!pointerDown || (editorModeRef.current && pointerDown.pointerId !== event.pointerId)) return;
      const gesture = pointerDown;
      if (gesture.dragNode && gesture.dragStartPosition) {
        if (dragRenderFrame) window.cancelAnimationFrame(dragRenderFrame);
        dragRenderFrame = 0;
        gesture.dragNode.root.position.copy(gesture.dragStartPosition);
        gesture.dragNode.position.copy(gesture.dragStartPosition);
        render();
      }
      if (gesture.decoration) {
        gesture.decoration.root.position.copy(gesture.decoration.startPosition);
        gesture.decoration.root.userData.terrainPosition = { x: gesture.decoration.startPosition.x, z: gesture.decoration.startPosition.z };
        render();
      }
      controls.enabled = gesture.controlsEnabled;
      if (renderer.domElement.hasPointerCapture(event.pointerId)) renderer.domElement.releasePointerCapture(event.pointerId);
      pointerDown = null;
    };
    const onPointerMove = (event: PointerEvent) => {
      const decorationToolGesture = editorModeRef.current && editorToolRef.current === "decorations";
      if (decorationToolGesture) {
        event.preventDefault();
        event.stopImmediatePropagation();
      }
      if (!editorModeRef.current || !pointerDown || pointerDown.pointerId !== event.pointerId) return;
      if (pointerDown.brushPoints) {
        const distance = Math.hypot(event.clientX - pointerDown.lastBrushX, event.clientY - pointerDown.lastBrushY);
        if (Math.hypot(event.clientX - pointerDown.x, event.clientY - pointerDown.y) <= 7) return;
        pointerDown.brushGesture = true;
        if (distance < 5) return;
        pointerDown.lastBrushX = event.clientX;
        pointerDown.lastBrushY = event.clientY;
        const rect = renderer.domElement.getBoundingClientRect();
        pointer.set(((event.clientX - rect.left) / rect.width) * 2 - 1, -((event.clientY - rect.top) / rect.height) * 2 + 1);
        raycaster.setFromCamera(pointer, camera);
        const ground = terrainMeshRef.current
          ? raycaster.intersectObject(terrainMeshRef.current, false)[0]?.point
          : raycaster.ray.intersectPlane(new THREE.Plane(new THREE.Vector3(0, 1, 0), 0), new THREE.Vector3());
        if (ground) pointerDown.brushPoints.push({
          x: THREE.MathUtils.clamp(ground.x / (WORLD_WIDTH * VILLAGE_LAYOUT_X_SCALE) + 0.5, 0, 1),
          z: THREE.MathUtils.clamp(ground.z / GROUND_DEPTH + 0.5, 0, 1),
        });
        return;
      }
      if (pointerDown.decoration && !pointerDown.decoration.startWorld) return;
      if (pointerDown.decoration?.startWorld) {
        const decoration = pointerDown.decoration;
        const startWorld = decoration.startWorld;
        if (!startWorld) return;
        const deltaX = event.clientX - pointerDown.x;
        const deltaY = event.clientY - pointerDown.y;
        if (Math.hypot(deltaX, deltaY) <= 7) return;
        const rect = renderer.domElement.getBoundingClientRect();
        pointer.set(((event.clientX - rect.left) / rect.width) * 2 - 1, -((event.clientY - rect.top) / rect.height) * 2 + 1);
        raycaster.setFromCamera(pointer, camera);
        const dragPlane = new THREE.Plane(new THREE.Vector3(0, 1, 0), -decoration.startPosition.y);
        const currentWorld = raycaster.ray.intersectPlane(dragPlane, new THREE.Vector3());
        if (!currentWorld) return;
        event.preventDefault();
        event.stopImmediatePropagation();
        decoration.dragActive = true;
        const worldDeltaX = currentWorld.x - startWorld.x;
        if (decoration.transformMode === "rotate") {
          const rotation = decoration.startRotation + (event.clientX - pointerDown.x) * 0.01;
          decoration.root.rotation.y = rotation;
          decoration.root.userData.decorationRotation = rotation;
        } else if (decoration.transformMode === "scale") {
          const scale = THREE.MathUtils.clamp(decoration.startScale * Math.exp(-(event.clientY - pointerDown.y) * 0.004), 0.25, 3);
          decoration.root.scale.setScalar(scale);
          decoration.root.userData.decorationScale = scale;
        } else {
          const snapped = snapEditorPosition(normalizedLayoutRef.current, renderableRef.current, {
            x: decoration.startPosition.x + worldDeltaX,
            z: decoration.startPosition.z + currentWorld.z - startWorld.z,
          }, decoration.id, snapEditorToGridRef.current);
          decoration.root.position.set(snapped.x, terrainHeightForLayout(normalizedLayoutRef.current, snapped.x, snapped.z), snapped.z);
          decoration.root.userData.terrainPosition = snapped;
        }
        queueDragRender();
        return;
      }
      if (pointerDown.dragNode && pointerDown.dragStartWorld && pointerDown.dragStartPosition && pointerDown.dragPlane && pointerDown.anchor) {
        const deltaX = event.clientX - pointerDown.x;
        const deltaY = event.clientY - pointerDown.y;
        if (Math.hypot(deltaX, deltaY) <= 7) return;
        const rect = renderer.domElement.getBoundingClientRect();
        pointer.set(((event.clientX - rect.left) / rect.width) * 2 - 1, -((event.clientY - rect.top) / rect.height) * 2 + 1);
        raycaster.setFromCamera(pointer, camera);
        const currentWorld = raycaster.ray.intersectPlane(pointerDown.dragPlane, new THREE.Vector3());
        if (!currentWorld) return;
        event.preventDefault();
        event.stopImmediatePropagation();
        pointerDown.dragActive = true;
        const deltaWorldX = currentWorld.x - pointerDown.dragStartWorld.x;
        const deltaWorldZ = currentWorld.z - pointerDown.dragStartWorld.z;
        const snap = (value: number) => snapEditorToGridRef.current ? Math.round(value * 24) / 24 : value;
        let anchor = pointerDown.dragTransformMode === "rotate"
          ? { ...pointerDown.anchor, rotation: (pointerDown.anchor.rotation ?? 0) + deltaX * 0.01 }
          : pointerDown.dragTransformMode === "scale"
            ? { ...pointerDown.anchor, scale: THREE.MathUtils.clamp((pointerDown.anchor.scale ?? 1) * Math.exp(-deltaY * 0.004), 0.35, 3) }
            : {
                ...pointerDown.anchor,
                x: THREE.MathUtils.clamp(snap(pointerDown.anchor.x + deltaWorldX / (WORLD_WIDTH * VILLAGE_LAYOUT_X_SCALE)), 0, 1),
                y: THREE.MathUtils.clamp(snap(pointerDown.anchor.y + deltaWorldZ / GROUND_DEPTH), 0, 1),
              };
        const movingBuilding = renderableRef.current.find((building) => building.id === pointerDown?.buildingId);
        const visualOffsetX = movingBuilding?.type === "GOLD_MINE" ? -0.9 * VILLAGE_LAYOUT_X_SCALE : 0;
        let nextX = ((anchor.x - 0.5) * WORLD_WIDTH + visualOffsetX / VILLAGE_LAYOUT_X_SCALE) * VILLAGE_LAYOUT_X_SCALE;
        let nextZ = (anchor.y - 0.5) * GROUND_DEPTH;
        if (movingBuilding && pointerDown.dragTransformMode === "translate") {
          for (const other of renderableRef.current) {
            if (other.id === movingBuilding.id) continue;
            const otherPosition = worldPosition(normalizedLayoutRef.current, other);
            const dx = nextX - otherPosition.x; const dz = nextZ - otherPosition.z;
            const distance = Math.hypot(dx, dz);
            const minimum = (villageNavigationRadius(movingBuilding.type) + villageNavigationRadius(other.type)) * 0.48;
            if (distance >= minimum) continue;
            const directionX = distance > 0.001 ? dx / distance : 1;
            const directionZ = distance > 0.001 ? dz / distance : 0;
            nextX = otherPosition.x + directionX * minimum;
            nextZ = otherPosition.z + directionZ * minimum;
            anchor = {
              ...anchor,
              x: THREE.MathUtils.clamp((nextX - visualOffsetX) / (WORLD_WIDTH * VILLAGE_LAYOUT_X_SCALE) + 0.5, 0, 1),
              y: THREE.MathUtils.clamp(nextZ / GROUND_DEPTH + 0.5, 0, 1),
            };
          }
        }
        pointerDown.dragAnchor = anchor;
        const nextY = terrainHeightForLayout(normalizedLayoutRef.current, nextX, nextZ);
        pointerDown.dragNode.root.position.set(nextX, nextY, nextZ);
        pointerDown.dragNode.position.set(nextX, nextY, nextZ);
        pointerDown.dragNode.root.rotation.y = anchor.rotation ?? 0;
        pointerDown.dragNode.root.scale.setScalar(anchor.scale ?? 1);
        queueDragRender();
        return;
      }
      // The editor camera stays anchored while objects, roads, or terrain are
      // being edited. Camera zoom remains available through OrbitControls.
      if (editorModeRef.current || pointerDown.buildingId || pointerDown.roadPoint) return;
      const deltaX = event.clientX - pointerDown.x;
      const deltaY = event.clientY - pointerDown.y;
      if (Math.hypot(deltaX, deltaY) <= 7) return;
      pointerDown.panGesture = true;
      const rect = renderer.domElement.getBoundingClientRect();
      const worldPerPixelX = (camera.right - camera.left) / Math.max(1, rect.width * camera.zoom);
      const worldPerPixelZ = (camera.top - camera.bottom) / Math.max(1, rect.height * camera.zoom * Math.cos(CAMERA_POLAR));
      const nextX = pointerDown.targetX - deltaX * worldPerPixelX;
      // Screen Y grows down while the camera's world Z axis projects upward;
      // invert this delta so the village follows the pointer like a map.
      const nextZ = pointerDown.targetZ - deltaY * worldPerPixelZ;
      camera.position.x = pointerDown.cameraX + (nextX - pointerDown.targetX);
      camera.position.z = pointerDown.cameraZ + (nextZ - pointerDown.targetZ);
      controls.target.set(nextX, 0, nextZ);
      controls.update();
      render();
    };
    const onDoubleClick = (event: MouseEvent) => {
      if (editorModeRef.current) {
        event.preventDefault();
        event.stopImmediatePropagation();
        return;
      }
      const frame = villageFrame(normalizedLayoutRef.current, renderableRef.current);
      controls.target.set(frame.x, 0, frame.z);
      camera.zoom = initialSceneZoom(lastAspect, normalizedLayoutRef.current, renderableRef.current);
      controls.enablePan = !editorModeRef.current && camera.zoom > controls.minZoom * 1.015;
      camera.updateProjectionMatrix();
      controls.update();
      render();
    };
    renderer.domElement.addEventListener("pointerdown", onPointerDown, true);
    renderer.domElement.addEventListener("pointerup", onPointerUp, true);
    renderer.domElement.addEventListener("pointercancel", onPointerCancel, true);
    renderer.domElement.addEventListener("pointermove", onPointerMove, true);
    renderer.domElement.addEventListener("dblclick", onDoubleClick, true);
    renderer.domElement.addEventListener("contextmenu", preventContextMenu);

    const resize = () => {
      if (disposed) return;
      const width = host.clientWidth;
      const height = host.clientHeight;
      if (!width || !height) return;
      renderer.setPixelRatio(currentPixelRatio);
      renderer.setSize(width, height, false);
      const nextAspect = width / height;
      const relativeZoom = camera.zoom / sceneZoom(lastAspect, normalizedLayoutRef.current, renderableRef.current);
      const nextCameraHeight = cameraHeightForAspect(nextAspect);
      camera.left = (-nextCameraHeight * nextAspect) / 2;
      camera.right = (nextCameraHeight * nextAspect) / 2;
      camera.top = nextCameraHeight / 2;
      camera.bottom = -nextCameraHeight / 2;
      controls.minZoom = sceneZoom(nextAspect, normalizedLayoutRef.current, renderableRef.current);
      camera.zoom = Math.max(controls.minZoom, Math.min(controls.maxZoom, sceneZoom(nextAspect, normalizedLayoutRef.current, renderableRef.current) * relativeZoom));
      controls.enablePan = !editorModeRef.current && camera.zoom > controls.minZoom * 1.015;
      camera.updateProjectionMatrix();
      controls.update();
      lastAspect = nextAspect;
      setVillageAudioZoom(camera.zoom / sceneZoom(nextAspect, normalizedLayoutRef.current, renderableRef.current));
      render();
    };
    resizeObserver = new ResizeObserver(resize);
    resizeObserver.observe(host);

    const loadEnvironment = async () => {
      try {
        const terrain = createVillageTerrain(normalizedLayoutRef.current);
        terrainMeshRef.current = terrain;
        environmentRoot.add(terrain);
        applyDayNightLighting();
        const natureRefs: Array<{ name: string; family: "quaterniusNature"; chance: number; scale: number }> = [
          { name: "CommonTree_1", family: "quaterniusNature", chance: 0.17, scale: 0.43 },
          { name: "CommonTree_2", family: "quaterniusNature", chance: 0.14, scale: 0.4 },
          { name: "CommonTree_3", family: "quaterniusNature", chance: 0.13, scale: 0.37 },
          { name: "Bush_Common", family: "quaterniusNature", chance: 0.14, scale: 0.72 },
          { name: "Bush_Common_Flowers", family: "quaterniusNature", chance: 0.12, scale: 0.7 },
          { name: "Grass_Common_Tall", family: "quaterniusNature", chance: 0.13, scale: 0.72 },
          { name: "Rock_Medium_1", family: "quaterniusNature", chance: 0.09, scale: 0.43 },
          { name: "Rock_Medium_2", family: "quaterniusNature", chance: 0.08, scale: 0.45 },
        ];
        const natureModels = await Promise.all(natureRefs.map(async (entry) => {
          try { return [entry, await loadModel({ family: entry.family, name: entry.name })] as const; }
          catch { return [entry, null] as const; }
        }));
        if (disposed) return;

        const currentBuildings = renderableRef.current;
        const center = currentBuildings.find((building) => building.type === "TOWN_HALL");
        const buildingPositions = currentBuildings.map((building) => worldPosition(normalizedLayoutRef.current, building));
        const minX = Math.min(...buildingPositions.map((position) => position.x));
        const maxX = Math.max(...buildingPositions.map((position) => position.x));
        const minZ = Math.min(...buildingPositions.map((position) => position.z));
        const maxZ = Math.max(...buildingPositions.map((position) => position.z));
        const villageRadiusX = (maxX - minX) / 2 + 3.2;
        const villageRadiusZ = (maxZ - minZ) / 2 + 2.6;
        const villageCenterX = (minX + maxX) / 2;
        const villageCenterZ = (minZ + maxZ) / 2;

        const forestRandom = createRandom(0x57a6e1a);
        const placementsByModel = new Map<string, { template: THREE.Group; placements: NaturePlacement[] }>();
        let placed = 0;
        for (let attempt = 0; attempt < 440 && placed < 64; attempt++) {
          const angle = forestRandom() * Math.PI * 2;
          const radius = Math.max(villageRadiusX, villageRadiusZ) + 6 + forestRandom() * 10;
          const x = Math.cos(angle) * radius * 1.08;
          const z = Math.sin(angle) * radius * 0.92;
          if (Math.abs(x - villageCenterX) < villageRadiusX + 3.2 && Math.abs(z - villageCenterZ) < villageRadiusZ + 3.2) continue;

          const pick = forestRandom() * 100;
          let cumulative = 0;
          const selected = natureModels.find(([entry]) => {
            cumulative += entry.chance * 100;
            return pick < cumulative;
          }) ?? natureModels[1];
          const [entry, template] = selected;
          if (!template) continue;
          const batch = placementsByModel.get(entry.name) ?? { template, placements: [] };
          batch.placements.push({
            position: new THREE.Vector3(x, terrainHeightForLayout(normalizedLayoutRef.current, x, z), z),
            rotationY: forestRandom() * Math.PI * 2,
            scale: entry.scale * (0.84 + forestRandom() * 0.34),
          });
          placementsByModel.set(entry.name, batch);
          placed++;
        }
        for (const { template, placements } of placementsByModel.values()) {
          environmentRoot.add(createInstancedNature(template, placements, nightVegetationMaterialsRef.current));
        }
        // The first lighting pass runs before the asynchronous nature models arrive.
        // Reapply it so the newly loaded foliage immediately matches the current hour.
        applyDayNightLighting();

      } catch (error) {
        console.warn("[Village3D] No se pudo cargar el terreno KayKit; se usa el suelo de reserva.", error);
      }
      if (disposed) return;
      sceneLoadDurationRef.current = Math.round(performance.now() - sceneStartedAt);
      readyRef.current = true;
      setSceneReady(true);
      render();
    };
    void loadEnvironment();

    const ensureConstructionWorkers = (node: SceneBuilding) => {
      if (node.workersLoaded) return;
      node.workersLoaded = true;
      void loadWorkerModel().then((gltf) => {
        if (disposed || buildingNodesRef.current.get(node.id) !== node) return;
        const clips = gltf.animations;
        const workClip = clips.find((clip) => clip.name === "PickUp") ?? clips.find((clip) => clip.name === "Interact");
        const idleClip = clips.find((clip) => clip.name === "Idle");
        for (let index = 0; index < 2; index++) {
          const worker = cloneSkeleton(gltf.scene);
          const bounds = new THREE.Box3().setFromObject(worker);
          const height = Math.max(0.001, bounds.getSize(new THREE.Vector3()).y);
          const scale = 0.88 / height;
          worker.scale.setScalar(scale);
          worker.position.set(index === 0 ? -1.2 : 1.2, Math.max(0, -bounds.min.y * scale), index === 0 ? 0.95 : -0.95);
          worker.rotation.y = index === 0 ? -Math.PI / 4 : Math.PI * 0.75;
          worker.userData.pickThrough = true;
          worker.traverse((part) => {
            part.userData.pickThrough = true;
            if (part instanceof THREE.Mesh) {
              part.castShadow = true;
              part.receiveShadow = true;
            }
          });
          node.workers.add(worker);
          const mixer = new THREE.AnimationMixer(worker);
          const clip = index === 0 ? workClip ?? idleClip : idleClip ?? workClip;
          if (clip) {
            mixer.clipAction(clip).setLoop(THREE.LoopRepeat, Infinity).play();
            mixer.update(index * 0.7);
          }
          node.workerMixers.push(mixer);
        }
        render();
      }).catch((error) => {
        console.warn("[Village3D] No se pudieron cargar los obreros animados.", error);
      });
    };

    const updateTimers = window.setInterval(() => {
      const now = Date.now();
      let changed = false;
      const activeConstruction: SceneBuilding[] = [];
      for (const node of buildingNodesRef.current.values()) {
        const queue = queueMapRef.current.get(node.id);
        if (!queue) {
          node.workers.visible = false;
          node.soundPhase = null;
          setConstructionReveal(node.root, 1);
          if (node.timer?.visible) {
            node.timer.visible = false;
            changed = true;
          }
          continue;
        }
        const remaining = Math.max(0, Math.ceil((Date.parse(queue.completesAt) - now) / 1000));
        if (remaining > 0) {
          const progress = queueProgress(queue, now);
          const phase = constructionPhase(progress);
          activeConstruction.push(node);
          setConstructionReveal(node.root, progress);
          const label = `${phase.label} · ${countdown(remaining)}`;
          updatePlaque(node.timer, label);
          node.timer && (node.timer.visible = true);
          if (phase.sound !== node.soundPhase) {
            node.soundPhase = phase.sound;
            playVillageConstructionStep(phase.sound, { x: node.position.x, z: node.position.z });
          }
          changed = true;
        } else {
          if (node.timer?.visible) {
            node.timer.visible = false;
            changed = true;
          }
          node.workers.visible = false;
          node.soundPhase = null;
          setConstructionReveal(node.root, 1);
        }
      }
      activeConstruction.forEach((node, index) => {
        node.workers.visible = index < 2;
        if (index < 2) ensureConstructionWorkers(node);
      });
      updateVillageConstructionSite(activeConstruction[0]
        ? { x: activeConstruction[0].position.x, z: activeConstruction[0].position.z }
        : null);
      if (changed) render();
    }, 1000);

    render();
    return () => {
      disposed = true;
      window.cancelAnimationFrame(animationFrame);
      readyRef.current = false;
      generationRef.current++;
      window.clearInterval(updateTimers);
      resizeObserver?.disconnect();
      controls.removeEventListener("change", onControlsChange);
      controls.dispose();
      renderer.domElement.removeEventListener("pointerdown", onPointerDown, true);
      renderer.domElement.removeEventListener("pointerup", onPointerUp, true);
      renderer.domElement.removeEventListener("pointercancel", onPointerCancel, true);
      renderer.domElement.removeEventListener("pointermove", onPointerMove, true);
      renderer.domElement.removeEventListener("dblclick", onDoubleClick, true);
      renderer.domElement.removeEventListener("contextmenu", preventContextMenu);
      if (dragRenderFrame) window.cancelAnimationFrame(dragRenderFrame);
      for (const node of buildingNodesRef.current.values()) {
        disposeBuildingInstance(node.root);
        for (const sprite of [node.title, node.timer]) {
          sprite?.material.map?.dispose();
          sprite?.material.dispose();
        }
      }
      nightLightingRoot.traverse((object) => {
        if (!(object instanceof THREE.Mesh)) return;
        object.geometry.dispose();
        const materials = Array.isArray(object.material) ? object.material : [object.material];
        materials.forEach((material) => material.dispose());
      });
      nightVegetationMaterialsRef.current.forEach(({ material }) => material.dispose());
      nightVegetationMaterialsRef.current = [];
      sun.shadow.map?.dispose();
      buildingNodesRef.current.clear();
      walkersRef.current.forEach((walker) => walker.mixer.stopAllAction());
      walkersRef.current = [];
      walkingRootRef.current = null;
      roadsRootRef.current = null;
      terrainMeshRef.current = null;
      terrainPaintRef.current = null;
      environmentRootRef.current = null;
      fallbackGroundRef.current = null;
      nightLightingRootRef.current = null;
      layoutFeaturesRootRef.current = null;
      decorationsRootRef.current = null;
      villageRoadNodesRef.current = [];
      updateVillageConstructionSite(null);
      renderer.dispose();
      renderer.domElement.remove();
      rendererRef.current = null;
      sceneRef.current = null;
      cameraRef.current = null;
      controlsRef.current = null;
      buildingRootRef.current = null;
    };
  }, [render]);

  useEffect(() => {
    const root = layoutFeaturesRootRef.current;
    if (!sceneReady || !root) return;
    let cancelled = false;
    const clearFeatures = () => {
      root.traverse((object) => {
        if (!object.userData.ownedEditorOverlay) return;
        if (object instanceof THREE.Mesh || object instanceof THREE.LineSegments) {
          object.geometry.dispose();
          const material = Array.isArray(object.material) ? object.material : [object.material];
          material.forEach((entry) => entry.dispose());
        }
      });
      root.clear();
    };
    clearFeatures();
    void Promise.all([
      loadModel({ family: "buildings", name: "wall_straight" }).catch(() => null),
      loadModel({ family: "buildings", name: "wall_straight_gate" }).catch(() => null),
    ]).then(([wallStraight, wallGate]) => {
      if (cancelled || layoutFeaturesRootRef.current !== root) return;
      const center = renderableBuildings.find((building) => building.type === "TOWN_HALL");
      const wall = normalizedLayout.wall;
      if (wall.enabled && center && wallStraight && wallGate && renderableBuildings.length > 3) {
        const bounds = renderableBuildings.map((building) => {
          const position = worldPosition(normalizedLayout, building);
          const radius = Math.max(1.8, villageNavigationRadius(building.type) * 0.82);
          return { ...position, radius };
        });
        const minX = Math.min(...bounds.map((position) => position.x - position.radius));
        const maxX = Math.max(...bounds.map((position) => position.x + position.radius));
        const minZ = Math.min(...bounds.map((position) => position.z - position.radius));
        const maxZ = Math.max(...bounds.map((position) => position.z + position.radius));
        const centerX = (minX + maxX) / 2;
        const centerZ = (minZ + maxZ) / 2;
        const radiusX = wall.width !== undefined ? Math.max(5.8, wall.width * 0.5) : Math.max(5.8, (maxX - minX) / 2 + wall.clearanceX);
        const radiusZ = wall.depth !== undefined ? Math.max(3.6, wall.depth * (GROUND_DEPTH / 26.9) * 0.5) : Math.max(3.6, (maxZ - minZ) / 2 + wall.clearanceZ);
        const sides = [
          { id: "north", start: new THREE.Vector2(-radiusX, -radiusZ), end: new THREE.Vector2(radiusX, -radiusZ) },
          { id: "east", start: new THREE.Vector2(radiusX, -radiusZ), end: new THREE.Vector2(radiusX, radiusZ) },
          { id: "south", start: new THREE.Vector2(radiusX, radiusZ), end: new THREE.Vector2(-radiusX, radiusZ) },
          { id: "west", start: new THREE.Vector2(-radiusX, radiusZ), end: new THREE.Vector2(-radiusX, -radiusZ) },
        ];
        const wallRoot = new THREE.Group();
        wallRoot.name = "kaykit-stone-perimeter";
        for (const side of sides) {
          const length = side.start.distanceTo(side.end);
          const intervals = Math.max(2, Math.ceil(length / 1.9));
          const gateIndex = Math.floor(intervals / 2);
          for (let index = 0; index < intervals; index++) {
            const progress = (index + 0.5) / intervals;
            const x = centerX + THREE.MathUtils.lerp(side.start.x, side.end.x, progress);
            const z = centerZ + THREE.MathUtils.lerp(side.start.y, side.end.y, progress);
            const isGate = side.id === wall.gateSide && index === gateIndex;
            const segment = (isGate ? wallGate : wallStraight).clone(true);
            segment.position.set(x, terrainHeightForLayout(normalizedLayout, x, z) + 0.01, z);
            segment.userData.terrainPosition = { x, z, offset: 0.01 };
            segment.rotation.y = Math.atan2(-(side.end.y - side.start.y), side.end.x - side.start.x);
            segment.scale.set(1, isGate ? 1.12 : 1.05, 1);
            segment.traverse((node) => {
              node.userData.pickThrough = true;
              if (node instanceof THREE.Mesh) {
                node.castShadow = true;
                node.receiveShadow = true;
              }
            });
            wallRoot.add(segment);
          }
        }
        root.add(wallRoot);
      }
      if (editorMode && showEditorGrid) {
        const grid = new THREE.GridHelper(WORLD_WIDTH * VILLAGE_LAYOUT_X_SCALE, 24, 0xe3b45b, 0xdbc58d);
        grid.scale.z = GROUND_DEPTH / (WORLD_WIDTH * VILLAGE_LAYOUT_X_SCALE);
        grid.position.y = 0.045;
        grid.userData.ownedEditorOverlay = true;
        const gridMaterials = Array.isArray(grid.material) ? grid.material : [grid.material];
        for (const material of gridMaterials) {
          material.transparent = true;
          material.opacity = 0.22;
          material.depthWrite = false;
        }
        root.add(grid);
      }
      if (editorMode && showEditorSafeAreas) {
        for (const building of renderableBuildings) {
          const position = worldPosition(normalizedLayout, building);
          const radius = villageNavigationRadius(building.type);
          const area = new THREE.Mesh(
            new THREE.RingGeometry(radius, radius + 0.06, 40),
            new THREE.MeshBasicMaterial({ color: 0xe6b858, transparent: true, opacity: 0.28, side: THREE.DoubleSide, depthWrite: false }),
          );
          area.position.set(position.x, terrainHeightForLayout(normalizedLayout, position.x, position.z) + 0.055, position.z);
          area.userData.terrainPosition = { x: position.x, z: position.z, offset: 0.055 };
          area.rotation.x = -Math.PI / 2;
          area.userData.ownedEditorOverlay = true;
          area.userData.pickThrough = true;
          root.add(area);
        }
      }
      render();
    });
    return () => {
      cancelled = true;
      clearFeatures();
    };
  }, [renderableBuildings, layoutFeatureSignature, sceneReady, editorMode, showEditorGrid, showEditorSafeAreas, render]);

  useEffect(() => {
    if (!sceneReady) return;
    const terrain = terrainMeshRef.current;
    const environment = environmentRootRef.current;
    if (!terrain || !environment) return;
    const positions = terrain.geometry.attributes.position as THREE.BufferAttribute;
    for (let index = 0; index < positions.count; index++) {
      const x = positions.getX(index);
      const z = -positions.getY(index);
      positions.setZ(index, terrainHeightForLayout(normalizedLayout, x, z));
    }
    positions.needsUpdate = true;
    terrain.geometry.computeVertexNormals();
    terrain.geometry.computeBoundingSphere();
    for (const [id, node] of buildingNodesRef.current) {
      const building = renderableRef.current.find((item) => item.id === id);
      if (!building) continue;
      const position = worldPosition(normalizedLayout, building);
      node.root.position.y = terrainHeightForLayout(normalizedLayout, position.x, position.z);
    }
    const updateTaggedTerrainObjects = (root: THREE.Object3D | null) => root?.traverse((object) => {
      const location = object.userData.terrainPosition as { x?: number; z?: number; offset?: number } | undefined;
      if (!location || !Number.isFinite(location.x) || !Number.isFinite(location.z)) return;
      object.position.y = terrainHeightForLayout(normalizedLayout, location.x!, location.z!) + (location.offset ?? 0);
    });
    updateTaggedTerrainObjects(layoutFeaturesRootRef.current);
    updateTaggedTerrainObjects(decorationsRootRef.current);
    updateTaggedTerrainObjects(nightLightingRootRef.current);
    const previousPaint = terrainPaintRef.current;
    if (previousPaint) {
      environment.remove(previousPaint);
      previousPaint.geometry.dispose();
      const materials = Array.isArray(previousPaint.material) ? previousPaint.material : [previousPaint.material];
      materials.forEach((material) => {
        if (material instanceof THREE.MeshStandardMaterial) material.map?.dispose();
        material.dispose();
      });
    }
    const paint = createTerrainPaintMesh(normalizedLayout);
    if (paint) {
      environment.add(paint);
      terrainPaintRef.current = paint;
    } else {
      terrainPaintRef.current = null;
    }
    render();
  }, [terrainSignature, sceneReady, render]);

  useEffect(() => {
    const camera = cameraRef.current;
    const controls = controlsRef.current;
    const host = hostRef.current;
    if (!sceneReady || !camera || !controls || !host) return;
    const fit = sceneZoom(host.clientWidth / Math.max(1, host.clientHeight), normalizedLayout, renderableBuildings);
    const factor = cameraPreset === "detail" ? 2.8 : cameraPreset === "city" ? 1.7 : 1;
    const targetZoom = Math.min(controls.maxZoom, Math.max(controls.minZoom, fit * factor));
    const initialZoom = camera.zoom;
    const startedAt = performance.now();
    let frame = 0;
    const animateZoom = (now: number) => {
      const progress = Math.min(1, (now - startedAt) / 360);
      const eased = 1 - Math.pow(1 - progress, 3);
      camera.zoom = initialZoom + (targetZoom - initialZoom) * eased;
      camera.updateProjectionMatrix();
      controls.enablePan = !editorModeRef.current && camera.zoom > controls.minZoom * 1.015;
      controls.update();
      render();
      if (progress < 1) frame = window.requestAnimationFrame(animateZoom);
    };
    frame = window.requestAnimationFrame(animateZoom);
    return () => window.cancelAnimationFrame(frame);
  }, [cameraPreset, renderableBuildings, sceneReady, render]);

  useEffect(() => {
    const roadsRoot = roadsRootRef.current;
    if (!sceneReady || !roadsRoot) return;

    const disposeRoadLayer = () => {
      const geometries = new Set<THREE.BufferGeometry>();
      const materials = new Set<THREE.Material>();
      const textures = new Set<THREE.Texture>();
      roadsRoot.traverse((object) => {
        if (!(object instanceof THREE.Mesh)) return;
        geometries.add(object.geometry);
        const meshMaterials = Array.isArray(object.material) ? object.material : [object.material];
        for (const material of meshMaterials) {
          materials.add(material);
          for (const value of Object.values(material)) {
            if (value instanceof THREE.Texture) textures.add(value);
          }
        }
      });
      roadsRoot.clear();
      geometries.forEach((geometry) => geometry.dispose());
      textures.forEach((texture) => texture.dispose());
      materials.forEach((material) => material.dispose());
    };

    disposeRoadLayer();
    villageRoadNodesRef.current = [];
    const center = renderableBuildings.find((building) => building.type === "TOWN_HALL");
    if (!center || renderableBuildings.length < 2) {
      render();
      return disposeRoadLayer;
    }

    const roadNodes: VillageRoadNode[] = renderableBuildings.map((building) => {
      const position = worldPosition(normalizedLayout, building);
      const anchor = resolveVillageAnchor(normalizedLayout, building.positionX, building.positionY, building.type);
      return { id: building.id, type: building.type, x: position.x, z: position.z, radius: villageNavigationRadius(building.type) * (anchor.scale ?? 1) };
    });
    const positions = roadNodes.map((node) => node);
    const extents = positions.map((node) => {
      const building = renderableBuildings.find((item) => item.id === node.id);
      const radius = building ? Math.max(1.8, villageNavigationRadius(building.type) * 0.82) : 0;
      return { node, radius };
    });
    const minX = Math.min(...extents.map(({ node, radius }) => node.x - radius));
    const maxX = Math.max(...extents.map(({ node, radius }) => node.x + radius));
    const minZ = Math.min(...extents.map(({ node, radius }) => node.z - radius));
    const maxZ = Math.max(...extents.map(({ node, radius }) => node.z + radius));
    const centerX = (minX + maxX) / 2;
    const centerZ = (minZ + maxZ) / 2;
    const wall = normalizedLayout.wall;
    const radiusX = wall.width !== undefined ? Math.max(5.8, wall.width * 0.5) : Math.max(5.8, (maxX - minX) / 2 + wall.clearanceX);
    const radiusZ = wall.depth !== undefined ? Math.max(3.6, wall.depth * (GROUND_DEPTH / 26.9) * 0.5) : Math.max(3.6, (maxZ - minZ) / 2 + wall.clearanceZ);
    const gateOffset = 2.25;
    roadNodes.push({
      id: "__south_gate",
      type: "CITY_GATE",
      x: wall.gateSide === "east" ? centerX + radiusX + gateOffset : wall.gateSide === "west" ? centerX - radiusX - gateOffset : centerX,
      z: wall.gateSide === "south" ? centerZ + radiusZ + gateOffset : wall.gateSide === "north" ? centerZ - radiusZ - gateOffset : centerZ,
    });
    const villageTier = Math.min(5, Math.floor((Math.max(1, center.level) - 1) / 4) + 1);
    villageRoadNodesRef.current = roadNodes;
    const authoredRoads = normalizedLayout.roads.map((road) => ({
      ...road,
      from: road.id,
      to: road.id,
      points: road.points.map((point) => ({
        x: (point.x - 0.5) * WORLD_WIDTH * VILLAGE_LAYOUT_X_SCALE,
        z: (point.z - 0.5) * GROUND_DEPTH,
      })),
    }));
    const roadsToRender = authoredRoads;

    const materialCache = new Map<string, { base: THREE.MeshStandardMaterial; surface: THREE.MeshStandardMaterial; layer: number }>();
    const materialFor = (kind: VillageRoadKind, style: VillageRoadMaterial) => {
      const key = `${kind}:${style}`;
      const existing = materialCache.get(key);
      if (existing) return existing;
      const baseColor = kind === "main" ? 0x8f7855 : kind === "secondary" ? 0x806e50 : 0x71664e;
      const tint = kind === "main" ? 0xd4c09b : kind === "secondary" ? 0xc3b088 : 0xb4a078;
      const result = {
        base: new THREE.MeshStandardMaterial({ color: baseColor, roughness: 1, side: THREE.DoubleSide }),
        surface: createPackedEarthRoadMaterial(villageTier, style),
        layer: kind === "main" ? 0.014 : kind === "secondary" ? 0.008 : 0,
      };
      result.surface.color.setHex(tint);
      materialCache.set(key, result);
      return result;
    };

    const heightAt = (x: number, z: number) => terrainHeightForLayout(normalizedLayout, x, z);
    for (const road of roadsToRender) {
      if (road.points.length < 2) continue;
      const roadPoints = road.points.map((point) => new THREE.Vector3(point.x, heightAt(point.x, point.z) + 0.04, point.z));
      const curve = new THREE.CatmullRomCurve3(roadPoints, false, "centripetal", 0.34);
      const length = curve.getLength();
      const segments = Math.min(110, Math.max(32, roadPoints.length * 7));
      const textureRepeats = Math.max(1, length / 4.2);
      const authoredStyle = "material" in road ? (road as { material?: VillageRoadMaterial }).material : undefined;
      const style: VillageRoadMaterial = authoredStyle ?? (road.kind === "main" && villageTier >= 3 ? "cobble" : "dirt");
      const material = materialFor(road.kind, style);
      const edgeVariation = road.kind === "main" ? 0.025 : road.kind === "secondary" ? 0.04 : 0.055;
      roadsRoot.add(createGroundRibbon(curve, road.width + 0.18, material.base, 0.015, heightAt, segments, textureRepeats, edgeVariation));
      roadsRoot.add(createGroundRibbon(curve, road.width, material.surface, 0.048 + material.layer, heightAt, segments, textureRepeats, edgeVariation));

      // Round each independent route so the lanes meet buildings and one
      // another without the abrupt rectangular cutoffs of a flat strip.
      const baseCapMaterial = material.base.clone();
      const surfaceCapMaterial = material.surface.clone();
      for (const endpoint of [roadPoints[0], roadPoints[roadPoints.length - 1]]) {
        const baseCap = new THREE.Mesh(new THREE.CircleGeometry((road.width + 0.18) * 0.5, 20), baseCapMaterial);
        baseCap.rotation.x = -Math.PI / 2;
        baseCap.position.set(endpoint.x, heightAt(endpoint.x, endpoint.z) + 0.017, endpoint.z);
        baseCap.userData.pickThrough = true;
        roadsRoot.add(baseCap);

        const surfaceCap = new THREE.Mesh(new THREE.CircleGeometry(road.width * 0.5, 20), surfaceCapMaterial);
        surfaceCap.rotation.x = -Math.PI / 2;
        surfaceCap.position.set(endpoint.x, heightAt(endpoint.x, endpoint.z) + 0.053 + material.layer, endpoint.z);
        surfaceCap.userData.pickThrough = true;
        roadsRoot.add(surfaceCap);
      }
    }

    if (editorMode && editorTool === "roads") {
      for (const road of normalizedLayout.roads) {
        road.points.forEach((point, pointIndex) => {
          const x = (point.x - 0.5) * WORLD_WIDTH * VILLAGE_LAYOUT_X_SCALE;
          const z = (point.z - 0.5) * GROUND_DEPTH;
          const handle = new THREE.Mesh(
            new THREE.SphereGeometry(0.22, 14, 10),
            new THREE.MeshBasicMaterial({ color: 0xffd16c, depthTest: false }),
          );
          handle.position.set(x, heightAt(x, z) + 0.24, z);
          handle.renderOrder = 30;
          handle.userData.editorRoadPoint = { roadId: road.id, pointIndex, point: { ...point } };
          roadsRoot.add(handle);
        });
      }
    }

    render();
    return disposeRoadLayer;
  }, [renderableBuildings, roadLayoutSignature, sceneReady, editorMode, editorTool, render]);

  useEffect(() => {
    const root = decorationsRootRef.current;
    if (!sceneReady || !root) return;
    let cancelled = false;
    root.clear();
    const color = COLORS[stableHash(cityId ?? "etheria") % COLORS.length];
    const assetRef: Record<VillageDecorationAsset, ModelRef> = {
      barrel: { family: "props", name: "barrel" },
      crate: { family: "props", name: "crate_A_big" },
      cart: { family: "props", name: "wheelbarrow" },
      well: { family: "buildings", name: "building_well", color },
      house: { family: "buildings", name: "building_home_A", color },
      garden: { family: "buildings", name: "building_grain" },
      tree: { family: "quaterniusNature", name: "CommonTree_1" },
      bush: { family: "quaterniusNature", name: "Bush_Common" },
    };
    // Generated props use the shared twelve-slot town plan, so a race bonus
    // building never changes the authored village composition for other races.
    const buildingNodes = STARTER_BUILDING_LAYOUT.map((slot) => ({
      id: `shared-${slot.type}`,
      type: slot.type,
      ...worldPosition(normalizedLayout, { id: `shared-${slot.type}`, type: slot.type, level: 1, positionX: slot.x, positionY: slot.y }),
    }));
    const townHall = renderableBuildings.find((building) => building.type === "TOWN_HALL");
    const tier = townHall ? Math.ceil(Math.max(1, townHall.level) / 5) : 1;
    const seed = stableHash("etheria-shared-village-decor-v1");
    const authoredIds = new Set(normalizedLayout.decorations.map((item) => item.id));
    const suppressedIds = new Set(normalizedLayout.editor?.suppressedGeneratedObjectIds ?? []);
    const generated = generateVillageDecorations(buildingNodes, tier, seed).filter((item) => !authoredIds.has(item.id) && !suppressedIds.has(item.id));
    const authored = normalizedLayout.decorations.map((item) => ({
      ...item,
      x: (item.x - 0.5) * WORLD_WIDTH * VILLAGE_LAYOUT_X_SCALE,
      z: (item.z - 0.5) * GROUND_DEPTH,
      authored: true,
    }));
    const placements = [...generated.map((item) => ({ ...item, authored: false })), ...authored];
    void Promise.all(placements.map(async (placement) => ({ placement, template: await loadModel(assetRef[placement.asset]).catch(() => null) }))).then((prepared) => {
      if (cancelled || decorationsRootRef.current !== root) return;
      for (const { placement, template } of prepared) {
        if (!template) continue;
        const item = new THREE.Group();
        item.position.set(placement.x, terrainHeightForLayout(normalizedLayout, placement.x, placement.z), placement.z);
        item.userData.terrainPosition = { x: placement.x, z: placement.z };
        item.rotation.y = placement.rotation;
        item.scale.setScalar(placement.scale);
        item.name = `village-decoration-${placement.id}`;
        item.userData.decorationAsset = placement.asset;
        item.userData.decorationScale = placement.scale;
        item.userData.decorationRotation = placement.rotation;
        if (editorMode) item.userData.editorDecorationId = placement.id;
        const model = template.clone(true);
        model.traverse((node) => {
          node.userData.pickThrough = !editorMode;
          if (node instanceof THREE.Mesh) {
            node.castShadow = true;
            node.receiveShadow = true;
          }
        });
        item.add(model);
        if (editorMode) {
          // Models such as trees have sparse foliage and are hard to hit with
          // a mesh-only raycast. Fit an invisible cylinder to the loaded model
          // so every decoration has a generous, predictable editor target.
          const modelBounds = new THREE.Box3().setFromObject(model);
          const modelSize = modelBounds.getSize(new THREE.Vector3());
          const modelCenter = modelBounds.getCenter(new THREE.Vector3());
          const placementScale = Math.max(0.25, placement.scale);
          const pickRadius = Math.max(0.58 / placementScale, Math.max(modelSize.x, modelSize.z) * 0.56);
          const pickHeight = Math.max(1.2 / placementScale, modelSize.y);
          const pickArea = new THREE.Mesh(EDITOR_DECORATION_PICK_GEOMETRY, EDITOR_DECORATION_PICK_MATERIAL);
          pickArea.name = `editor-pick-${placement.id}`;
          pickArea.position.copy(modelCenter);
          pickArea.scale.set(pickRadius, pickHeight, pickRadius);
          pickArea.userData.editorDecorationPickProxy = true;
          item.add(pickArea);

          const selectionRing = new THREE.Mesh(
            new THREE.RingGeometry(1.18, 1.3, 32),
            new THREE.MeshBasicMaterial({ color: 0xffcc6b, transparent: true, opacity: 0.95, side: THREE.DoubleSide, depthWrite: false }),
          );
          selectionRing.geometry.userData.etheriaOwnedGeometry = true;
          selectionRing.material.userData.etheriaOwnedMaterial = true;
          selectionRing.rotation.x = -Math.PI / 2;
          selectionRing.position.y = 0.04 / Math.max(0.25, placement.scale);
          selectionRing.scale.setScalar(1 / Math.max(0.25, placement.scale));
          selectionRing.visible = editorMode && placement.id === selectedDecorationId;
          selectionRing.userData.pickThrough = true;
          selectionRing.userData.decorationOwnerId = placement.id;
          selectionRing.userData.editorDecorationSelectionRing = true;
          item.add(selectionRing);
        }
        root.add(item);
      }
      render();
    });
    return () => {
      cancelled = true;
      root.clear();
    };
  }, [renderableBuildings, roadLayoutSignature, decorationLayoutSignature, sceneReady, cityId, editorMode, render]);

  useEffect(() => {
    const root = walkingRootRef.current;
    const hall = renderableBuildings.find((building) => building.type === "TOWN_HALL");
    if (!sceneReady || !root || !hall) return;
    const destinations = renderableBuildings.filter((building) => building.id !== hall.id);
    if (destinations.length === 0) return;
    walkersRef.current.forEach((walker) => walker.mixer.stopAllAction());
    walkersRef.current = [];
    root.clear();

    const host = hostRef.current;
    const deviceMemory = (navigator as Navigator & { deviceMemory?: number }).deviceMemory ?? 8;
    const prefersReducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    const targetCount = host && (host.clientWidth < 760 || deviceMemory <= 4) ? 6 : 10;
    let cancelled = false;
    void loadWalkerModels().then((loadedModels) => {
      if (cancelled || walkingRootRef.current !== root) return;
      const models = loadedModels.filter((model): model is GLTF => model !== null);
      const routeNodes = villageRoadNodesRef.current;
      const bounds = walkerNavigationBounds(normalizedLayout, renderableBuildings);
      const routeOptions = {
        worldWidth: WORLD_WIDTH * VILLAGE_LAYOUT_X_SCALE,
        worldDepth: GROUND_DEPTH,
        bounds,
        visualTier: Math.min(5, Math.floor((Math.max(1, hall.level) - 1) / 4) + 1),
        heightAt: (x: number, z: number) => terrainHeightForLayout(normalizedLayout, x, z),
      };
      const routeCandidates = destinations.flatMap((destination) => {
        const routePoints = findSafeVillagePath(hall.id, destination.id, routeNodes, routeOptions);
        const route = createSafeWalkerRoute(routePoints, routeNodes, normalizedLayout, bounds);
        if (!route) return [];
        const distance = route.getLength();
        return distance >= 3 ? [{ route, distance } ] : [];
      });
      const count = Math.min(targetCount, routeCandidates.length);
      if (count === 0 && isDevelopment) {
        console.warn("[Village3D] No se encontraron patrullas seguras dentro de la muralla.", { buildings: destinations.length, roadNodes: routeNodes.length, bounds });
      }
      for (let index = 0; index < count; index++) {
        const routeIndex = Math.floor(index * routeCandidates.length / count);
        const { route, distance } = routeCandidates[routeIndex];
        const source = models.length ? models[index % models.length] : null;
        const fallback = source ? null : createFallbackVillager(index);
        const character = source ? cloneSkeleton(source.scene) : fallback!.root;
        const bounds = new THREE.Box3().setFromObject(character);
        const height = Math.max(0.001, bounds.getSize(new THREE.Vector3()).y);
        const scale = (source ? 1.9 / height : 1) * (normalizedLayout.editor?.walkerScale ?? 0.75);
        character.scale.setScalar(scale);
        character.position.y = -bounds.min.y * scale;
        character.traverse((part) => {
          part.userData.pickThrough = true;
          if (part instanceof THREE.Mesh) {
            part.castShadow = true;
            part.receiveShadow = true;
            if (part instanceof THREE.SkinnedMesh) part.frustumCulled = false;
          }
        });
        const walkerRoot = new THREE.Group();
        const shadow = new THREE.Mesh(
          new THREE.CircleGeometry(0.46, 20),
          new THREE.MeshBasicMaterial({ color: 0x14110d, transparent: true, opacity: 0.3, depthWrite: false }),
        );
        shadow.rotation.x = -Math.PI / 2;
        shadow.position.y = 0.025;
        shadow.userData.pickThrough = true;
        walkerRoot.add(shadow);
        walkerRoot.add(character);
        root.add(walkerRoot);

        const mixer = new THREE.AnimationMixer(character);
        const walkClip = source?.animations.find((clip) => clip.name === "Walking_A")
          ?? source?.animations.find((clip) => clip.name.startsWith("Walking_"));
        if (walkClip) mixer.clipAction(walkClip).setLoop(THREE.LoopRepeat, Infinity).play();
        const travel = ((index + 0.25) / count) * distance * 2;
        const walker: VillageWalker = {
          root: walkerRoot,
          mixer,
          route,
          distance,
          travel,
          speed: (prefersReducedMotion ? 0.68 : 1.05) + (index % 3) * (prefersReducedMotion ? 0.08 : 0.14),
          phase: index * 1.73,
          fallbackLegs: fallback?.legs,
        };
        walkersRef.current.push(walker);
        const outbound = walker.travel <= walker.distance;
        const progress = outbound ? walker.travel / walker.distance : 2 - walker.travel / walker.distance;
        const position = walker.route.getPointAt(progress);
        const tangent = walker.route.getTangentAt(progress);
        walkerRoot.position.set(position.x, terrainHeightForLayout(normalizedLayout, position.x, position.z) + 0.035, position.z);
        walkerRoot.rotation.y = Math.atan2(outbound ? tangent.x : -tangent.x, outbound ? tangent.z : -tangent.z);
      }
      render();
    }).catch((error) => {
      console.warn("[Village3D] No se pudieron preparar los habitantes de la aldea.", error);
    });

    return () => {
      cancelled = true;
      walkersRef.current.forEach((walker) => walker.mixer.stopAllAction());
      walkersRef.current = [];
      root.clear();
    };
  }, [renderableBuildings, walkerLayoutSignature, sceneReady, render]);

  useEffect(() => {
    const root = buildingRootRef.current;
    if (!root || !readyRef.current) return;
    let cancelled = false;
    const generation = ++generationRef.current;
    const currentNodes = new Map<string, SceneBuilding>();
    const build = async () => {
      const prepared = await Promise.all(renderableBuildings.map(async (building) => {
        const { tier, color, model } = modelForBuilding(building, building.cityId ?? cityId ?? "etheria", race);
        const tileKey = getVillageTileKey(building.positionX, building.positionY);
        const raceKey = race?.toUpperCase() ?? "HUMAN";
        const savedSelection = normalizedLayout.modelSelectionsByRaceAndLevel?.[raceKey]?.[tileKey]?.[String(tier)]
          ?? normalizedLayout.modelSelectionsByRace?.[raceKey]?.[tileKey]
          ?? normalizedLayout.modelSelectionsByLevel?.[tileKey]?.[String(tier)]
          ?? normalizedLayout.modelSelections?.[tileKey];
        const override = modelOverridesRef.current?.[tileKey]
          // Source-pack assets are served by the local development asset route.
          // Show the same selected model in /play locally; production still
          // requires the asset to be copied into the runtime asset directory.
          ?? (savedSelection && (editorMode || savedSelection.origin === "En juego" || process.env.NODE_ENV !== "production") ? savedSelection : undefined);
        try {
          const customTemplate = override ? await loadCatalogModel(override).catch((error) => {
            console.warn(`[Village3D] No se pudo cargar el modelo elegido ${override.name}; se usará el modelo del juego.`, error);
            return null;
          }) : null;
          const customModel = Boolean(customTemplate);
          const template = customTemplate ?? await loadModel({ family: "buildings", name: model, color }).catch(() => null);
          const propTemplates: Array<THREE.Group | null> = customModel ? [] : await Promise.all(
            getTierAccessoryRefs(building.type, tier, color).map((prop) => loadModel(prop.ref).catch(() => null)),
          );
          return { building, tier, color, template, propTemplates, customModel };
        } catch (error) {
          console.warn(`[Village3D] No se pudo cargar el modelo ${building.type}.`, error);
          return { building, tier, color, template: null, propTemplates: [] as Array<THREE.Group | null>, customModel: false };
        }
      }));
      if (cancelled || generation !== generationRef.current || root !== buildingRootRef.current) return;

      const nextNodes: Array<[string, SceneBuilding]> = [];
      for (const item of prepared) {
        const { building, tier, color, template, propTemplates, customModel } = item;
        const pos = worldPosition(normalizedLayout, building);
        const buildQueue = queueMapRef.current.get(building.id);
        const initialProgress = buildQueue ? queueProgress(buildQueue, Date.now()) : 1;
        const group = new THREE.Group();
        group.position.set(pos.x, terrainHeightForLayout(normalizedLayout, pos.x, pos.z), pos.z);
        const tileKey = getVillageTileKey(building.positionX, building.positionY);
        const layoutAnchor = resolveVillageAnchor(normalizedLayout, building.positionX, building.positionY, building.type);
        group.rotation.y = layoutAnchor.rotation ?? 0;
        group.scale.setScalar(layoutAnchor.scale ?? 1);
        group.visible = !normalizedLayout.editor?.buildings?.[tileKey]?.hidden;
        group.userData.buildingId = building.id;
        group.userData.buildingType = building.type;
        group.name = `building-${building.id}`;
        const modelScale = 3.16 + tier * 0.1 + (building.type === "TOWN_HALL" ? 0.56 : 0);
        const buildingMeta = normalizedLayout.editor?.buildings?.[tileKey];
        const foundationMaterial = BUILDING_FOUNDATION_MATERIAL.clone();
        foundationMaterial.userData.etheriaOwnedMaterial = true;
        if (buildingMeta?.foundation === "wood") foundationMaterial.color.setHex(0x76502f);
        const foundation = new THREE.Mesh(BUILDING_FOUNDATION_GEOMETRY, foundationMaterial);
        foundation.visible = buildingMeta?.foundation !== "none";
        foundation.receiveShadow = true;
        foundation.position.y = -0.055;
        foundation.rotation.y = Math.PI / 6;
        foundation.scale.setScalar(modelScale / 1.25);
        foundation.userData.constructionReveal = 0.06;
        foundation.userData.buildingId = building.id;
        group.add(foundation);
        if (editorMode) {
          const entrySide = buildingMeta?.entrySide ?? "south";
          const entrance = new THREE.Mesh(
            new THREE.ConeGeometry(0.25, 0.62, 3),
            new THREE.MeshBasicMaterial({ color: 0xffd16c, depthTest: false }),
          );
          entrance.position.set(0, 0.16, entrySide === "north" ? -1 : entrySide === "south" ? 1 : 0);
          if (entrySide === "north") entrance.rotation.x = -Math.PI / 2;
          else if (entrySide === "south") entrance.rotation.x = Math.PI / 2;
          else if (entrySide === "east") { entrance.position.x = 1; entrance.rotation.z = -Math.PI / 2; }
          else { entrance.position.x = -1; entrance.rotation.z = Math.PI / 2; }
          entrance.visible = Boolean(buildingMeta?.entrySide) || building.id === selectedBuildingId;
          entrance.userData.pickThrough = true;
          entrance.userData.editorEntranceMarker = true;
          entrance.geometry.userData.etheriaOwnedGeometry = true;
          entrance.material.userData.etheriaOwnedMaterial = true;
          entrance.renderOrder = 35;
          group.add(entrance);
        }
        let architecture: THREE.Group | null = null;
        let modelBounds: THREE.Box3 | null = null;
        let titleHeight = 2.9;
        if (template) {
          const model = template.clone(true);
          if (customModel && color === "yellow") tintOrcBuilding(model);
          const sourceBounds = new THREE.Box3().setFromObject(model);
          const sourceSize = sourceBounds.getSize(new THREE.Vector3());
          const largestDimension = Math.max(sourceSize.x, sourceSize.y, sourceSize.z, 0.001);
          // Catalog models have very different native units. Normalize their
          // footprint before applying the designer's scale so a castle from
          // one pack cannot cover the whole town while a house from another
          // pack looks like a prop.
          const targetDimension = modelScale * (customModel ? 1.08 : 1);
          const normalizedScale = targetDimension / largestDimension;
          model.scale.setScalar(normalizedScale);
          const sourceCenter = sourceBounds.getCenter(new THREE.Vector3());
          model.position.set(-sourceCenter.x * normalizedScale, -sourceBounds.min.y * normalizedScale, -sourceCenter.z * normalizedScale);
          model.userData.buildingId = building.id;
          model.userData.constructionReveal = 0.3;
          model.traverse((part) => {
            if (!(part instanceof THREE.Mesh)) return;
            part.castShadow = true;
            part.receiveShadow = true;
          });
          modelBounds = new THREE.Box3().setFromObject(model);
          titleHeight = Math.max(2.25, modelBounds.max.y + 0.7);
          architecture = new THREE.Group();
          architecture.add(model);
          const windowLights = createBuildingWindowLights(modelBounds, building.type, nightLevelRef.current);
          if (windowLights) architecture.add(windowLights);
          const interiorLights = createBuildingInteriorLights(modelBounds, buildingMeta?.interiorLights ?? [], editorMode && building.id === selectedBuildingId);
          if (interiorLights) {
            architecture.add(interiorLights);
            setBuildingInteriorLights(interiorLights, nightLevelRef.current);
          }
          group.add(architecture);
        } else {
          const fallback = new THREE.Mesh(
            new THREE.BoxGeometry(1.25, 1.6, 1.25),
            new THREE.MeshStandardMaterial({ color: 0x92734d }),
          );
          fallback.position.y = 0.8;
          fallback.castShadow = true;
          fallback.receiveShadow = true;
          fallback.userData.buildingId = building.id;
          fallback.userData.constructionReveal = 0.3;
          modelBounds = new THREE.Box3().setFromObject(fallback);
          architecture = new THREE.Group();
          architecture.add(fallback);
          const interiorLights = createBuildingInteriorLights(modelBounds, buildingMeta?.interiorLights ?? [], editorMode && building.id === selectedBuildingId);
          if (interiorLights) {
            architecture.add(interiorLights);
            setBuildingInteriorLights(interiorLights, nightLevelRef.current);
          }
          group.add(architecture);
        }
        const accessories = getTierAccessoryRefs(building.type, tier, color);
        propTemplates.forEach((propTemplate, index) => {
          if (!propTemplate) return;
          const accessory = propTemplate.clone(true);
          const spec = accessories[index];
          const scaleRatio = modelScale / 1.58;
          accessory.position.set(spec.x * scaleRatio, 0.02, spec.z * scaleRatio);
          accessory.rotation.y = spec.rotation;
          accessory.scale.setScalar(spec.scale * scaleRatio);
          accessory.userData.buildingId = building.id;
          accessory.userData.constructionReveal = 0.9;
          accessory.traverse((part) => {
            if (!(part instanceof THREE.Mesh)) return;
            part.castShadow = true;
            part.receiveShadow = true;
          });
          group.add(accessory);
        });

        if (building.type === "TOWN_HALL" && playerHeraldry) {
          const cityFlag = makeHeraldryFlag(playerHeraldry, "city-banner", "village-city-flag");
          cityFlag.position.set(1.65, Math.max(2.4, (modelBounds?.max.y ?? 2.5) - 0.2), 0.25);
          cityFlag.userData.buildingId = building.id;
          group.add(cityFlag);
        }
        if (building.type === "ALLIANCE_CENTER" && allianceMembership?.alliance?.heraldry) {
          const allianceFlag = makeHeraldryFlag(allianceMembership.alliance.heraldry, "alliance-standard", `village-alliance-${allianceMembership.alliance.id}`);
          allianceFlag.position.set(-1.55, Math.max(2.2, (modelBounds?.max.y ?? 2.3) - 0.2), 0.2);
          allianceFlag.userData.buildingId = building.id;
          group.add(allianceFlag);
        }

        const selectionRadius = building.type === "TOWN_HALL" ? 3.72 : 2.62;
        const ringGeometry = new THREE.RingGeometry(selectionRadius, selectionRadius + 0.1, 48);
        ringGeometry.userData.etheriaInstanceGeometry = true;
        const ringMaterial = new THREE.MeshBasicMaterial({ color: 0xf3bd53, transparent: true, opacity: 0.95, side: THREE.DoubleSide, depthWrite: false });
        ringMaterial.userData.etheriaInstanceMaterial = true;
        const ring = new THREE.Mesh(ringGeometry, ringMaterial);
        ring.rotation.x = -Math.PI / 2;
        ring.position.y = 0.045;
        ring.visible = building.id === selectedIdRef.current;
        ring.userData.buildingId = building.id;
        group.add(ring);

        const name = building.displayName ?? t(BUILDING_INFO[building.type]?.nameKey ?? building.type);
        const title = makePlaque(`${name} · Nv ${building.level}`);
        if (title) {
          title.position.set(0, titleHeight, 0);
          title.visible = true;
          title.userData.buildingId = building.id;
          title.userData.pickThrough = true;
          group.add(title);
        }
        const timer = makePlaque("", { color: "rgba(226, 177, 72, 0.9)", compact: true });
        if (timer) {
          timer.position.set(0, titleHeight + 0.42, 0);
          timer.visible = false;
          timer.userData.buildingId = building.id;
          timer.userData.pickThrough = true;
          group.add(timer);
        }
        const workers = new THREE.Group();
        workers.userData.pickThrough = true;
        workers.visible = false;
        group.add(workers);
        setConstructionReveal(group, initialProgress);
        const node: SceneBuilding = {
          id: building.id,
          tileKey,
          root: group,
          architecture,
          modelBounds,
          ring,
          title,
          timer,
          workers,
          workerMixers: [],
          workersLoaded: false,
          position: new THREE.Vector3(pos.x, 0, pos.z),
          soundPhase: null,
        };
        currentNodes.set(building.id, node);
        nextNodes.push([building.id, node]);
      }

      if (cancelled || generation !== generationRef.current) return;
      for (const oldNode of buildingNodesRef.current.values()) {
        disposeBuildingInstance(oldNode.root);
        for (const sprite of [oldNode.title, oldNode.timer]) {
          sprite?.material.map?.dispose();
          sprite?.material.dispose();
        }
      }
      root.clear();
      for (const [id, node] of nextNodes) {
        const currentBuilding = renderableRef.current.find((building) => building.id === id);
        if (currentBuilding) {
          const currentLayout = normalizedLayoutRef.current;
          const anchor = resolveVillageAnchor(currentLayout, currentBuilding.positionX, currentBuilding.positionY, currentBuilding.type);
          const position = worldPosition(currentLayout, currentBuilding);
          node.root.position.set(position.x, terrainHeightForLayout(currentLayout, position.x, position.z), position.z);
          node.position.set(position.x, 0, position.z);
          node.root.rotation.y = anchor.rotation ?? 0;
          node.root.scale.setScalar(anchor.scale ?? 1);
        }
        root.add(node.root);
        currentNodes.set(id, node);
      }
      buildingNodesRef.current = currentNodes;
      render();
    };
    void build();
    return () => {
      cancelled = true;
    };
  }, [renderableBuildings, buildingLayoutSignature, cityId, race, t, sceneReady, editorMode, modelOverrides, playerHeraldry, allianceMembership?.alliance?.heraldry, render]);

  // Moving a building changes only its transform. Rebuilds are reserved for
  // model, tier, and presentation changes; reloading the GLB after every move
  // made the old model linger while the new one loaded and looked like a copy.
  useEffect(() => {
    if (!sceneReady) return;
    for (const building of renderableBuildings) {
      const node = buildingNodesRef.current.get(building.id);
      if (!node) continue;
      const anchor = resolveVillageAnchor(normalizedLayout, building.positionX, building.positionY, building.type);
      const position = worldPosition(normalizedLayout, building);
      node.root.position.set(position.x, terrainHeightForLayout(normalizedLayout, position.x, position.z), position.z);
      node.position.set(position.x, 0, position.z);
      node.root.rotation.y = anchor.rotation ?? 0;
      node.root.scale.setScalar(anchor.scale ?? 1);
    }
    render();
  }, [sceneReady, anchorLayoutSignature, terrainSignature, roadLayoutSignature, renderableBuildings, normalizedLayout, render]);

  useEffect(() => {
    if (!sceneReady) return;
    for (const node of buildingNodesRef.current.values()) {
      const lights = normalizedLayout.editor?.buildings?.[node.tileKey]?.interiorLights ?? [];
      replaceBuildingInteriorLights(node.architecture, node.modelBounds, lights, nightLevelRef.current, editorMode && node.id === selectedBuildingId);
    }
    render();
  }, [sceneReady, buildingLayoutSignature, interiorLightsSignature, editorMode, selectedBuildingId, render]);

  useEffect(() => {
    for (const [id, node] of buildingNodesRef.current) {
      node.ring.visible = id === selectedBuildingId;
      const building = renderableRef.current.find((item) => item.id === id);
      const tileKey = building ? getVillageTileKey(building.positionX, building.positionY) : "";
      const hasSavedEntry = Boolean(normalizedLayoutRef.current.editor?.buildings?.[tileKey]?.entrySide);
      node.root.traverse((object) => {
        if (object.userData.editorEntranceMarker) object.visible = editorMode && (hasSavedEntry || id === selectedBuildingId);
      });
      if (node.title) {
        const selected = id === selectedBuildingId;
        node.title.visible = true;
        node.title.scale.set(selected ? 3.65 : 3.4, selected ? 0.73 : 0.68, 1);
        node.title.material.opacity = selected ? 1 : 0.92;
      }
    }
    render();
  }, [selectedBuildingId, editorMode, render]);

  useEffect(() => {
    if (!sceneReady) return;
    for (const root of [decorationsRootRef.current, nightLightingRootRef.current]) {
      root?.traverse((object) => {
        if (object.userData.editorDecorationSelectionRing) {
          object.visible = editorMode && object.userData.decorationOwnerId === selectedDecorationId;
        }
      });
    }
    render();
  }, [selectedDecorationId, editorMode, sceneReady, decorationLayoutSignature, render]);

  useEffect(() => {
    const root = nightLightingRootRef.current;
    if (!sceneReady || !root) return;
    for (const lantern of root.children) {
      const id = lantern.userData.editorDecorationId as string | undefined;
      const point = id ? normalizedLayout.editor?.lampPositions?.[id] : undefined;
      if (!id || !point) continue;
      const x = (point.x - 0.5) * WORLD_WIDTH * VILLAGE_LAYOUT_X_SCALE;
      const z = (point.z - 0.5) * GROUND_DEPTH;
      lantern.position.set(x, terrainHeightForLayout(normalizedLayout, x, z), z);
      const transform = normalizedLayout.editor?.lampTransforms?.[id] ?? { scale: 1, rotation: 0 };
      lantern.scale.setScalar(transform.scale);
      lantern.rotation.y = transform.rotation;
      lantern.userData.terrainPosition = { x, z };
    }
    render();
  }, [sceneReady, lampPositionsSignature, lampTransformsSignature, render]);

  useEffect(() => {
    if (!sceneReady) return;
    render();
  }, [sceneReady, render]);

  return (
    <div
      ref={hostRef}
      className="relative h-full w-full select-none overflow-hidden"
      style={{ background: "#536b43", touchAction: "none", contain: "layout paint style", cursor: editorMode && editorBrushActive ? "crosshair" : undefined }}
      aria-label="Vista 3D de la aldea"
    >
      {!sceneReady && !sceneUnavailable && (
        <div className="pointer-events-none absolute inset-0 z-10 flex items-center justify-center bg-[#223624]/35">
          <div className="rounded-xl border border-amber-200/25 bg-slate-950/70 px-4 py-3 text-center shadow-xl backdrop-blur-sm">
            <p className="text-sm font-semibold text-amber-100">Preparando la aldea 3D</p>
            <p className="mt-1 text-xs text-white/65">Cargando terreno y edificios</p>
          </div>
        </div>
      )}
      {sceneUnavailable && (
        <div className="absolute inset-0 z-20 flex items-center justify-center bg-[#334b34] p-6 text-center">
          <div className="max-w-sm rounded-xl border border-amber-100/20 bg-slate-950/75 px-5 py-4 shadow-xl">
            <p className="font-semibold text-amber-100">No se pudo iniciar la vista 3D</p>
            <p className="mt-2 text-sm text-white/70">El navegador no habilitó WebGL para esta pestaña. Recargá el juego o activá la aceleración gráfica.</p>
          </div>
        </div>
      )}
      {isDevelopment && editorMode && sceneReady && (
        <div className="absolute bottom-4 left-4 z-30">
          <button
            type="button"
            onClick={() => setPerformancePanelOpen((open) => !open)}
            className="rounded-lg border border-emerald-200/20 bg-slate-950/75 px-3 py-2 text-[10px] font-semibold tracking-wide text-emerald-100 shadow-lg backdrop-blur-md"
          >
            {performancePanelOpen ? "Ocultar rendimiento" : "Rendimiento"}
          </button>
          {performancePanelOpen && (
            <div className="absolute bottom-11 left-0 w-64 rounded-xl border border-emerald-200/20 bg-slate-950/90 p-3 text-[10px] text-stone-200 shadow-2xl backdrop-blur-xl">
              <div className="mb-2 flex items-center justify-between">
                <span className="font-semibold text-emerald-100">Diagnóstico WebGL</span>
                <span className="text-stone-500">cliente</span>
              </div>
              {performanceSample ? (
                <div className="grid grid-cols-2 gap-x-4 gap-y-1.5">
                  <span className="text-stone-400">FPS · objetivo</span><span className="text-right tabular-nums">{performanceSample.fps} · {performanceSample.targetFps}</span>
                  <span className="text-stone-400">Caminantes</span><span className="text-right tabular-nums">{performanceSample.walkers}</span>
                  <span className="text-stone-400">Tiempo de cuadro</span><span className="text-right tabular-nums">{performanceSample.frameMs} ms</span>
                  <span className="text-stone-400">Draw calls</span><span className="text-right tabular-nums">{performanceSample.drawCalls}</span>
                  <span className="text-stone-400">Triángulos</span><span className="text-right tabular-nums">{performanceSample.triangles.toLocaleString()}</span>
                  <span className="text-stone-400">Geometrías · texturas</span><span className="text-right tabular-nums">{performanceSample.geometries} · {performanceSample.textures}</span>
                  <span className="text-stone-400">Resolución interna</span><span className="text-right tabular-nums">×{performanceSample.pixelRatio}</span>
                  <span className="text-stone-400">Heap JavaScript</span><span className="text-right tabular-nums">{performanceSample.jsHeapMb === null ? "No disponible" : `${performanceSample.jsHeapMb} MB`}</span>
                  <span className="text-stone-400">Carga inicial de escena</span><span className="text-right tabular-nums">{performanceSample.sceneLoadMs === null ? "Midiendo…" : `${performanceSample.sceneLoadMs} ms`}</span>
                </div>
              ) : <p className="text-stone-400">Midiendo la escena…</p>}
              <p className="mt-2 border-t border-white/10 pt-2 text-[9px] leading-4 text-stone-500">La memoria de GPU no está disponible en todos los navegadores; el heap mostrado es memoria JavaScript.</p>
            </div>
          )}
        </div>
      )}
    </div>
  );
});

function getTierAccessoryRefs(type: BuildingType, tier: number, color: string) {
  const props: Array<{ ref: ModelRef; x: number; z: number; scale: number; rotation: number }> = [];
  const add = (name: string, x: number, z: number, scale = 0.42, rotation = 0) => {
        const family: ModelFamily = name.startsWith("building_") || NEUTRAL_BUILDINGS.has(name) ? "buildings" : "props";
    props.push({ ref: { family, name, ...(family === "buildings" ? { color } : {}) }, x, z, scale, rotation });
  };
  const flag = `flag_${color}`;

  if (type === "TOWN_HALL" || type === "ALLIANCE_CENTER" || type === "TOWER") {
    add(flag, -0.9, 0.45, 0.48);
  }

  // Gold mine and quarry share the mine model in the available pack. Give the
  // quarry a stone pile and cart from level one so it remains recognizable as
  // a separate building in the village.
  if (type === "QUARRY") {
    add("resource_stone", 0.9, 0.35, 0.42);
    add("wheelbarrow", -0.9, 0.35, 0.36);
  }

  if (tier >= 2) {
    if (type === "FARM") add("building_grain", 1.05, 0.2, 0.5);
    if (type === "GOLD_MINE") add("resource_stone", 0.9, 0.35, 0.42);
    if (type === "LUMBER_MILL") add("resource_lumber", 0.95, 0.25, 0.48);
    if (type === "STORAGE" || type === "MARKET") add("crate_A_big", 0.9, 0.3, 0.44);
    if (type === "BARRACKS") add("target", 0.95, 0.25, 0.42);
  }
  if (tier >= 3) {
    if (type === "FARM") add("building_grain", -0.9, 0.5, 0.45);
    if (type === "GOLD_MINE") add("wheelbarrow", -0.9, 0.35, 0.42);
    if (type === "LUMBER_MILL") add("crate_long_A", -0.95, 0.25, 0.44);
    if (type === "BARRACKS") add("weaponrack", -0.95, 0.2, 0.4);
    if (type === "STORAGE" || type === "MARKET") add("pallet", -0.92, 0.2, 0.44);
  }
  if (tier >= 4) {
    if (type === "STABLE") {
      add("fence_wood_straight", 1.05, 0.15, 0.65, Math.PI / 2);
      add("fence_wood_straight", -1.05, 0.15, 0.65, Math.PI / 2);
    } else if (type !== "TOWN_HALL" && type !== "ALLIANCE_CENTER" && type !== "TOWER") {
      add(flag, -0.8, 0.65, 0.56);
    }
  }
  if (tier >= 5 && (type === "TOWN_HALL" || type === "BARRACKS" || type === "TOWER")) {
    add("wall_straight", 0, 1.2, 0.65, Math.PI / 2);
    add("wall_straight", 0, -1.2, 0.65, Math.PI / 2);
  }
  return props;
}

function findBuildingId(object: THREE.Object3D): string | null {
  let node: THREE.Object3D | null = object;
  while (node) {
    const data = node.userData as { buildingId?: string; pickThrough?: boolean };
    if (data.pickThrough) return null;
    if (data.buildingId) return data.buildingId;
    node = node.parent;
  }
  return null;
}

function findEditorDecoration(object: THREE.Object3D): { id: string; root: THREE.Object3D } | null {
  let node: THREE.Object3D | null = object;
  while (node) {
    const data = node.userData as { editorDecorationId?: unknown; pickThrough?: boolean };
    if (typeof data.editorDecorationId === "string") return { id: data.editorDecorationId, root: node };
    node = node.parent;
  }
  return null;
}

function findRoadEditorPoint(object: THREE.Object3D): { roadId: string; pointIndex: number; point: { x: number; z: number } } | null {
  let node: THREE.Object3D | null = object;
  while (node) {
    const point = node.userData.editorRoadPoint as { roadId?: unknown; pointIndex?: unknown; point?: { x?: unknown; z?: unknown } } | undefined;
    if (typeof point?.roadId === "string" && typeof point.pointIndex === "number"
      && typeof point.point?.x === "number" && typeof point.point?.z === "number") {
      return { roadId: point.roadId, pointIndex: point.pointIndex, point: { x: point.point.x, z: point.point.z } };
    }
    node = node.parent;
  }
  return null;
}

function preventContextMenu(event: Event) {
  event.preventDefault();
}
