"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import * as THREE from "three";
import { GLTFLoader, type GLTF } from "three/addons/loaders/GLTFLoader.js";
import { clone as cloneSkinnedModel } from "three/addons/utils/SkeletonUtils.js";
import type { WorldMovement, WorldPOI, WorldRegion, WorldTerrainPreset, HeraldryConfig } from "@etheria/shared";
import { createHeraldrySvg, normalizeHeraldry } from "@etheria/shared";
import { useI18n } from "@/i18n";
import { getIsMobileNow } from "@/hooks/useIsMobile";
import type { WorldTerrainMaskData, TerrainKind } from "@/lib/worldTerrainMask";
import { TERRAIN_COLOR_HEX } from "@/lib/worldTerrainMask";
import { WorldWeatherEffects, type WorldWeatherOverride, type WorldWeatherType, type WorldWeatherVisualState } from "./worldWeather";

type WorldCity = {
  id: string; name: string; userId?: string; race?: string | null; posX: number; posY: number;
  level?: number; allianceId?: string | null; heraldry?: HeraldryConfig | null;
  allianceHeraldry?: HeraldryConfig | null; relation?: "ally" | "peace" | "hostile" | "neutral";
};
type BarbarianCamp = {
  id: string; name: string; level: number; archetype: string; posX: number; posY: number;
  status: string; estimatedPower: number;
};
type MapConfig = {
  width: number; height: number; cameraMinZoom: number; cameraMaxZoom: number; cameraInitialZoom: number;
  backgroundAssetPath: string; terrainSeed?: number; terrainVersion?: string; terrainPreset?: WorldTerrainPreset;
};
type ChunkResult = {
  cx: number; cy: number; step: number; positions: Float32Array; normals: Float32Array; colors: Float32Array;
  uvs: Float32Array; indices: Uint32Array; water: Float32Array;
};
type WorkerEvent =
  | { type: "ready"; cols: number; rows: number; width: number; height: number; seed: number; chunkCells: number; heights: ArrayBuffer; cells: ArrayBuffer; riverFlow: ArrayBuffer; lakeMask: ArrayBuffer; moisture: ArrayBuffer }
  | { type: "error"; message: string }
  | ({ type: "chunk"; requestId: number } & ChunkResult);
type MovementWithRelation = WorldMovement & { relation?: "ally" | "peace" | "hostile" | "neutral" | "own" };
type Decoration = { id: string; kind: "broadleaf" | "pine" | "rock" | "bush" | "grass"; variant: number; x: number; y: number };
type Road = { id: string; kind: "KING'S_ROAD" | "TRAIL"; points: { x: number; y: number }[] };
type RegionMap = { cols: number; rows: number; ids: string };
type TerrainData = { cols: number; rows: number; width: number; height: number; heights: Uint8Array; cells: Uint8Array; riverFlow: Uint8Array; lakeMask: Uint8Array; moisture: Uint8Array };
type LabelEntry = { el: HTMLDivElement; x: number; y: number; z: number; offset: number; visibleFromZoom?: number; visibleToZoom?: number };
type ChunkEntry = { lod: number; terrain: THREE.Mesh; water?: THREE.InstancedMesh; usedAt: number };
type MapScene = {
  renderer: THREE.WebGLRenderer; scene: THREE.Scene; camera: THREE.OrthographicCamera; worker: Worker;
  ambientLight: THREE.HemisphereLight; sun: THREE.DirectionalLight; weather: WorldWeatherEffects | null;
  terrainRoot: THREE.Group; waterRoot: THREE.Group; decorationRoot: THREE.Group; roadRoot: THREE.Group;
  regionRoot: THREE.Group; markerRoot: THREE.Group; movementRoot: THREE.Group; poiRoot: THREE.Group;
  chunks: Map<string, ChunkEntry>; desiredChunks: Set<string>; requestedChunks: Map<number, string>; decorationChunks: Map<string, THREE.Group>;
  interactive: THREE.Object3D[]; cities: Map<string, THREE.Group>; camps: Map<string, THREE.Group>;
  movementItems: Array<{ movement: MovementWithRelation; icon: THREE.Object3D; curve: THREE.CatmullRomCurve3; mixers: THREE.AnimationMixer[]; hit: THREE.Object3D; humanoid: boolean }>;
  campMixers: THREE.AnimationMixer[];
  decorations: Decoration[]; roads: Road[]; regions: WorldRegion[]; pois: WorldPOI[]; regionMap?: RegionMap;
  terrain?: TerrainData; width: number; height: number; zoom: number; target: THREE.Vector3; zoomMin: number; zoomMax: number;
  container: HTMLDivElement; labelLayer: HTMLDivElement; labels: Map<string, LabelEntry>; active: boolean;
  compact: boolean; waterMaterial: THREE.MeshStandardMaterial; waterTime: { value: number }; terrainMaterial: THREE.MeshStandardMaterial; decorationGeneration: number;
  pointers: Map<number, { x: number; y: number }>; drag?: { id: number; x: number; y: number; ground: THREE.Vector3; moved: boolean; button: number };
  pinch?: { distance: number; zoom: number; midX: number; midY: number };
  lastClick: { id: string; time: number } | null; lastDecorationUpdate: number; lastLabelUpdate: number;
  disposed: boolean; animationFrame: number; lastFrame: number; lastChunkUpdate: number;
  serverClockOffsetMs: number;
  hoveredMovement: string | null; tooltip: HTMLDivElement; requestId: number;
  editorMode: boolean; terrainMask?: WorldTerrainMaskData | null; selectedTerrain?: TerrainKind; brushSize: number; showTerrainOverlay: boolean;
  terrainTool: "brush" | "fill" | "picker"; brush: THREE.Mesh; editorOverlay: THREE.Group; season?: any; centeredCityId: string | null;
};

const KIND_LIST: TerrainKind[] = ["PLAINS", "FOREST", "MOUNTAIN", "WATER", "ROAD", "COAST", "DESERT", "SWAMP", "TUNDRA", "HILLS", "JUNGLE", "SAVANNA", "TAIGA"];
const RELATION_COLORS: Record<string, string> = { own: "#e8c468", ally: "#49f0c5", peace: "#6fc8ff", hostile: "#d75f43", neutral: "#e7d6a8" };
const ARCHETYPE_COLORS: Record<string, string> = { RAIDERS: "#d75f43", HUNTERS: "#49f0c5", MARAUDERS: "#ff6b35", WARHOST: "#9b59b6", NOMADS: "#f39c12" };
const POI_COLORS: Record<string, string> = { RUINS: "#c8a96e", PEAK: "#b0c4de", RESOURCE: "#66dda0", HARBOR: "#5bc8f5", MOUNTAIN_PASS: "#f2c66d", RIVER_CROSSING: "#65d5e8", FERTILE_VALLEY: "#9ed66f", NATURAL_HARBOR: "#5bc8f5", RESOURCE_DEPOSIT: "#d99b54" };
const GEO_FEATURE_TYPES = new Set(["LAKE", "RANGE", "CAPE", "BAY"]);
const HEIGHT_SCALE = 12;
const MAX_TERRAIN_HEIGHT = 255 * HEIGHT_SCALE;
const WEATHER_TERRAIN_TINT = new THREE.Color("#aab4b8");
const MAP_ASSET_LOADER = new GLTFLoader();
const MAP_ASSET_PROMISES = new Map<string, Promise<GLTF>>();

function loadMapAsset(path: string) {
  let promise = MAP_ASSET_PROMISES.get(path);
  if (!promise) {
    promise = MAP_ASSET_LOADER.loadAsync(path).then((gltf) => {
      gltf.scene.traverse((object) => {
        const mesh = object as THREE.Mesh;
        if (!mesh.isMesh) return;
        mesh.castShadow = false; mesh.receiveShadow = true;
        mesh.geometry.userData.sharedMapAsset = true;
        const materials = Array.isArray(mesh.material) ? mesh.material : [mesh.material];
        materials.forEach((material) => { material.userData.sharedMapAsset = true; });
      });
      return gltf;
    }).catch((error) => { MAP_ASSET_PROMISES.delete(path); throw error; });
    MAP_ASSET_PROMISES.set(path, promise);
  }
  return promise;
}

function fitMapAssetToHeight(root: THREE.Object3D, targetHeight: number) {
  root.updateMatrixWorld(true);
  const bounds = new THREE.Box3().setFromObject(root);
  const size = bounds.getSize(new THREE.Vector3());
  const center = bounds.getCenter(new THREE.Vector3());
  const scale = targetHeight / Math.max(0.001, size.x, size.y, size.z);
  root.scale.multiplyScalar(scale);
  root.position.set(-center.x * scale, -bounds.min.y * scale, -center.z * scale);
  root.updateMatrixWorld(true);
  return root;
}

function cloneMapAsset(gltf: GLTF, targetHeight: number, animated = false) {
  const clone = animated ? cloneSkinnedModel(gltf.scene) : gltf.scene.clone(true);
  clone.name = `${gltf.scene.name || "map-asset"}-instance`;
  fitMapAssetToHeight(clone, targetHeight);
  clone.traverse((object) => { if ((object as THREE.Mesh).isMesh) object.frustumCulled = true; });
  return clone;
}

function cityAssetColor(city: WorldCity) {
  if (city.race?.toUpperCase() === "ORC") return "yellow";
  const colors = ["red", "green", "blue"] as const;
  return colors[Math.floor(hashUnit(city.id) * colors.length)] ?? "blue";
}

function cityAssetPath(city: WorldCity, model: "castle" | "tower") {
  const color = cityAssetColor(city);
  const name = model === "castle" ? `building_castle_${color}` : `building_tower_A_${color}`;
  return `/assets/village/kaykit-medieval-hex/gltf/buildings/${color}/${name}.gltf`;
}

function attachMapAsset(parent: THREE.Group, path: string, targetHeight: number, name: string, position: [number, number, number] = [0, 0, 0]) {
  const requested = parent.userData.mapAssets as Set<string> | undefined;
  const assets = requested ?? new Set<string>();
  parent.userData.mapAssets = assets;
  if (assets.has(path)) return;
  assets.add(path);
  void loadMapAsset(path).then((gltf) => {
    if (!parent.parent || !assets.has(path)) return;
    const model = cloneMapAsset(gltf, targetHeight);
    model.name = name; model.position.x += position[0]; model.position.y += position[1]; model.position.z += position[2];
    parent.add(model);
  }).catch((error) => {
    assets.delete(path);
    console.warn(`[WorldMap3D] no se pudo cargar el asset ${path}`, error);
  });
}

function attachAnimatedMapAsset(parent: THREE.Group, path: string, targetHeight: number, name: string, animationName: string, onMixer: (mixer: THREE.AnimationMixer) => void, position: [number, number, number] = [0, 0, 0], phase = 0) {
  const requested = parent.userData.mapAssets as Set<string> | undefined;
  const assets = requested ?? new Set<string>();
  parent.userData.mapAssets = assets;
  if (assets.has(path)) return;
  assets.add(path);
  void loadMapAsset(path).then((gltf) => {
    if (!parent.parent || !assets.has(path)) return;
    const model = cloneMapAsset(gltf, targetHeight, true);
    model.name = name; model.position.x += position[0]; model.position.y += position[1]; model.position.z += position[2];
    parent.add(model);
    const clip = gltf.animations.find((item) => item.name === animationName) ?? gltf.animations.find((item) => item.name === "Idle") ?? gltf.animations[0];
    if (!clip) return;
    const mixer = new THREE.AnimationMixer(model);
    mixer.clipAction(clip).setLoop(THREE.LoopRepeat, Infinity).play();
    mixer.setTime(phase % clip.duration);
    onMixer(mixer);
  }).catch((error) => {
    assets.delete(path);
    console.warn(`[WorldMap3D] no se pudo cargar el modelo animado ${path}`, error);
  });
}

function addMarkerMesh(group: THREE.Group, geometry: THREE.BufferGeometry, color: string | number, position: [number, number, number], options: { roughness?: number; emissive?: string | number; emissiveIntensity?: number; transparent?: boolean; opacity?: number; side?: THREE.Side } = {}) {
  const material = new THREE.MeshStandardMaterial({ color, roughness: options.roughness ?? 0.82, emissive: options.emissive, emissiveIntensity: options.emissiveIntensity ?? 0, transparent: options.transparent ?? false, opacity: options.opacity ?? 1, side: options.side });
  material.userData.ownsMaterial = true;
  geometry.userData.ownsGeometry = true;
  const mesh = new THREE.Mesh(geometry, material);
  mesh.position.set(...position);
  group.add(mesh);
  return mesh;
}

function addCityArchitecture(parent: THREE.Group, relation: string) {
  const visual = new THREE.Group(); visual.name = "city-marker-3d"; parent.add(visual);
  const detail = new THREE.Group(); detail.name = "city-marker-detail"; visual.add(detail);
  const far = new THREE.Group(); far.name = "city-marker-far"; visual.add(far);
  const ring = addMarkerMesh(visual, new THREE.RingGeometry(181, 197, 32), relation === "own" ? "#e8c468" : RELATION_COLORS[relation] ?? "#e8c468", [0, 18, 0], { transparent: true, opacity: relation === "own" ? 0.88 : 0.38, side: THREE.DoubleSide });
  ring.rotation.x = -Math.PI / 2; ring.name = "city-marker-ring";
  return visual;
}

function addBanner(parent: THREE.Group, config: unknown, key: string, display: "city-banner" | "alliance-standard", offsetX: number) {
  const emblem = normalizeHeraldry(config, key);
  const svg = createHeraldrySvg(emblem, display, 64, `${display}-${key}`);
  const image = new Image();
  image.onload = () => {
    if (!parent.parent) return;
    const canvas = document.createElement("canvas"); canvas.width = 64; canvas.height = 64;
    const context = canvas.getContext("2d"); if (!context) return;
    context.drawImage(image, 0, 0, 64, 64);
    const texture = new THREE.CanvasTexture(canvas); texture.colorSpace = THREE.SRGBColorSpace;
    const bannerGroup = new THREE.Group(); bannerGroup.name = "city-banner-3d"; bannerGroup.position.set(offsetX, 180, 105); parent.add(bannerGroup);
    addMarkerMesh(bannerGroup, new THREE.CylinderGeometry(2.3, 2.8, 112, 5), "#d8bf7d", [0, 48, 0]);
    const geometry = new THREE.PlaneGeometry(40, 54); geometry.userData.ownsGeometry = true;
    const material = new THREE.MeshStandardMaterial({ map: texture, transparent: true, side: THREE.DoubleSide, roughness: 0.9 });
    material.userData.ownsMaterial = true; material.userData.ownsTexture = true;
    const flag = new THREE.Mesh(geometry, material); flag.position.set(22, 72, 0); flag.rotation.y = Math.PI / 2; bannerGroup.add(flag);
  };
  image.src = `data:image/svg+xml;charset=utf-8,${encodeURIComponent(svg)}`;
}

function addCampArchitecture(parent: THREE.Group, archetype: string) {
  const visual = new THREE.Group(); visual.name = "camp-marker-3d"; parent.add(visual);
  const detail = new THREE.Group(); detail.name = "camp-marker-detail"; visual.add(detail);
  const color = ARCHETYPE_COLORS[archetype] ?? "#d75f43";
  const ring = addMarkerMesh(visual, new THREE.RingGeometry(127, 145, 28), color, [0, 12, 0], { transparent: true, opacity: 0.42, side: THREE.DoubleSide });
  ring.rotation.x = -Math.PI / 2;
  return visual;
}

function markerScaleForZoom(zoom: number) { return THREE.MathUtils.clamp(0.68 + Math.max(0, zoom - 0.04) * 1.65, 0.68, 1.35); }

function createLabel(container: HTMLDivElement, key: string, text: string, style: "city" | "camp" | "region" | "poi", x: number, y: number, z: number, offset: number, visibleFromZoom = 0) {
  let entry = (container as any).__labels?.get(key) as LabelEntry | undefined;
  if (!entry) {
    const el = document.createElement("div");
    el.dataset.label = key;
    el.style.position = "absolute"; el.style.transform = "translate(-50%,-50%)"; el.style.whiteSpace = "nowrap";
    el.style.pointerEvents = "none"; el.style.fontFamily = style === "region" || style === "poi" ? "Georgia,serif" : "Georgia,serif";
    el.style.textShadow = "0 2px 5px #000,0 0 3px #000";
    el.style.transition = "opacity 120ms ease";
    if (style === "city" || style === "camp") {
      el.style.padding = "3px 7px"; el.style.borderRadius = "6px"; el.style.background = "rgba(8,15,14,.86)";
      el.style.border = `1px solid ${style === "city" ? "rgba(232,196,104,.6)" : "rgba(215,95,67,.7)"}`;
      el.style.color = style === "city" ? "#f5e6bf" : "#ffe6c0"; el.style.fontSize = "11px"; el.style.fontWeight = "700";
    } else {
      el.style.color = style === "region" ? "rgba(240,225,195,.82)" : "rgba(200,230,255,.84)";
      el.style.fontSize = style === "region" ? "13px" : "11px"; el.style.fontStyle = style === "poi" ? "italic" : "normal";
      el.style.letterSpacing = style === "region" ? "1.3px" : "0";
    }
    el.textContent = text; container.appendChild(el);
    const labels: Map<string, LabelEntry> = (container as any).__labels ?? new Map(); labels.set(key, { el, x, y, z, offset, visibleFromZoom }); (container as any).__labels = labels;
    entry = labels.get(key)!;
  } else {
    entry.el.textContent = text; entry.x = x; entry.y = y; entry.z = z; entry.offset = offset; entry.visibleFromZoom = visibleFromZoom;
  }
  return entry;
}

function clearLabelPrefix(container: HTMLDivElement, prefix: string) {
  const labels = (container as any).__labels as Map<string, LabelEntry> | undefined;
  if (!labels) return;
  for (const [key, label] of labels) if (key.startsWith(prefix)) { label.el.remove(); labels.delete(key); }
}

function pruneLabelPrefix(container: HTMLDivElement, prefix: string, keep: Set<string>) {
  const labels = (container as any).__labels as Map<string, LabelEntry> | undefined;
  if (!labels) return;
  for (const [key, label] of labels) if (key.startsWith(prefix) && !keep.has(key.slice(prefix.length))) { label.el.remove(); labels.delete(key); }
}

function getBase64Bytes(value: string) {
  const binary = atob(value); const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

function mapHeight(terrain: TerrainData, x: number, z: number) {
  const col = THREE.MathUtils.clamp((x / terrain.width + 0.5) * (terrain.cols - 1), 0, terrain.cols - 1);
  const row = THREE.MathUtils.clamp((z / terrain.height + 0.5) * (terrain.rows - 1), 0, terrain.rows - 1);
  const c0 = Math.floor(col), r0 = Math.floor(row), c1 = Math.min(terrain.cols - 1, c0 + 1), r1 = Math.min(terrain.rows - 1, r0 + 1);
  const tx = col - c0, tz = row - r0;
  const a = terrain.heights[r0 * terrain.cols + c0] ?? 0, b = terrain.heights[r0 * terrain.cols + c1] ?? a;
  const c = terrain.heights[r1 * terrain.cols + c0] ?? a, d = terrain.heights[r1 * terrain.cols + c1] ?? a;
  return ((a * (1 - tx) + b * tx) * (1 - tz) + (c * (1 - tx) + d * tx) * tz) * HEIGHT_SCALE;
}

function groundPoint(state: MapScene, clientX: number, clientY: number, planeY = state.target.y) {
  const rect = state.renderer.domElement.getBoundingClientRect();
  const pointer = new THREE.Vector2(((clientX - rect.left) / rect.width) * 2 - 1, -((clientY - rect.top) / rect.height) * 2 + 1);
  const raycaster = new THREE.Raycaster(); raycaster.setFromCamera(pointer, state.camera);
  const direction = raycaster.ray.direction;
  if (Math.abs(direction.y) < 0.001) return null;
  const distance = (planeY - raycaster.ray.origin.y) / direction.y;
  if (distance < 0) return null;
  return raycaster.ray.origin.clone().addScaledVector(direction, distance);
}

function terrainPoint(state: MapScene, clientX: number, clientY: number) {
  const rect = state.renderer.domElement.getBoundingClientRect();
  const pointer = new THREE.Vector2(((clientX - rect.left) / rect.width) * 2 - 1, -((clientY - rect.top) / rect.height) * 2 + 1);
  const raycaster = new THREE.Raycaster(); raycaster.setFromCamera(pointer, state.camera);
  const visibleTerrain = [...state.chunks.values()].map((chunk) => chunk.terrain);
  return raycaster.intersectObjects(visibleTerrain, false)[0]?.point ?? groundPoint(state, clientX, clientY, 0);
}

function projectPoint(state: MapScene, x: number, y: number, z: number) {
  const p = new THREE.Vector3(x, y, z).project(state.camera);
  return { x: (p.x * 0.5 + 0.5) * state.container.clientWidth, y: (-p.y * 0.5 + 0.5) * state.container.clientHeight, visible: p.z >= -1 && p.z <= 1 && Math.abs(p.x) <= 1.2 && Math.abs(p.y) <= 1.2 };
}

function coordToWorld(width: number, height: number, x: number, y: number) { return { x, z: y, y: 0 }; }
function hashUnit(value: string) { let h = 2166136261; for (let i = 0; i < value.length; i++) h = Math.imul(h ^ value.charCodeAt(i), 16777619); return (h >>> 0) / 4294967295; }

function worldPositionAssignment(varying: string) {
  return `
vec4 etheriaPosition = vec4(transformed, 1.0);
#ifdef USE_BATCHING
etheriaPosition = batchingMatrix * etheriaPosition;
#endif
#ifdef USE_INSTANCING
etheriaPosition = instanceMatrix * etheriaPosition;
#endif
etheriaPosition = modelMatrix * etheriaPosition;
${varying} = etheriaPosition.xyz;`;
}

function waterMaterial(time: { value: number }) {
  const material = new THREE.MeshStandardMaterial({ color: 0xffffff, roughness: 0.24, metalness: 0.04, transparent: true, opacity: 0.92, vertexColors: true, depthWrite: false, side: THREE.DoubleSide });
  material.onBeforeCompile = (shader) => {
    shader.uniforms.uEtheriaTime = time;
    shader.vertexShader = shader.vertexShader.replace("#include <common>", "#include <common>\nvarying vec3 vEtheriaWaterPosition;");
    shader.vertexShader = shader.vertexShader.replace("#include <worldpos_vertex>", `#include <worldpos_vertex>${worldPositionAssignment("vEtheriaWaterPosition")}`);
    shader.fragmentShader = shader.fragmentShader.replace("#include <common>", "#include <common>\nuniform float uEtheriaTime;\nvarying vec3 vEtheriaWaterPosition;");
    shader.fragmentShader = shader.fragmentShader.replace("#include <color_fragment>", "#include <color_fragment>\nfloat etheriaRipple = sin(vEtheriaWaterPosition.x * 0.010 + vEtheriaWaterPosition.z * 0.007 + uEtheriaTime * 1.7) * 0.5 + sin(vEtheriaWaterPosition.z * 0.015 - uEtheriaTime * 1.1) * 0.5;\ndiffuseColor.rgb = mix(diffuseColor.rgb, vec3(0.38, 0.78, 0.82), 0.09 + max(0.0, etheriaRipple) * 0.12);");
  };
  material.customProgramCacheKey = () => "etheria-procedural-water-v1";
  return material;
}

function makeTerrainMaterial() {
  const material = new THREE.MeshStandardMaterial({ vertexColors: true, roughness: 0.96, metalness: 0, side: THREE.DoubleSide });
  material.onBeforeCompile = (shader) => {
    shader.vertexShader = shader.vertexShader.replace("#include <common>", "#include <common>\nvarying vec3 vEtheriaTerrainWorldPos;");
    shader.vertexShader = shader.vertexShader.replace("#include <worldpos_vertex>", `#include <worldpos_vertex>${worldPositionAssignment("vEtheriaTerrainWorldPos")}`);
    shader.fragmentShader = shader.fragmentShader.replace("#include <common>", `#include <common>
varying vec3 vEtheriaTerrainWorldPos;
float etheriaTerrainHash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float etheriaTerrainNoise(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(etheriaTerrainHash(i), etheriaTerrainHash(i + vec2(1.0, 0.0)), f.x),
             mix(etheriaTerrainHash(i + vec2(0.0, 1.0)), etheriaTerrainHash(i + vec2(1.0, 1.0)), f.x), f.y);
}`);
    shader.fragmentShader = shader.fragmentShader.replace("#include <color_fragment>", `#include <color_fragment>
float etheriaMacro = etheriaTerrainNoise(vEtheriaTerrainWorldPos.xz * 0.0022);
float etheriaGrain = etheriaTerrainNoise(vEtheriaTerrainWorldPos.xz * 0.028);
diffuseColor.rgb *= 0.91 + etheriaMacro * 0.12 + etheriaGrain * 0.035;`);
  };
  material.customProgramCacheKey = () => "etheria-world-terrain-detail-v1";
  return material;
}

function createRoadRibbon(points: THREE.Vector3[], width: number, color: number, opacity: number) {
  if (points.length < 2) return null;
  const positions = new Float32Array(points.length * 2 * 3), indices = new Uint32Array((points.length - 1) * 6);
  for (let i = 0; i < points.length; i++) {
    const prev = points[Math.max(0, i - 1)], next = points[Math.min(points.length - 1, i + 1)];
    const dx = next.x - prev.x, dz = next.z - prev.z, len = Math.hypot(dx, dz) || 1;
    const nx = -dz / len * width / 2, nz = dx / len * width / 2;
    const p = points[i];
    positions.set([p.x + nx, p.y, p.z + nz, p.x - nx, p.y, p.z - nz], i * 6);
  }
  for (let i = 0; i < points.length - 1; i++) {
    const a = i * 2, b = a + 1, c = a + 2, d = a + 3, o = i * 6;
    indices.set([a, c, b, b, c, d], o);
  }
  const geometry = new THREE.BufferGeometry(); geometry.setAttribute("position", new THREE.BufferAttribute(positions, 3)); geometry.setIndex(new THREE.BufferAttribute(indices, 1)); geometry.computeVertexNormals();
  return new THREE.Mesh(geometry, new THREE.MeshStandardMaterial({ color, roughness: 1, transparent: opacity < 1, opacity, side: THREE.DoubleSide, depthWrite: opacity >= 1 }));
}

function disposeGroup(group: THREE.Group) {
  group.traverse((object) => {
    const mesh = object as THREE.Mesh;
    if (mesh.geometry && !mesh.geometry.userData.sharedMapAsset) mesh.geometry.dispose();
    const material = mesh.material;
    const disposeMaterial = (item: THREE.Material) => {
      if (item.userData.sharedMapAsset) return;
      if (item.userData.ownsTexture && "map" in item) (item as THREE.MeshStandardMaterial).map?.dispose();
      item.dispose();
    };
    if (Array.isArray(material)) material.forEach(disposeMaterial); else if (material) disposeMaterial(material);
  });
  group.clear();
}

function disposeMarkerVisuals(group: THREE.Group) {
  group.traverse((object) => {
    const mesh = object as THREE.Mesh;
    if (mesh.geometry?.userData.ownsGeometry) mesh.geometry.dispose();
    const materials = Array.isArray(mesh.material) ? mesh.material : mesh.material ? [mesh.material] : [];
    for (const material of materials) {
      if (material.userData.ownsTexture && "map" in material) (material as THREE.MeshStandardMaterial).map?.dispose();
      if (material.userData.ownsMaterial) material.dispose();
    }
  });
  group.clear();
}

function makeTerrainCells(terrain: TerrainData, mask: WorldTerrainMaskData) {
  const kindColors = new Map<TerrainKind, THREE.Color>();
  const entries = mask.cells.map((kind, index) => ({ kind, index })).filter((entry) => entry.kind !== "PLAINS");
  const geometry = new THREE.PlaneGeometry(1, 1); geometry.rotateX(-Math.PI / 2);
  const material = new THREE.MeshBasicMaterial({ color: 0xffffff, transparent: true, opacity: 0.44, vertexColors: false, depthWrite: false, side: THREE.DoubleSide });
  const mesh = new THREE.InstancedMesh(geometry, material, entries.length);
  mesh.renderOrder = 4;
  const matrix = new THREE.Matrix4(); const position = new THREE.Vector3(); const quaternion = new THREE.Quaternion();
  const scale = new THREE.Vector3(terrain.width / mask.columns, 1, terrain.height / mask.rows);
  const color = new THREE.Color();
  entries.forEach(({ kind, index }, instance) => {
    const col = index % mask.columns, row = Math.floor(index / mask.columns);
    const x = -terrain.width / 2 + (col + 0.5) * scale.x, z = -terrain.height / 2 + (row + 0.5) * scale.z;
    position.set(x, mapHeight(terrain, x, z) + 7, z); matrix.compose(position, quaternion, scale); mesh.setMatrixAt(instance, matrix);
    const hex = TERRAIN_COLOR_HEX[kind] ?? "#ffffff";
    if (!kindColors.has(kind)) kindColors.set(kind, new THREE.Color(hex));
    color.copy(kindColors.get(kind)!); mesh.setColorAt(instance, color);
  });
  mesh.instanceMatrix.needsUpdate = true; if (mesh.instanceColor) mesh.instanceColor.needsUpdate = true;
  return mesh;
}

export function WorldMap3D({
  cities, active = true, mapConfig, myCityId, onSelectCityId, onDoubleClickMyCity,
  barbarianCamps = [], onSelectCamp, movements = [], seasonState, editorMode = false,
  terrainMask, worldId = null, selectedTerrain, brushSize = 2, showTerrainOverlay = true,
  terrainTool = "brush", onTerrainChange, onPickTerrain,
}: {
  cities: WorldCity[]; active?: boolean; mapConfig: MapConfig | null; myCityId?: string | null;
  onSelectCityId?: (cityId: string, position: { x: number; y: number }) => void;
  onDoubleClickMyCity?: () => void; barbarianCamps?: BarbarianCamp[];
  onSelectCamp?: (camp: BarbarianCamp, position: { x: number; y: number }) => void;
  movements?: MovementWithRelation[]; seasonState?: any; editorMode?: boolean;
  terrainMask?: WorldTerrainMaskData | null; worldId?: string | null; selectedTerrain?: TerrainKind;
  brushSize?: number; showTerrainOverlay?: boolean; terrainTool?: "brush" | "fill" | "picker";
  onTerrainChange?: (mask: WorldTerrainMaskData) => void; onPickTerrain?: (kind: TerrainKind) => void;
}) {
  const { t } = useI18n();
  const hostRef = useRef<HTMLDivElement>(null);
  const stateRef = useRef<MapScene | null>(null);
  const refs = useRef({ cities, barbarianCamps, movements, myCityId, onSelectCityId, onSelectCamp, onDoubleClickMyCity, active, seasonState, editorMode, terrainMask, selectedTerrain, brushSize, showTerrainOverlay, terrainTool, onTerrainChange, onPickTerrain, t });
  refs.current = { cities, barbarianCamps, movements, myCityId, onSelectCityId, onSelectCamp, onDoubleClickMyCity, active, seasonState, editorMode, terrainMask, selectedTerrain, brushSize, showTerrainOverlay, terrainTool, onTerrainChange, onPickTerrain, t };
  const [sceneError, setSceneError] = useState<string | null>(null);
  const [sceneReady, setSceneReady] = useState(false);
  const [weatherOverride, setWeatherOverride] = useState<WorldWeatherOverride>(null);
  const [weatherIntensity, setWeatherIntensity] = useState(0.72);
  const [weatherFlashesEnabled, setWeatherFlashesEnabled] = useState(true);
  const [weatherDebugOpen, setWeatherDebugOpen] = useState(false);
  const [weatherStatus, setWeatherStatus] = useState<WorldWeatherVisualState | null>(null);
  const weatherStatusUpdatedAt = useRef(0);
  const weatherRef = useRef({ override: weatherOverride, intensity: weatherIntensity, flashesEnabled: weatherFlashesEnabled, debugOpen: weatherDebugOpen });
  weatherRef.current = { override: weatherOverride, intensity: weatherIntensity, flashesEnabled: weatherFlashesEnabled, debugOpen: weatherDebugOpen };
  const terrainPreset = mapConfig?.terrainPreset ?? "CLASSIC";

  const syncCityMarkers = useCallback((state: MapScene) => {
    if (!state.terrain) return;
    const current = refs.current;
    const incoming = current.cities;
    const ids = new Set(incoming.map((city) => city.id));
    for (const [id, group] of state.cities) {
      if (!ids.has(id)) {
        disposeMarkerVisuals(group);
        group.parent?.remove(group); state.cities.delete(id);
        state.interactive = state.interactive.filter((object) => object.parent !== group);
      }
    }
    for (const city of incoming) {
      const isOwn = city.id === current.myCityId;
      const relation = city.relation ?? (isOwn ? "own" : "neutral");
      const signature = `${city.name}:${city.level}:${city.race ?? ""}:${isOwn}:${relation}:${city.allianceId}:${JSON.stringify(city.heraldry)}:${JSON.stringify(city.allianceHeraldry)}`;
      let group = state.cities.get(city.id);
      if (group && group.userData.signature !== signature) {
        disposeMarkerVisuals(group);
        group.parent?.remove(group); state.interactive = state.interactive.filter((object) => object.parent !== group); state.cities.delete(city.id); group = undefined;
      }
      const y = mapHeight(state.terrain, city.posX, city.posY);
      if (!group) {
        group = new THREE.Group(); group.userData = { kind: "city", id: city.id, signature, city, worldX: city.posX, worldZ: city.posY };
        group.position.set(city.posX, y, city.posY); state.markerRoot.add(group); state.cities.set(city.id, group);
        const hit = new THREE.Mesh(new THREE.SphereGeometry(1, 12, 8), new THREE.MeshBasicMaterial({ transparent: true, opacity: 0, colorWrite: false, depthWrite: false }));
        hit.position.y = 46; hit.userData = { kind: "city", id: city.id, city }; group.add(hit); state.interactive.push(hit);
        const visual = addCityArchitecture(group, relation); group.userData.visual = visual;
        addBanner(visual, city.heraldry, city.userId ?? city.id, "city-banner", -28);
        if (city.allianceId) addBanner(visual, city.allianceHeraldry, city.allianceId, "alliance-standard", 30);
      } else {
        group.position.set(city.posX, y, city.posY); group.userData.city = city; group.userData.worldX = city.posX; group.userData.worldZ = city.posY;
      }
      createLabel(state.labelLayer, `city:${city.id}`, `${city.name}${city.level != null ? ` · Lv.${city.level}` : ""}`, "city", city.posX, y, city.posY, -52, 0.055);
      const hit = group.children.find((child) => child.userData.kind === "city");
      if (hit) (hit as THREE.Mesh).scale.setScalar(46 / state.zoom);
    }
    pruneLabelPrefix(state.labelLayer, "city:", ids);
    state.labels = (state.labelLayer as any).__labels ?? new Map();
  }, []);

  const syncCampMarkers = useCallback((state: MapScene) => {
    if (!state.terrain) return;
    state.campMixers = [];
    const incoming = refs.current.barbarianCamps.filter((camp) => camp.status === "ACTIVE");
    const ids = new Set(incoming.map((camp) => camp.id));
    for (const [id, group] of state.camps) {
      if (!ids.has(id)) { disposeMarkerVisuals(group); group.parent?.remove(group); state.camps.delete(id); state.interactive = state.interactive.filter((object) => object.parent !== group); }
    }
    for (const camp of incoming) {
      const signature = `${camp.name}:${camp.level}:${camp.archetype}`;
      let group = state.camps.get(camp.id);
      if (group && group.userData.signature !== signature) { disposeMarkerVisuals(group); group.parent?.remove(group); state.interactive = state.interactive.filter((object) => object.parent !== group); state.camps.delete(camp.id); group = undefined; }
      const y = mapHeight(state.terrain, camp.posX, camp.posY);
      if (!group) {
        group = new THREE.Group(); group.userData = { kind: "camp", id: camp.id, signature, camp, worldX: camp.posX, worldZ: camp.posY };
        group.position.set(camp.posX, y, camp.posY); state.markerRoot.add(group); state.camps.set(camp.id, group);
        const hit = new THREE.Mesh(new THREE.SphereGeometry(1, 12, 8), new THREE.MeshBasicMaterial({ transparent: true, opacity: 0, colorWrite: false, depthWrite: false }));
        hit.position.y = 34; hit.userData = { kind: "camp", id: camp.id, camp }; group.add(hit); state.interactive.push(hit);
        const visual = addCampArchitecture(group, camp.archetype); group.userData.visual = visual;
      } else { group.position.set(camp.posX, y, camp.posY); group.userData.camp = camp; }
      if (group.userData.campMixer instanceof THREE.AnimationMixer && !state.campMixers.includes(group.userData.campMixer)) state.campMixers.push(group.userData.campMixer);
      createLabel(state.labelLayer, `camp:${camp.id}`, `${camp.name} · Lv.${camp.level}`, "camp", camp.posX, y, camp.posY, -52, 0.055);
      const hit = group.children.find((child) => child.userData.kind === "camp"); if (hit) (hit as THREE.Mesh).scale.setScalar(54 / state.zoom);
    }
    pruneLabelPrefix(state.labelLayer, "camp:", ids);
    state.labels = (state.labelLayer as any).__labels ?? new Map();
  }, []);

  const syncMovementRoutes = useCallback((state: MapScene) => {
    if (!state.terrain) return;
    disposeGroup(state.movementRoot); state.movementItems = []; state.interactive = state.interactive.filter((object) => !object.userData.movementId);
    for (const movement of refs.current.movements) {
      const raw = movement.path && movement.path.length > 1 ? movement.path : [movement.from, movement.to];
      const ordered = movement.status === "RETURNING" && movement.returnsAt ? [...raw].reverse() : raw;
      const curvePoints = ordered.map((point) => new THREE.Vector3(point.x, mapHeight(state.terrain!, point.x, point.y) + 18, point.y));
      if (curvePoints.length < 2) continue;
      const curve = new THREE.CatmullRomCurve3(curvePoints, false, "centripetal");
      const points = curve.getPoints(Math.max(12, curvePoints.length * 8));
      const positions = new Float32Array(points.length * 3); points.forEach((point, index) => positions.set([point.x, point.y, point.z], index * 3));
      const relation = movement.relation ?? "neutral";
      const color = movement.type === "TRADE" || movement.type === "BARBARIAN_TRADE" ? "#a0e870" : movement.type === "BARBARIAN_MOVE" ? "#c8a060" : movement.type === "BARBARIAN_VS_BARBARIAN" ? "#e84040" : RELATION_COLORS[relation] ?? "#b9b3a4";
      const lineGeometry = new THREE.BufferGeometry(); lineGeometry.setAttribute("position", new THREE.BufferAttribute(positions, 3));
      const line = new THREE.Line(lineGeometry, new THREE.LineBasicMaterial({ color, transparent: true, opacity: 0.58 })); state.movementRoot.add(line);
      const isTrade = movement.type === "TRADE" || movement.type === "BARBARIAN_TRADE";
      const mixers: THREE.AnimationMixer[] = [];
      let icon: THREE.Object3D;
      let hit: THREE.Object3D;
      if (isTrade) {
        const marker = new THREE.Mesh(new THREE.OctahedronGeometry(24, 0), new THREE.MeshStandardMaterial({ color, emissive: color, emissiveIntensity: 0.12, roughness: 0.6 }));
        marker.userData = { movementId: movement.id, movement }; marker.renderOrder = 12;
        icon = marker; hit = marker;
      } else {
        const formation = new THREE.Group(); formation.name = "marching-unit-3d"; formation.userData = { movementId: movement.id, movement };
        const hitSphere = new THREE.Mesh(new THREE.SphereGeometry(1, 10, 8), new THREE.MeshBasicMaterial({ transparent: true, opacity: 0, colorWrite: false, depthWrite: false }));
        hitSphere.position.y = 58; hitSphere.userData = { movementId: movement.id, movement }; hit = hitSphere;
        state.movementRoot.add(hitSphere); state.interactive.push(hitSphere);
        icon = formation;
        const barbarianUnit = movement.type === "BARBARIAN_RAID" || movement.type === "BARBARIAN_MOVE" || movement.type === "BARBARIAN_VS_BARBARIAN";
        const assetPath = barbarianUnit
          ? "/assets/village/kaykit-adventurers/Barbarian.glb"
          : "/assets/village/kaykit-adventurers/Knight.glb";
        const returnStart = movement.status === "RETURNING" ? movement.resolvedAt ?? movement.arrivesAt : movement.startedAt;
        const phase = hashUnit(movement.id) + Math.max(0, Date.now() - new Date(returnStart).getTime()) / 1000;
        formation.userData.assetPath = assetPath;
        formation.userData.assetName = barbarianUnit ? "marching-barbarian" : "marching-knight";
        formation.userData.animationPhase = phase;
      }
      icon.userData = { ...icon.userData, movementId: movement.id, movement };
      state.movementRoot.add(icon);
      if (isTrade) state.interactive.push(hit);
      state.movementItems.push({ movement, icon, curve, mixers, hit, humanoid: !isTrade });
    }
  }, []);

  const syncRoads = useCallback((state: MapScene) => {
    if (!state.terrain) return;
    disposeGroup(state.roadRoot);
    for (const road of state.roads) {
      if (road.points.length < 2) continue;
      const raw = road.points.map((point) => new THREE.Vector3(point.x, mapHeight(state.terrain!, point.x, point.y) + 9, point.y));
      const curve = new THREE.CatmullRomCurve3(raw, false, "centripetal");
      const points = curve.getPoints(Math.max(16, raw.length * 10));
      const main = road.kind === "KING'S_ROAD";
      const under = createRoadRibbon(points, main ? 76 : 44, 0x33291d, main ? 0.66 : 0.48);
      const top = createRoadRibbon(points.map((point) => point.clone().add(new THREE.Vector3(0, 5, 0))), main ? 38 : 22, main ? 0xb9975d : 0x9d8059, main ? 0.76 : 0.6);
      if (under) state.roadRoot.add(under); if (top) state.roadRoot.add(top);
    }
  }, []);

  const syncRegionData = useCallback((state: MapScene) => {
    if (!state.terrain) return;
    disposeGroup(state.regionRoot); clearLabelPrefix(state.labelLayer, "region:"); clearLabelPrefix(state.labelLayer, "geo:");
    const regionMap = state.regionMap;
    if (regionMap) {
      const ids = getBase64Bytes(regionMap.ids), positions: number[] = [];
      const w = regionMap.cols, h = regionMap.rows;
      const point = (col: number, row: number) => {
        const x = (col / w - 0.5) * state.width, z = (row / h - 0.5) * state.height;
        return new THREE.Vector3(x, mapHeight(state.terrain!, x, z) + 10, z);
      };
      for (let row = 0; row < h; row++) for (let col = 0; col < w; col++) {
        const index = row * w + col, id = ids[index]; if (id === 255) continue;
        if (col + 1 < w && ids[index + 1] !== id && ids[index + 1] !== 255) {
          const a = point(col + 1, row), b = point(col + 1, row + 1); positions.push(a.x, a.y, a.z, b.x, b.y, b.z);
        }
        if (row + 1 < h && ids[index + w] !== id && ids[index + w] !== 255) {
          const a = point(col, row + 1), b = point(col + 1, row + 1); positions.push(a.x, a.y, a.z, b.x, b.y, b.z);
        }
      }
      if (positions.length) {
        const geometry = new THREE.BufferGeometry(); geometry.setAttribute("position", new THREE.Float32BufferAttribute(positions, 3));
        state.regionRoot.add(new THREE.LineSegments(geometry, new THREE.LineBasicMaterial({ color: 0xe6d1a0, transparent: true, opacity: 0.32, depthWrite: false })));
      }
    }
    for (const region of state.regions) {
      const y = mapHeight(state.terrain, region.centroidX, region.centroidY);
      createLabel(state.labelLayer, `region:${region.id}`, region.name, "region", region.centroidX, y, region.centroidY, -8, 0.055);
    }
    for (const poi of state.pois) {
      const y = mapHeight(state.terrain, poi.x, poi.y); const color = POI_COLORS[poi.type] ?? "#d8bd82";
      const icon = poi.type === "PEAK" || poi.type === "MOUNTAIN_PASS" ? "▲" : poi.type.includes("HARBOR") || poi.type === "HARBOR" ? "⚓" : poi.type === "RUINS" ? "⌂" : poi.type === "RIVER_CROSSING" ? "≈" : poi.type === "RESOURCE_DEPOSIT" || poi.type === "RESOURCE" ? "◆" : "✦";
      const label = createLabel(state.labelLayer, `poi:${poi.id}`, `${icon} ${poi.name}`, "poi", poi.x, y, poi.y, -16, 0.07);
      label.el.style.color = color; label.el.style.padding = "2px 5px"; label.el.style.borderRadius = "8px"; label.el.style.background = "rgba(8,15,14,.64)";
    }
    state.labels = (state.labelLayer as any).__labels ?? new Map();
  }, []);

  const syncEditorOverlay = useCallback((state: MapScene) => {
    disposeGroup(state.editorOverlay);
    if (!state.terrain || !refs.current.editorMode || !refs.current.showTerrainOverlay || !refs.current.terrainMask) return;
    state.editorOverlay.add(makeTerrainCells(state.terrain, refs.current.terrainMask));
  }, []);

  const syncCamera = useCallback((state: MapScene) => {
    const aspect = Math.max(0.35, state.container.clientWidth / Math.max(1, state.container.clientHeight));
    state.camera.left = -state.container.clientWidth / 2; state.camera.right = state.container.clientWidth / 2;
    state.camera.top = state.container.clientHeight / 2; state.camera.bottom = -state.container.clientHeight / 2;
    state.camera.zoom = state.zoom; state.camera.updateProjectionMatrix();
    const distance = Math.max(state.width, state.height) * 1.8;
    state.camera.position.set(state.target.x + distance * 0.68, state.target.y + distance * 0.92, state.target.z + distance * 0.68);
    state.camera.lookAt(state.target); state.camera.updateMatrixWorld();
    void aspect;
  }, []);

  const updateVisibleChunks = useCallback((state: MapScene) => {
    if (!state.terrain) return;
    const now = performance.now(); if (now - state.lastChunkUpdate < 180) return; state.lastChunkUpdate = now;
    const { cols, rows, width, height } = state.terrain; const chunkCells = 64;
    const lod = state.zoom < 0.055 ? 2 : state.zoom < 0.12 ? 1 : 0; const step = 1 << lod;
    state.camera.updateMatrixWorld();
    const corners: Array<[number, number]> = [[-1, -1], [-1, 1], [1, -1], [1, 1]]; const points: THREE.Vector3[] = [];
    const raycaster = new THREE.Raycaster();
    for (const [x, y] of corners) {
      raycaster.setFromCamera(new THREE.Vector2(x, y), state.camera);
      for (const planeY of [0, MAX_TERRAIN_HEIGHT]) {
        const d = raycaster.ray.direction; if (Math.abs(d.y) < 0.001) continue;
        const t = (planeY - raycaster.ray.origin.y) / d.y; if (t >= 0) points.push(raycaster.ray.origin.clone().addScaledVector(d, t));
      }
    }
    if (!points.length) return;
    const minX = Math.min(...points.map((p) => p.x)), maxX = Math.max(...points.map((p) => p.x));
    const minZ = Math.min(...points.map((p) => p.z)), maxZ = Math.max(...points.map((p) => p.z));
    const chunkCols = Math.ceil((cols - 1) / chunkCells), chunkRows = Math.ceil((rows - 1) / chunkCells);
    const minCol = THREE.MathUtils.clamp(Math.floor(((minX / width + 0.5) * (cols - 1)) / chunkCells) - 1, 0, chunkCols - 1);
    const maxCol = THREE.MathUtils.clamp(Math.floor(((maxX / width + 0.5) * (cols - 1)) / chunkCells) + 1, 0, chunkCols - 1);
    const minRow = THREE.MathUtils.clamp(Math.floor(((minZ / height + 0.5) * (rows - 1)) / chunkCells) - 1, 0, chunkRows - 1);
    const maxRow = THREE.MathUtils.clamp(Math.floor(((maxZ / height + 0.5) * (rows - 1)) / chunkCells) + 1, 0, chunkRows - 1);
    const centerCol = (state.target.x / width + 0.5) * (cols - 1) / chunkCells;
    const centerRow = (state.target.z / height + 0.5) * (rows - 1) / chunkCells;
    const keys: Array<{ cx: number; cy: number; key: string; distance: number }> = [];
    for (let cy = minRow; cy <= maxRow; cy++) for (let cx = minCol; cx <= maxCol; cx++) {
      keys.push({ cx, cy, key: `${cx}:${cy}`, distance: (cx - centerCol) ** 2 + (cy - centerRow) ** 2 });
    }
    keys.sort((a, b) => a.distance - b.distance);
    state.desiredChunks = new Set(keys.map((entry) => entry.key));
    // Detailed GLTF foliage is useful near the camera, but dozens of tiny
    // meshes across the whole map add draw calls without helping readability.
    const showVegetation = state.zoom >= 0.055;
    state.decorationChunks.forEach((group, key) => { group.visible = showVegetation && state.desiredChunks.has(key); });
    for (const entry of keys) {
      const existing = state.chunks.get(entry.key);
      if (existing?.lod === lod) { existing.usedAt = now; continue; }
      if ([...state.requestedChunks.values()].includes(entry.key)) continue;
      const requestId = ++state.requestId; state.requestedChunks.set(requestId, entry.key);
      state.worker.postMessage({ type: "chunk", cx: entry.cx, cy: entry.cy, step, requestId });
    }
    for (const [key, entry] of state.chunks) {
      if (state.desiredChunks.has(key)) continue;
      const [cx, cy] = key.split(":").map(Number);
      const distance = (cx - centerCol) ** 2 + (cy - centerRow) ** 2;
      if (distance > 49 || state.chunks.size > 260) {
        state.terrainRoot.remove(entry.terrain); entry.terrain.geometry.dispose();
        if (entry.water) { state.waterRoot.remove(entry.water); entry.water.dispose(); }
        state.chunks.delete(key);
      }
    }
  }, []);

  const updateLabels = useCallback((state: MapScene) => {
    const now = performance.now(); if (now - state.lastLabelUpdate < 60) return; state.lastLabelUpdate = now;
    state.camera.updateMatrixWorld();
    for (const [key, label] of state.labels) {
      const projected = projectPoint(state, label.x, label.y, label.z);
      const zoomVisible = state.zoom >= (label.visibleFromZoom ?? 0) && state.zoom <= (label.visibleToZoom ?? Infinity);
      label.el.style.display = projected.visible && zoomVisible ? "block" : "none";
      if (projected.visible) {
        label.el.style.left = `${projected.x}px`; label.el.style.top = `${projected.y + label.offset}px`;
        if (key.startsWith("region:")) label.el.style.opacity = String(THREE.MathUtils.clamp((state.zoom - 0.025) * 12, 0, 0.82));
      }
    }
    const markerScale = markerScaleForZoom(state.zoom);
    for (const group of state.cities.values()) {
      const visual = group.userData.visual as THREE.Group | undefined;
      if (visual) {
        visual.scale.setScalar(markerScale);
        const detail = visual.getObjectByName("city-marker-detail");
        const far = visual.getObjectByName("city-marker-far");
        const city = group.userData.city as WorldCity;
        if (detail) {
          detail.visible = state.zoom >= 0.075;
          if (detail.visible) attachMapAsset(detail as THREE.Group, cityAssetPath(city, "castle"), 250, "city-castle-asset");
        }
        if (far) {
          far.visible = state.zoom < 0.075;
          if (far.visible) attachMapAsset(far as THREE.Group, cityAssetPath(city, "tower"), 112, "city-tower-asset");
        }
      }
      const hit = group.children.find((child) => child.userData.kind === "city") as THREE.Mesh | undefined;
      if (hit) hit.scale.setScalar(46 / state.zoom);
    }
    for (const group of state.camps.values()) {
      const visual = group.userData.visual as THREE.Group | undefined;
      if (visual) {
        visual.scale.setScalar(markerScale);
        const detail = visual.getObjectByName("camp-marker-detail") as THREE.Group | undefined;
        if (detail) {
          detail.visible = state.zoom >= 0.055;
          if (detail.visible && !detail.userData.assetsRequested) {
            detail.userData.assetsRequested = true;
            attachMapAsset(detail, "/assets/village/kaykit-medieval-hex/gltf/decoration/props/tent.gltf", 156, "barbarian-camp-tent");
            attachAnimatedMapAsset(detail, "/assets/village/kaykit-adventurers/Barbarian.glb", 116, "barbarian-camp-guard", "Idle", (mixer) => {
              group.userData.campMixer = mixer;
              if (!state.disposed) state.campMixers.push(mixer);
            }, [104, 0, 34], hashUnit(`${group.userData.id}:idle`));
          }
        }
        const fire = visual.getObjectByName("camp-marker-fire");
        if (fire) fire.scale.set(1, 0.84 + Math.sin(now * 0.006 + group.position.x * 0.001) * 0.2, 1);
      }
      const hit = group.children.find((child) => child.userData.kind === "camp") as THREE.Mesh | undefined;
      if (hit) hit.scale.setScalar(54 / state.zoom);
    }
  }, []);

  const refreshEntities = useCallback((state: MapScene) => {
    syncCityMarkers(state); syncCampMarkers(state); syncMovementRoutes(state); syncRoads(state); syncRegionData(state); syncEditorOverlay(state);
  }, [syncCityMarkers, syncCampMarkers, syncMovementRoutes, syncRoads, syncRegionData, syncEditorOverlay]);

  const syncDecorations = useCallback(async (state: MapScene) => {
    if (!state.terrain) return;
    const generation = ++state.decorationGeneration;
    disposeGroup(state.decorationRoot);
    state.decorationChunks.clear();
    if (!state.decorations.length) return;

    const loader = new GLTFLoader();
    const definitions: Array<{ kind: Decoration["kind"]; variant: number; path: string; targetHeight: number; color: number }> = [
      { kind: "broadleaf", variant: 0, path: "/assets/village/quaternius-stylized-nature/glTF/CommonTree_1.gltf", targetHeight: 270, color: 0x35643a },
      { kind: "broadleaf", variant: 1, path: "/assets/village/quaternius-stylized-nature/glTF/CommonTree_2.gltf", targetHeight: 285, color: 0x35643a },
      { kind: "pine", variant: 0, path: "/assets/village/quaternius-stylized-nature/glTF/CommonTree_3.gltf", targetHeight: 310, color: 0x17492e },
      { kind: "pine", variant: 1, path: "/assets/village/quaternius-stylized-nature/glTF/CommonTree_2.gltf", targetHeight: 295, color: 0x17492e },
      { kind: "rock", variant: 0, path: "/assets/village/quaternius-stylized-nature/glTF/Rock_Medium_1.gltf", targetHeight: 90, color: 0x77796d },
      { kind: "rock", variant: 1, path: "/assets/village/quaternius-stylized-nature/glTF/Rock_Medium_2.gltf", targetHeight: 94, color: 0x77796d },
      { kind: "bush", variant: 0, path: "/assets/village/quaternius-stylized-nature/glTF/Bush_Common.gltf", targetHeight: 116, color: 0x386a39 },
      { kind: "bush", variant: 1, path: "/assets/village/quaternius-stylized-nature/glTF/Bush_Common_Flowers.gltf", targetHeight: 110, color: 0x527a3d },
      { kind: "grass", variant: 0, path: "/assets/village/quaternius-stylized-nature/glTF/Grass_Common_Tall.gltf", targetHeight: 72, color: 0x66833e },
    ];
    const chunkCells = 64;
    const byChunk = new Map<string, Map<string, Decoration[]>>();
    for (const decoration of state.decorations) {
      const variant = decoration.variant & 1;
      const assetKey = `${decoration.kind}:${variant}`;
      const col = THREE.MathUtils.clamp(Math.floor((decoration.x / state.width + 0.5) * (state.terrain.cols - 1)), 0, state.terrain.cols - 1);
      const row = THREE.MathUtils.clamp(Math.floor((decoration.y / state.height + 0.5) * (state.terrain.rows - 1)), 0, state.terrain.rows - 1);
      const chunkKey = `${Math.floor(col / chunkCells)}:${Math.floor(row / chunkCells)}`;
      const assets = byChunk.get(chunkKey) ?? new Map<string, Decoration[]>();
      const list = assets.get(assetKey) ?? []; list.push(decoration); assets.set(assetKey, list); byChunk.set(chunkKey, assets);
    }

    const modelRequests = new Map<string, ReturnType<typeof loader.loadAsync>>();
    const loadModel = (path: string) => {
      let request = modelRequests.get(path);
      if (!request) { request = loader.loadAsync(path); modelRequests.set(path, request); }
      return request;
    };
    const getChunkGroup = (key: string) => {
      let group = state.decorationChunks.get(key);
      if (!group) {
        group = new THREE.Group(); group.visible = state.desiredChunks.has(key);
        group.userData.chunkKey = key; state.decorationChunks.set(key, group); state.decorationRoot.add(group);
      }
      return group;
    };

    await Promise.all(definitions.map(async (definition) => {
      const assetKey = `${definition.kind}:${definition.variant}`;
      const chunks = [...byChunk.entries()].flatMap(([key, assets]) => {
        const instances = assets.get(assetKey);
        return instances?.length ? [{ key, instances }] : [];
      });
      if (!chunks.length || state.disposed) return;
      try {
        const gltf = await loadModel(definition.path);
        if (state.disposed || generation !== state.decorationGeneration) return;
        gltf.scene.updateMatrixWorld(true);
        const parts: Array<{ geometry: THREE.BufferGeometry; material: THREE.Material }> = [];
        const bounds = new THREE.Box3();
        gltf.scene.traverse((object) => {
          const mesh = object as THREE.Mesh;
          if (!mesh.isMesh || !mesh.geometry) return;
          const geometry = mesh.geometry.clone(); geometry.applyMatrix4(mesh.matrixWorld); geometry.computeBoundingBox();
          if (geometry.boundingBox) bounds.union(geometry.boundingBox);
          const sourceMaterials = Array.isArray(mesh.material) ? mesh.material : [mesh.material];
          parts.push({ geometry, material: sourceMaterials[0]?.clone() ?? new THREE.MeshStandardMaterial({ color: 0x597448 }) });
        });
        if (!parts.length) throw new Error("El modelo no contiene geometría visible.");
        const modelHeight = Math.max(1, bounds.max.y - bounds.min.y), modelScale = definition.targetHeight / modelHeight;
        for (const part of parts) {
          part.geometry.scale(modelScale, modelScale, modelScale);
          part.geometry.translate(-((bounds.min.x + bounds.max.x) / 2) * modelScale, -bounds.min.y * modelScale, -((bounds.min.z + bounds.max.z) / 2) * modelScale);
          for (const { key, instances } of chunks) {
            if (state.disposed || generation !== state.decorationGeneration) { part.geometry.dispose(); part.material.dispose(); return; }
            const mesh = new THREE.InstancedMesh(part.geometry, part.material, instances.length);
            mesh.frustumCulled = true; mesh.castShadow = false; mesh.receiveShadow = true;
            mesh.instanceMatrix.setUsage(THREE.StaticDrawUsage);
            const matrix = new THREE.Matrix4(), position = new THREE.Vector3(), quaternion = new THREE.Quaternion(), scale = new THREE.Vector3();
            instances.forEach((decoration, index) => {
              const jitter = hashUnit(decoration.id);
              position.set(decoration.x, mapHeight(state.terrain!, decoration.x, decoration.y), decoration.y);
              quaternion.setFromAxisAngle(new THREE.Vector3(0, 1, 0), jitter * Math.PI * 2);
              const randomScale = 0.78 + hashUnit(`${decoration.id}:scale`) * 0.42;
              scale.setScalar(randomScale); matrix.compose(position, quaternion, scale); mesh.setMatrixAt(index, matrix);
            });
            mesh.instanceMatrix.needsUpdate = true; mesh.computeBoundingSphere(); getChunkGroup(key).add(mesh);
          }
        }
      } catch (error) {
        if (state.disposed || generation !== state.decorationGeneration) return;
        console.warn(`[WorldMap3D] no se pudo cargar el modelo de decoración ${definition.path}`, error);
        // Low-poly fallback keeps terrain detail when an optional GLTF fails.
        for (const { key, instances } of chunks) {
          const geometry = definition.kind === "rock"
            ? new THREE.DodecahedronGeometry(definition.targetHeight * 0.42, 0)
            : definition.kind === "bush"
              ? new THREE.SphereGeometry(definition.targetHeight * 0.42, 8, 6)
              : new THREE.ConeGeometry(definition.targetHeight * 0.32, definition.targetHeight, 5);
          const material = new THREE.MeshStandardMaterial({ color: definition.color, roughness: 0.95 });
          const mesh = new THREE.InstancedMesh(geometry, material, instances.length); const matrix = new THREE.Matrix4();
          instances.forEach((decoration, index) => {
            const jitter = hashUnit(decoration.id); const heightOffset = definition.targetHeight * 0.48;
            const position = new THREE.Vector3(decoration.x, mapHeight(state.terrain!, decoration.x, decoration.y) + heightOffset, decoration.y);
            matrix.compose(position, new THREE.Quaternion().setFromAxisAngle(new THREE.Vector3(0, 1, 0), jitter * Math.PI * 2), new THREE.Vector3().setScalar(0.75 + jitter * 0.5)); mesh.setMatrixAt(index, matrix);
          });
          mesh.instanceMatrix.needsUpdate = true; mesh.computeBoundingSphere();
          if (!state.disposed && generation === state.decorationGeneration) getChunkGroup(key).add(mesh); else { geometry.dispose(); material.dispose(); }
        }
      }
    }));
  }, []);

  const createChunkMesh = useCallback((state: MapScene, result: ChunkResult) => {
    const key = `${result.cx}:${result.cy}`;
    const geometry = new THREE.BufferGeometry();
    geometry.setAttribute("position", new THREE.BufferAttribute(result.positions, 3));
    geometry.setAttribute("normal", new THREE.BufferAttribute(result.normals, 3));
    geometry.setAttribute("color", new THREE.BufferAttribute(result.colors, 3));
    geometry.setAttribute("uv", new THREE.BufferAttribute(result.uvs, 2));
    geometry.setIndex(new THREE.BufferAttribute(result.indices, 1)); geometry.computeBoundingSphere();
    const terrainMesh = new THREE.Mesh(geometry, state.terrainMaterial); terrainMesh.frustumCulled = true; terrainMesh.receiveShadow = true; terrainMesh.castShadow = false;
    let waterMesh: THREE.InstancedMesh | undefined;
    if (result.water.length >= 7) {
      const count = Math.floor(result.water.length / 7); const waterGeometry = new THREE.PlaneGeometry(1, 1);
      waterMesh = new THREE.InstancedMesh(waterGeometry, state.waterMaterial, count); waterMesh.frustumCulled = true; waterMesh.renderOrder = 3;
      const dummy = new THREE.Object3D(); const river = new THREE.Color("#2c7783"), lake = new THREE.Color("#418d91");
      for (let i = 0; i < count; i++) {
        const offset = i * 7, x = result.water[offset], y = result.water[offset + 1], z = result.water[offset + 2];
        const width = result.water[offset + 3], length = result.water[offset + 4], angle = result.water[offset + 5], isLake = result.water[offset + 6] > 0.5;
        dummy.position.set(x, y, z); dummy.rotation.set(-Math.PI / 2, angle, 0); dummy.scale.set(width, length, 1); dummy.updateMatrix(); waterMesh.setMatrixAt(i, dummy.matrix); waterMesh.setColorAt(i, isLake ? lake : river);
      }
      waterMesh.instanceMatrix.needsUpdate = true; if (waterMesh.instanceColor) waterMesh.instanceColor.needsUpdate = true;
      waterMesh.computeBoundingSphere(); state.waterRoot.add(waterMesh);
    }
    const previous = state.chunks.get(key);
    if (previous) { state.terrainRoot.remove(previous.terrain); previous.terrain.geometry.dispose(); if (previous.water) { state.waterRoot.remove(previous.water); previous.water.geometry.dispose(); (previous.water as any).dispose?.(); } }
    state.terrainRoot.add(terrainMesh);
    state.chunks.set(key, { lod: result.step === 1 ? 0 : result.step === 2 ? 1 : 2, terrain: terrainMesh, water: waterMesh, usedAt: performance.now() });
    state.requestedChunks.forEach((requestedKey, requestId) => { if (requestedKey === key) state.requestedChunks.delete(requestId); });
  }, []);

  const recenterOnHome = useCallback((state: MapScene) => {
    if (!state.terrain) return;
    const home = refs.current.cities.find((city) => city.id === refs.current.myCityId);
    if (!home) return;
    state.target.set(home.posX, mapHeight(state.terrain, home.posX, home.posY), home.posY);
    state.zoom = THREE.MathUtils.clamp(mapConfig?.cameraInitialZoom ?? 0.16, state.zoomMin, state.zoomMax);
    syncCamera(state); updateVisibleChunks(state);
  }, [mapConfig?.cameraInitialZoom, syncCamera, updateVisibleChunks]);

  useEffect(() => {
    const container = hostRef.current;
    if (!container || !mapConfig) return;
    let state: MapScene;
    let resizeObserver: ResizeObserver | null = null;
    const abort = new AbortController();
    setSceneReady(false); setSceneError(null);
    const compact = getIsMobileNow() || container.clientWidth < 760 || ((navigator as Navigator & { deviceMemory?: number }).deviceMemory ?? 8) <= 4;
    let renderer: THREE.WebGLRenderer;
    try {
      renderer = new THREE.WebGLRenderer({ antialias: !compact, alpha: false, powerPreference: "low-power", depth: true, stencil: false, preserveDrawingBuffer: false });
    } catch (error) {
      console.error("[WorldMap3D] WebGL no está disponible", error); setSceneError("Este navegador no pudo iniciar WebGL para mostrar el mapa 3D."); return;
    }
    const dpr = Math.min(window.devicePixelRatio || 1, compact ? 1 : 1.35);
    renderer.setPixelRatio(dpr); renderer.setSize(container.clientWidth || 1280, container.clientHeight || 720, false);
    renderer.outputColorSpace = THREE.SRGBColorSpace; renderer.toneMapping = THREE.ACESFilmicToneMapping; renderer.toneMappingExposure = 1.08;
    renderer.domElement.className = "absolute inset-0 block h-full w-full"; renderer.domElement.style.width = "100%"; renderer.domElement.style.height = "100%"; renderer.domElement.style.touchAction = "none"; renderer.domElement.setAttribute("aria-label", "Mapa estratégico 3D");
    container.appendChild(renderer.domElement);
    const scene = new THREE.Scene(); scene.background = new THREE.Color("#102d2e"); scene.fog = new THREE.FogExp2("#102d2e", 0);
    const ambientLight = new THREE.HemisphereLight(0xdcebd6, 0x3b392d, 1.7); scene.add(ambientLight);
    const sun = new THREE.DirectionalLight(0xffe4b6, 1.55); sun.position.set(-0.5, 1, 0.35).normalize(); sun.castShadow = false; scene.add(sun);
    const camera = new THREE.OrthographicCamera(-container.clientWidth / 2, container.clientWidth / 2, container.clientHeight / 2, -container.clientHeight / 2, 0.1, 500000);
    const groups = ["terrainRoot", "waterRoot", "decorationRoot", "roadRoot", "regionRoot", "markerRoot", "movementRoot", "poiRoot"] as const;
    const groupObjects = Object.fromEntries(groups.map((name) => [name, new THREE.Group()])) as Record<typeof groups[number], THREE.Group>;
    groups.forEach((name) => scene.add(groupObjects[name]));
    const time = { value: 0 }, sharedWater = waterMaterial(time);
    const terrainMaterial = makeTerrainMaterial();
    const labelLayer = document.createElement("div"); labelLayer.className = "absolute inset-0 overflow-hidden pointer-events-none"; labelLayer.style.zIndex = "2"; container.appendChild(labelLayer);
    const tooltip = document.createElement("div"); tooltip.style.cssText = "display:none;position:absolute;z-index:5;pointer-events:none;white-space:pre-line;padding:8px 10px;border:1px solid rgba(232,196,104,.45);border-radius:8px;background:rgba(10,20,18,.94);color:#eee4cc;font:12px/1.45 Georgia,serif;box-shadow:0 8px 30px rgba(0,0,0,.35)"; container.appendChild(tooltip);
    const brushGeometry = new THREE.RingGeometry(0.88, 1, 48); brushGeometry.rotateX(-Math.PI / 2);
    const brush = new THREE.Mesh(brushGeometry, new THREE.MeshBasicMaterial({ color: 0xffe08a, side: THREE.DoubleSide, transparent: true, opacity: 0.85, depthTest: false })); brush.visible = false; brush.renderOrder = 20; scene.add(brush);
    const worker = new Worker(new URL("./worldTerrainWorker.ts", import.meta.url), { type: "module" });
    state = {
      renderer, scene, camera, worker, ambientLight, sun, weather: null, ...groupObjects, chunks: new Map(), desiredChunks: new Set(), requestedChunks: new Map(), decorationChunks: new Map(), interactive: [],
      cities: new Map(), camps: new Map(), movementItems: [], campMixers: [], decorations: [], roads: [], regions: [], pois: [], width: mapConfig.width, height: mapConfig.height,
      zoom: mapConfig.cameraInitialZoom, target: new THREE.Vector3(0, 360, 0), zoomMin: mapConfig.cameraMinZoom, zoomMax: mapConfig.cameraMaxZoom,
      container, labelLayer, labels: new Map(), active, compact, waterMaterial: sharedWater, waterTime: time, terrainMaterial,
      pointers: new Map(), lastClick: null, lastDecorationUpdate: 0, lastLabelUpdate: 0, disposed: false,
      animationFrame: 0, lastFrame: 0, lastChunkUpdate: 0, serverClockOffsetMs: 0, hoveredMovement: null, tooltip, requestId: 0,
      editorMode, terrainMask, selectedTerrain, brushSize, showTerrainOverlay, terrainTool, brush, editorOverlay: new THREE.Group(), season: seasonState,
      decorationGeneration: 0, centeredCityId: null,
    };
    stateRef.current = state;
    scene.add(state.editorOverlay);
    const params = new URLSearchParams({ preset: terrainPreset }); if (worldId) params.set("worldId", worldId);
    const suffix = `?${params.toString()}`;
    worker.onmessage = (event: MessageEvent<WorkerEvent>) => {
      if (state.disposed) return;
      const data = event.data;
      if (data.type === "ready") {
        state.terrain = { cols: data.cols, rows: data.rows, width: data.width, height: data.height, heights: new Uint8Array(data.heights), cells: new Uint8Array(data.cells), riverFlow: new Uint8Array(data.riverFlow), lakeMask: new Uint8Array(data.lakeMask), moisture: new Uint8Array(data.moisture) };
        state.width = data.width; state.height = data.height;
        state.weather?.dispose();
        state.weather = new WorldWeatherEffects(scene, { compact, worldId: worldId ?? "default", seed: data.seed ?? mapConfig.terrainSeed ?? 1337, width: data.width, height: data.height });
        state.target.set(0, mapHeight(state.terrain, 0, 0), 0);
        const home = refs.current.cities.find((city) => city.id === refs.current.myCityId);
        if (home) { state.target.set(home.posX, mapHeight(state.terrain, home.posX, home.posY), home.posY); state.centeredCityId = home.id; }
        syncCamera(state); updateVisibleChunks(state); refreshEntities(state); syncCityMarkers(state); syncCampMarkers(state); syncEditorOverlay(state);
        void syncDecorations(state);
        setSceneReady(true);
      } else if (data.type === "chunk") {
        const key = state.requestedChunks.get(data.requestId); state.requestedChunks.delete(data.requestId);
        if (key && state.desiredChunks.has(key)) createChunkMesh(state, data);
      } else if (data.type === "error") {
        setSceneError(data.message);
      }
    };

    void fetch(`/api/world/terrain-3d${suffix}`, { signal: abort.signal }).then(async (response) => {
      if (!response.ok) throw new Error(`No se pudo descargar el terreno (${response.status})`);
      const serverDate = Date.parse(response.headers.get("date") ?? "");
      if (Number.isFinite(serverDate)) state.serverClockOffsetMs = serverDate - Date.now();
      const buffer = await response.arrayBuffer();
      if (abort.signal.aborted || state.disposed) return;
      worker.postMessage({ type: "init", buffer }, [buffer]);
    }).catch((error) => { if (!abort.signal.aborted) { console.error("[WorldMap3D] error cargando terreno", error); setSceneError(error instanceof Error ? error.message : "No se pudo cargar el terreno."); } });
    void Promise.all([
      fetch(`/api/world/regions${suffix}`, { signal: abort.signal }).then((r) => r.ok ? r.json() : Promise.reject(new Error("regions"))),
      fetch(`/api/world/region-map${suffix}`, { signal: abort.signal }).then((r) => r.ok ? r.json() : Promise.reject(new Error("region map"))),
      fetch(`/api/world/points-of-interest${suffix}`, { signal: abort.signal }).then((r) => r.ok ? r.json() : Promise.reject(new Error("POI"))),
      fetch(`/api/world/roads${suffix}`, { signal: abort.signal }).then((r) => r.ok ? r.json() : Promise.reject(new Error("roads"))),
    ]).then(([regionData, regionMapData, poiData, roadData]) => {
      if (state.disposed) return;
      state.regions = regionData.regions ?? []; state.regionMap = regionMapData.regionMap ?? regionMapData;
      state.pois = poiData.pois ?? []; state.decorations = poiData.decorations ?? []; state.roads = roadData.roads ?? [];
      if (state.terrain) { refreshEntities(state); void syncDecorations(state); }
    }).catch((error) => { if (!abort.signal.aborted) console.warn("[WorldMap3D] algunas capas del mapa no pudieron cargarse", error); });

    const updateSeason = () => {
      state.season = refs.current.seasonState;
      const season = state.season?.currentSeason;
      state.terrainMaterial.color.set(season === "WINTER" ? "#e5ebee" : season === "AUTUMN" ? "#f3dfc5" : season === "SUMMER" ? "#fff1d0" : season === "SPRING" ? "#e4f2db" : "#ffffff");
    };
    updateSeason();

    const resize = () => {
      if (state.disposed) return;
      renderer.setSize(container.clientWidth || 1, container.clientHeight || 1, false); syncCamera(state); updateVisibleChunks(state);
    };
    resizeObserver = new ResizeObserver(resize); resizeObserver.observe(container);

    const clampTarget = () => {
      const halfVisibleX = container.clientWidth / Math.max(0.001, state.zoom) * 0.54;
      const halfVisibleZ = container.clientHeight / Math.max(0.001, state.zoom) * 0.82;
      const minX = Math.min(0, -state.width / 2 + halfVisibleX), maxX = Math.max(0, state.width / 2 - halfVisibleX);
      const minZ = Math.min(0, -state.height / 2 + halfVisibleZ), maxZ = Math.max(0, state.height / 2 - halfVisibleZ);
      state.target.x = THREE.MathUtils.clamp(state.target.x, minX, maxX); state.target.z = THREE.MathUtils.clamp(state.target.z, minZ, maxZ);
    };
    const applyZoom = (zoom: number) => {
      state.zoom = THREE.MathUtils.clamp(zoom, state.zoomMin, state.zoomMax); clampTarget(); syncCamera(state); updateVisibleChunks(state);
    };
    const selectAt = (clientX: number, clientY: number) => {
      if (refs.current.editorMode) return;
      const rect = renderer.domElement.getBoundingClientRect();
      const pointer = new THREE.Vector2(((clientX - rect.left) / rect.width) * 2 - 1, -((clientY - rect.top) / rect.height) * 2 + 1);
      const ray = new THREE.Raycaster(); ray.setFromCamera(pointer, camera);
      const hit = ray.intersectObjects(state.interactive, false)[0]?.object;
      if (!hit) return;
      if (hit.userData.movementId) { state.hoveredMovement = hit.userData.movementId; return; }
      const worldX = hit.parent?.userData.worldX as number, worldZ = hit.parent?.userData.worldZ as number;
      const screen = projectPoint(state, worldX, mapHeight(state.terrain!, worldX, worldZ), worldZ);
      if (hit.userData.kind === "city") {
        const id = hit.userData.id as string;
        refs.current.onSelectCityId?.(id, { x: screen.x, y: screen.y });
        const now = Date.now();
        if (id === refs.current.myCityId && state.lastClick?.id === id && now - state.lastClick.time < 350) refs.current.onDoubleClickMyCity?.();
        state.lastClick = { id, time: now };
      } else if (hit.userData.kind === "camp") {
        refs.current.onSelectCamp?.(hit.userData.camp as BarbarianCamp, { x: screen.x, y: screen.y });
      }
    };
    const editTerrainAt = (point: THREE.Vector3, continuous: boolean) => {
      const mask = refs.current.terrainMask, selected = refs.current.selectedTerrain;
      if (!mask) return;
      const col = THREE.MathUtils.clamp(Math.floor((point.x / state.width + 0.5) * mask.columns), 0, mask.columns - 1);
      const row = THREE.MathUtils.clamp(Math.floor((point.z / state.height + 0.5) * mask.rows), 0, mask.rows - 1);
      if (refs.current.terrainTool === "picker") { refs.current.onPickTerrain?.(mask.cells[row * mask.columns + col] ?? "PLAINS"); return; }
      if (!selected) return;
      if (refs.current.terrainTool === "fill" && !continuous) {
        const next = [...mask.cells], start = row * mask.columns + col, target = next[start]; if (target === selected) return;
        const stack = [start], seen = new Set<number>();
        while (stack.length) {
          const index = stack.pop()!; if (seen.has(index) || next[index] !== target) continue; seen.add(index); next[index] = selected;
          const y = Math.floor(index / mask.columns), x = index % mask.columns;
          if (x > 0) stack.push(index - 1); if (x + 1 < mask.columns) stack.push(index + 1);
          if (y > 0) stack.push(index - mask.columns); if (y + 1 < mask.rows) stack.push(index + mask.columns);
        }
        refs.current.onTerrainChange?.({ ...mask, cells: next }); return;
      }
      if (refs.current.terrainTool !== "brush") return;
      const next = [...mask.cells], radius = Math.max(0, refs.current.brushSize - 1);
      for (let dy = -radius; dy <= radius; dy++) for (let dx = -radius; dx <= radius; dx++) {
        const cx = col + dx, cy = row + dy; if (cx >= 0 && cy >= 0 && cx < mask.columns && cy < mask.rows) next[cy * mask.columns + cx] = selected;
      }
      refs.current.onTerrainChange?.({ ...mask, cells: next });
    };
    const pointerDown = (event: PointerEvent) => {
      if (event.button !== 0 && event.button !== 2 && event.pointerType !== "touch") return;
      renderer.domElement.setPointerCapture?.(event.pointerId); state.pointers.set(event.pointerId, { x: event.clientX, y: event.clientY });
      if (state.pointers.size === 2) {
        const pts = [...state.pointers.values()]; state.pinch = { distance: Math.hypot(pts[0].x - pts[1].x, pts[0].y - pts[1].y), zoom: state.zoom, midX: (pts[0].x + pts[1].x) / 2, midY: (pts[0].y + pts[1].y) / 2 }; state.drag = undefined; return;
      }
      const ground = groundPoint(state, event.clientX, event.clientY, state.target.y);
      if (!ground) return;
      state.drag = { id: event.pointerId, x: event.clientX, y: event.clientY, ground, moved: false, button: event.button };
      if (refs.current.editorMode && event.button === 0) {
        const cursor = terrainPoint(state, event.clientX, event.clientY);
        if (cursor) editTerrainAt(cursor, false);
      }
    };
    const pointerMove = (event: PointerEvent) => {
      const previous = state.pointers.get(event.pointerId);
      if (previous) state.pointers.set(event.pointerId, { x: event.clientX, y: event.clientY });
      if (state.pointers.size >= 2 && state.pinch) {
        const pts = [...state.pointers.values()], distance = Math.hypot(pts[0].x - pts[1].x, pts[0].y - pts[1].y);
        applyZoom(state.pinch.zoom * distance / Math.max(1, state.pinch.distance));
        state.pinch.midX = (pts[0].x + pts[1].x) / 2; state.pinch.midY = (pts[0].y + pts[1].y) / 2; return;
      }
      if (state.drag?.id === event.pointerId && previous) {
        const dx = event.clientX - state.drag.x, dy = event.clientY - state.drag.y;
        if (Math.hypot(dx, dy) > 5) state.drag.moved = true;
        const shouldPan = state.drag.moved && (!refs.current.editorMode || state.drag.button === 2);
        if (shouldPan) {
          const nextGround = groundPoint(state, event.clientX, event.clientY, state.target.y);
          if (nextGround) { state.target.x += state.drag.ground.x - nextGround.x; state.target.z += state.drag.ground.z - nextGround.z; state.drag.ground.copy(nextGround); clampTarget(); syncCamera(state); updateVisibleChunks(state); }
        }
        if (refs.current.editorMode && state.drag.button === 0) {
          const point = terrainPoint(state, event.clientX, event.clientY);
          if (point && state.drag.moved && refs.current.terrainTool === "brush") editTerrainAt(point, true);
        }
      }
      if (!state.drag?.moved && state.pointers.size <= 1) {
        const rect = container.getBoundingClientRect(), pointer = new THREE.Vector2(((event.clientX - rect.left) / rect.width) * 2 - 1, -((event.clientY - rect.top) / rect.height) * 2 + 1);
        const ray = new THREE.Raycaster(); ray.setFromCamera(pointer, camera); const hit = ray.intersectObjects(state.interactive, false)[0]?.object;
        const movement = hit?.userData.movement as MovementWithRelation | undefined;
        if (movement) {
          state.hoveredMovement = movement.id; const endTime = movement.status === "RETURNING" && movement.returnsAt ? movement.returnsAt : movement.arrivesAt;
          const seconds = Math.max(0, Math.floor((new Date(endTime).getTime() - Date.now()) / 1000));
          const typeLabel = movement.type.startsWith("BARBARIAN") ? movement.type.replaceAll("_", " ") : movement.type === "TRADE" ? refs.current.t("play.map.march.trade") : refs.current.t("play.map.march.attack");
          const terrainLine = movement.terrainTimeMultiplier != null
            ? `\nTerreno: ${movement.terrainTimeMultiplier > 1 ? "+" : ""}${Math.round((movement.terrainTimeMultiplier - 1) * 100)}% tiempo · ${movement.terrainVersion ?? "V3"}`
            : "";
          tooltip.textContent = `${movement.playerName ?? movement.from.name} → ${movement.to.name}\n${typeLabel} · ${Math.floor(seconds / 60)}m ${seconds % 60}s${terrainLine}`;
          tooltip.style.display = "block"; tooltip.style.left = `${event.clientX - rect.left + 14}px`; tooltip.style.top = `${event.clientY - rect.top + 14}px`;
          renderer.domElement.style.cursor = "help";
        } else { state.hoveredMovement = null; tooltip.style.display = "none"; renderer.domElement.style.cursor = state.drag?.moved ? "grabbing" : "grab"; }
      }
      if (refs.current.editorMode) {
        const point = terrainPoint(state, event.clientX, event.clientY);
        if (point && state.terrain) {
          const mask = refs.current.terrainMask, size = mask ? state.width / mask.columns * Math.max(1, refs.current.brushSize) : 300;
          state.brush.visible = !!mask; state.brush.position.set(point.x, mapHeight(state.terrain, point.x, point.z) + 20, point.z); state.brush.scale.set(size, size, 1);
          const hex = refs.current.selectedTerrain ? TERRAIN_COLOR_HEX[refs.current.selectedTerrain] : "#ffe08a"; (state.brush.material as THREE.MeshBasicMaterial).color.set(hex);
        }
      }
    };
    const pointerUp = (event: PointerEvent) => {
      const drag = state.drag; state.pointers.delete(event.pointerId);
      if (state.pointers.size < 2) state.pinch = undefined;
      if (drag?.id === event.pointerId && !drag.moved && !refs.current.editorMode) selectAt(event.clientX, event.clientY);
      if (drag?.id === event.pointerId) state.drag = undefined;
    };
    const wheel = (event: WheelEvent) => { event.preventDefault(); applyZoom(state.zoom * Math.exp(-event.deltaY * 0.0012)); };
    const contextMenu = (event: MouseEvent) => event.preventDefault();
    const contextLost = (event: Event) => { event.preventDefault(); setSceneError("Se perdió el contexto gráfico. Recargá la página para volver a cargar el mapa."); };
    const canvas = renderer.domElement;
    canvas.addEventListener("pointerdown", pointerDown); canvas.addEventListener("pointermove", pointerMove); canvas.addEventListener("pointerup", pointerUp); canvas.addEventListener("pointercancel", pointerUp); canvas.addEventListener("wheel", wheel, { passive: false }); canvas.addEventListener("contextmenu", contextMenu); canvas.addEventListener("webglcontextlost", contextLost);

    const loop = (now: number) => {
      if (state.disposed) return;
      state.animationFrame = requestAnimationFrame(loop);
      if (!refs.current.active || document.hidden) return;
      const frameInterval = compact ? 1000 / 30 : 1000 / 45;
      if (now - state.lastFrame < frameInterval) return;
      const delta = Math.min(0.06, (now - (state.lastFrame || now)) / 1000); state.lastFrame = now;
      state.waterTime.value += delta;
      for (const item of state.movementItems) {
        const movement = item.movement;
        const returning = movement.status === "RETURNING" && !!movement.returnsAt;
        const start = new Date(returning ? movement.resolvedAt ?? movement.arrivesAt : movement.startedAt).getTime();
        const end = new Date(returning ? movement.returnsAt! : movement.arrivesAt).getTime();
        const progress = end > start ? THREE.MathUtils.clamp((Date.now() - start) / (end - start), 0, 1) : 1;
        const point = item.curve.getPoint(progress); const tangent = item.curve.getTangent(progress);
        item.icon.position.copy(point);
        item.icon.visible = !item.humanoid || state.zoom >= 0.055;
        if (item.humanoid) item.icon.rotation.y = Math.atan2(tangent.x, tangent.z);
        else item.icon.quaternion.setFromUnitVectors(new THREE.Vector3(0, 1, 0), tangent.normalize());
        item.hit.position.copy(point); item.hit.position.y += item.humanoid ? 58 : 0;
        if (item.humanoid) item.hit.scale.setScalar(72 / Math.max(0.02, state.zoom));
        if (item.humanoid && state.zoom >= 0.055 && !item.icon.userData.assetRequested) {
          item.icon.userData.assetRequested = true;
          attachAnimatedMapAsset(item.icon as THREE.Group, item.icon.userData.assetPath, 116, item.icon.userData.assetName, "Walking_A", (mixer) => item.mixers.push(mixer), [0, 0, 0], item.icon.userData.animationPhase);
        }
        if (state.zoom >= 0.055) item.mixers.forEach((mixer) => mixer.update(delta));
      }
      if (state.zoom >= 0.055) state.campMixers.forEach((mixer) => mixer.update(delta));
      updateLabels(state); updateVisibleChunks(state);
      if (state.season !== refs.current.seasonState) state.season = refs.current.seasonState;
      if (state.terrain && state.weather) {
        const weatherNow = Date.now() + state.serverClockOffsetMs;
        const climate = state.weather.update({
          terrain: state.terrain, centerX: state.target.x, centerY: state.target.y, centerZ: state.target.z,
          zoom: state.zoom, viewportWidth: container.clientWidth, viewportHeight: container.clientHeight,
          season: refs.current.seasonState?.currentSeason, now: weatherNow, delta,
          override: weatherRef.current.override ? { ...weatherRef.current.override, intensity: weatherRef.current.intensity } : undefined,
          flashesEnabled: weatherRef.current.flashesEnabled,
        });
        if (weatherRef.current.debugOpen && weatherNow - weatherStatusUpdatedAt.current >= 1_000) {
          weatherStatusUpdatedAt.current = weatherNow;
          setWeatherStatus(climate);
        }
        const season = refs.current.seasonState?.currentSeason;
        const seasonalTint = season === "WINTER" ? "#e5ebee" : season === "AUTUMN" ? "#f3dfc5" : season === "SUMMER" ? "#fff1d0" : season === "SPRING" ? "#e4f2db" : "#ffffff";
        state.terrainMaterial.color.set(seasonalTint).lerp(WEATHER_TERRAIN_TINT, climate.cloudCover * 0.14 + climate.fogIntensity * 0.22);
        state.terrainMaterial.roughness = THREE.MathUtils.lerp(0.96, 0.74, climate.rainIntensity);
        state.waterMaterial.roughness = THREE.MathUtils.lerp(0.24, 0.12, climate.rainIntensity);
        state.sun.intensity = 1.55 * (1 - climate.cloudCover * 0.3) + climate.lightning * 2.5;
        state.ambientLight.intensity = 1.7 * (1 - climate.cloudCover * 0.17);
        if (scene.fog instanceof THREE.FogExp2) {
          scene.fog.density = climate.fogIntensity * 0.000006;
          scene.fog.color.set(climate.fogIntensity > 0.05 ? "#87999a" : "#102d2e");
        }
      }
      renderer.render(scene, camera);
    };
    state.animationFrame = requestAnimationFrame(loop);

    return () => {
      abort.abort(); resizeObserver?.disconnect(); state.disposed = true; cancelAnimationFrame(state.animationFrame); worker.terminate();
      canvas.removeEventListener("pointerdown", pointerDown); canvas.removeEventListener("pointermove", pointerMove); canvas.removeEventListener("pointerup", pointerUp); canvas.removeEventListener("pointercancel", pointerUp); canvas.removeEventListener("wheel", wheel); canvas.removeEventListener("contextmenu", contextMenu); canvas.removeEventListener("webglcontextlost", contextLost);
      state.chunks.forEach((entry) => { entry.terrain.geometry.dispose(); if (entry.water) { entry.water.geometry.dispose(); (entry.water as any).dispose?.(); } }); state.chunks.clear();
      state.weather?.dispose();
      [state.terrainRoot, state.waterRoot, state.decorationRoot, state.roadRoot, state.regionRoot, state.markerRoot, state.movementRoot, state.poiRoot, state.editorOverlay].forEach(disposeGroup);
      state.terrainMaterial.dispose(); state.waterMaterial.dispose(); brushGeometry.dispose(); (brush.material as THREE.Material).dispose();
      labelLayer.remove(); tooltip.remove(); renderer.dispose(); renderer.forceContextLoss(); canvas.remove();
      if (stateRef.current === state) stateRef.current = null;
    };
  }, [mapConfig?.width, mapConfig?.height, mapConfig?.cameraMinZoom, mapConfig?.cameraMaxZoom, mapConfig?.cameraInitialZoom, mapConfig?.terrainSeed, mapConfig?.terrainVersion, terrainPreset, worldId, syncCamera, updateVisibleChunks, refreshEntities, syncCityMarkers, syncCampMarkers, syncEditorOverlay, syncDecorations, createChunkMesh]);

  useEffect(() => {
    const state = stateRef.current; if (!state) return;
    state.active = active;
  }, [active]);

  useEffect(() => {
    const state = stateRef.current; if (!state?.terrain) return;
    syncCityMarkers(state); syncCampMarkers(state); syncMovementRoutes(state);
    if (state.centeredCityId !== myCityId) {
      const home = cities.find((city) => city.id === myCityId);
      if (home) {
        state.centeredCityId = home.id; state.target.set(home.posX, mapHeight(state.terrain, home.posX, home.posY), home.posY);
        state.zoom = THREE.MathUtils.clamp(mapConfig?.cameraInitialZoom ?? 0.16, state.zoomMin, state.zoomMax); syncCamera(state); updateVisibleChunks(state);
      }
    }
  }, [cities, barbarianCamps, movements, myCityId, mapConfig?.cameraInitialZoom, syncCityMarkers, syncCampMarkers, syncMovementRoutes, syncCamera, updateVisibleChunks]);

  useEffect(() => {
    const state = stateRef.current; if (!state?.terrain) return;
    state.editorMode = editorMode; state.terrainMask = terrainMask; state.selectedTerrain = selectedTerrain;
    state.brushSize = brushSize; state.showTerrainOverlay = showTerrainOverlay; state.terrainTool = terrainTool;
    syncEditorOverlay(state); state.brush.visible = editorMode;
  }, [editorMode, terrainMask, selectedTerrain, brushSize, showTerrainOverlay, terrainTool, syncEditorOverlay]);

  const zoom = (factor: number) => {
    const state = stateRef.current; if (!state) return;
    state.zoom = THREE.MathUtils.clamp(state.zoom * factor, state.zoomMin, state.zoomMax);
    syncCamera(state); updateVisibleChunks(state);
  };

  const centerOnCity = () => {
    const state = stateRef.current; if (!state?.terrain) return;
    const home = refs.current.cities.find((city) => city.id === refs.current.myCityId); if (!home) return;
    state.centeredCityId = home.id; state.target.set(home.posX, mapHeight(state.terrain, home.posX, home.posY), home.posY);
    state.zoom = THREE.MathUtils.clamp(mapConfig?.cameraInitialZoom ?? 0.16, state.zoomMin, state.zoomMax);
    syncCamera(state); updateVisibleChunks(state);
  };

  return (
    <div ref={hostRef} className="relative h-full w-full overflow-hidden select-none" style={{ touchAction: "none", background: "#102d2e" }}>
      {(!mapConfig || !sceneReady) && !sceneError && (
        <div className="absolute inset-0 z-20 flex flex-col items-center justify-center gap-3 bg-[#102d2e]/90">
          <div className="h-9 w-9 animate-spin rounded-full border-2 border-amber-400/25 border-t-amber-300" />
          <p className="text-xs tracking-wide text-amber-50/70">Preparando relieve 3D y regiones…</p>
        </div>
      )}
      {sceneError && (
        <div className="absolute inset-0 z-30 flex items-center justify-center bg-[#102d2e]/90 p-6">
          <div className="max-w-md rounded-2xl border border-red-300/25 bg-[#111a18] p-5 text-center shadow-2xl">
            <p className="font-serif text-lg text-red-200">No se pudo cargar el mapa 3D</p>
            <p className="mt-2 text-sm text-stone-300">{sceneError}</p>
            <button type="button" onClick={() => window.location.reload()} className="mt-4 rounded-lg border border-amber-300/35 px-4 py-2 text-sm text-amber-100 hover:bg-amber-200/10">Recargar mapa</button>
          </div>
        </div>
      )}
      <div className="world-map-controls z-10 flex items-center gap-1.5">
        <button type="button" onClick={() => zoom(1.25)} className="world-map-control-button" aria-label="Acercar mapa">+</button>
        <button type="button" onClick={() => zoom(0.8)} className="world-map-control-button" aria-label="Alejar mapa">−</button>
        <button type="button" onClick={centerOnCity} className="world-map-control-button" aria-label="Centrar mi ciudad">⌖</button>
        {process.env.NODE_ENV !== "production" && <button type="button" onClick={() => setWeatherDebugOpen((open) => !open)} className="world-map-control-button" aria-label="Depurador de clima" title="Depurador de clima">☁</button>}
      </div>
      {process.env.NODE_ENV !== "production" && weatherDebugOpen && (
        <section className="absolute right-3 top-16 z-30 w-64 rounded-xl border border-amber-200/20 bg-[#091312]/95 p-3 text-xs text-stone-100 shadow-xl backdrop-blur" aria-label="Depurador de clima del mundo">
          <header className="mb-2 flex items-center justify-between">
            <h2 className="font-serif text-sm text-amber-100">Clima del mundo</h2>
            <span className="text-[9px] uppercase tracking-wider text-emerald-300">Dev</span>
          </header>
          <label className="mb-2 block text-[10px] text-stone-300">Estado regional
            <select
              value={weatherOverride?.type ?? "AUTO"}
              onChange={(event) => {
                const value = event.target.value as WorldWeatherType | "AUTO";
                setWeatherOverride(value === "AUTO" ? null : { type: value, intensity: weatherIntensity });
              }}
              className="mt-1 w-full rounded-md border border-white/15 bg-[#172321] px-2 py-1.5 text-xs text-white outline-none focus:border-amber-300/70"
            >
              <option value="AUTO">Automático por terreno y estación</option>
              <option value="CLEAR">Despejado</option>
              <option value="CLOUDY">Nublado</option>
              <option value="RAIN">Lluvia</option>
              <option value="STORM">Tormenta</option>
              <option value="SNOW">Nieve</option>
              <option value="FOG">Niebla</option>
              <option value="SANDSTORM">Tormenta de arena</option>
            </select>
          </label>
          <label className="mb-2 block text-[10px] text-stone-300">Intensidad · {Math.round(weatherIntensity * 100)}%
            <input className="mt-1 block w-full accent-amber-300" type="range" min="0" max="1" step="0.05" value={weatherIntensity} onChange={(event) => setWeatherIntensity(Number(event.target.value))} />
          </label>
          <label className="flex items-center gap-2 text-[10px] text-stone-300">
            <input type="checkbox" checked={weatherFlashesEnabled} onChange={(event) => setWeatherFlashesEnabled(event.target.checked)} />
            Relámpagos
          </label>
          <p className="mt-2 border-t border-white/10 pt-2 text-[9px] leading-relaxed text-stone-400">Automático: misma semilla, región, estación y ventana de 15 minutos para todos. El clima es visual y no modifica marchas ni combate.</p>
          <p className="mt-1 text-[10px] text-emerald-200">{weatherStatus ? `${weatherStatus.type} · viento ${Math.round(Math.hypot(weatherStatus.windX, weatherStatus.windZ) * 120)} u/s` : "Calculando clima regional…"}</p>
        </section>
      )}
      {!editorMode && (
        <div className="world-map-legend absolute left-3 z-10 flex flex-col gap-1 rounded-xl px-2.5 py-2 pointer-events-none">
          {([ ["#e8c468", t("play.map.legend.own")], ["#49f0c5", t("play.map.legend.ally")], ["#6fc8ff", t("play.map.legend.peace")], ["#d75f43", t("play.map.legend.hostile")] ] as [string, string][]).map(([color, label]) => (
            <div key={label} className="flex items-center gap-1.5"><div className="h-2 w-2 shrink-0 rounded-full" style={{ backgroundColor: color }} /><span className="text-[9px] leading-none text-white/65">{label}</span></div>
          ))}
          <div className="mt-0.5 flex flex-col gap-1 border-t border-white/10 pt-1">
            {([["▲", "#d75f43", t("play.map.legend.attack")], ["◆", "#ffe066", t("play.map.legend.trade")], ["●", "#c8a060", t("play.map.legend.barbMove")]] as [string, string, string][]).map(([shape, color, label]) => (
              <div key={label} className="flex items-center gap-1.5"><span className="w-2 shrink-0 text-center text-[9px] leading-none" style={{ color }}>{shape}</span><span className="text-[9px] leading-none text-white/65">{label}</span></div>
            ))}
          </div>
        </div>
      )}
      <div className="pointer-events-none absolute bottom-3 right-3 z-10 rounded-lg border border-white/10 bg-[#091312]/75 px-2.5 py-1.5 text-[10px] text-white/60">
        Arrastrá para recorrer · rueda o pellizco para acercar
      </div>
    </div>
  );
}
