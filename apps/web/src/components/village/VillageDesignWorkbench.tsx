"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { ArrowLeft, Box, Building2, Clock, Download, Lamp, List, Maximize2, Moon, Mountain, Move, Redo2, RotateCcw, RotateCw, Route, Save, Search, Send, Shield, SlidersHorizontal, Sun, Trash2, TreePine, Undo2, Upload } from "lucide-react";
import { STARTER_BUILDING_LAYOUT, type BuildingType } from "@etheria/shared";
import type { RaceId } from "@/config/raceConfig";
import { useCity, useSaveVillageLayout, useVillageLayout } from "@/hooks/useCity";
import { BUILDING_NAMES } from "@/lib/constants";
import { adminHeaders, getAdminSecret, setAdminSecret } from "@/lib/adminClient";
import { getCityId } from "@/lib/guestAuth";
import {
  getDefaultVillageAnchor,
  getVillageTerrainHeightOffset,
  getVillageVisualTier,
  getVillageTileKey,
  normalizeVillageLayout,
  resolveVillageRenderableBuildings,
  VILLAGE_LAYOUT_WORLD_DEPTH,
  VILLAGE_LAYOUT_WORLD_WIDTH,
  VILLAGE_TERRAIN_MATERIALS,
  VILLAGE_TERRAIN_RESOLUTION,
  type VillageTerrainMaterial,
  type VillageDecorationAsset,
  type VillageLayoutAnchor,
  type VillageLayoutData,
  type VillageLayoutInteriorLight,
  type VillageLayoutModelSelection,
} from "@/lib/villageLayout";
import { useI18n } from "@/i18n";
import { useGameStore } from "@/stores/gameStore";
import { VillageThreeScene } from "./VillageThreeScene";
import { generateVillageRoadNetwork, villageNavigationRadius } from "./villageRoadNetwork";
import type { Asset, AssetCategory } from "./ThreeAssetGallery";

type Panel = "buildings" | "roads" | "decorations" | "terrain" | "perimeter";
type TerrainMode = "raise" | "lower" | "smooth" | "flatten" | "paint";
type BuildingDraft = {
  id: string;
  type: BuildingType;
  level: number;
  positionX: number;
  positionY: number;
  displayName: string;
  createdAt?: string;
  upgradedAt?: string;
  cityId?: string;
};
type VillagePrefabRecord = {
  id: string;
  name: string;
  objects: Array<{ id: string; asset: VillageDecorationAsset; x: number; z: number; scale: number; rotation: number }>;
};

const VILLAGE_WORLD_WIDTH = 52 * 0.82;
const VILLAGE_WORLD_DEPTH = VILLAGE_WORLD_WIDTH * (941 / 1672) * 0.76 / Math.cos(0.78);

const DRAFT_KEY = "etheria_village_design_draft_v1";
const DECORATION_ASSETS: VillageDecorationAsset[] = ["barrel", "crate", "cart", "well", "house", "garden", "tree", "bush"];
const NIGHT_LAMP_OFFSETS = [{ x: -5.4, z: -3.1 }, { x: 5.4, z: -3.1 }, { x: -5.4, z: 3.1 }, { x: 5.4, z: 3.1 }] as const;
const DECORATION_LABELS: Record<VillageDecorationAsset, string> = {
  barrel: "Barril", crate: "Cajón", cart: "Carro", well: "Pozo", house: "Casa", garden: "Jardín", tree: "Árbol", bush: "Arbusto",
};
const RACE_LABELS: Record<RaceId, string> = { HUMAN: "Humanos", ELF: "Elfos", ORC: "Orcos · amarillo", DWARF: "Enanos" };
const EDITOR_PANEL_ICONS = { buildings: Building2, roads: Route, decorations: TreePine, terrain: Mountain, perimeter: Shield };
const TRANSFORM_ICONS = { translate: Move, rotate: RotateCw, scale: Maximize2 };
function raceLabel(race: RaceId) { return RACE_LABELS[race]; }

const BUILDING_ASSET_SEARCH_GROUPS = [
  ["ayuntamiento", "casa consistorial", "town hall", "castle", "keep"],
  ["cuartel", "barracks", "barrack", "military tent"],
  ["granja", "farm", "farmhouse", "field"],
  ["mina de oro", "gold mine", "goldmine"],
  ["mina", "mine", "mining"],
  ["aserradero", "lumber mill", "sawmill", "wood mill"],
  ["establo", "stable", "stables"],
  ["mercado", "market", "marketplace", "trading post"],
  ["biblioteca", "library", "academy", "school"],
  ["almacen", "warehouse", "storehouse", "storage"],
  ["torre", "tower", "watchtower", "guard tower"],
  ["iglesia", "church", "chapel", "temple"],
  ["alianzas", "alliance center", "guild hall"],
];

function normalizeAssetSearch(value: string) {
  return value.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLocaleLowerCase().replace(/[^\p{L}\p{N}]+/gu, " ").trim();
}

function getAssetSearchTerms(query: string) {
  const normalizedQuery = normalizeAssetSearch(query);
  if (!normalizedQuery) return [];
  const terms = new Set([normalizedQuery]);
  for (const group of BUILDING_ASSET_SEARCH_GROUPS) {
    const normalizedGroup = group.map(normalizeAssetSearch);
    if (normalizedGroup.some((alias) => normalizedQuery.includes(alias) || alias.includes(normalizedQuery))) {
      normalizedGroup.forEach((alias) => terms.add(alias));
    }
  }
  return [...terms];
}

function defaultNightLampPoint(id: string, layout: VillageLayoutData, buildings: BuildingDraft[]) {
  const index = Number(id.replace("night-lamp-", ""));
  const offset = NIGHT_LAMP_OFFSETS[index] ?? NIGHT_LAMP_OFFSETS[0];
  const hall = buildings.find((building) => building.type === "TOWN_HALL");
  const anchor = hall
    ? layout.anchors[getVillageTileKey(hall.positionX, hall.positionY)] ?? getDefaultVillageAnchor(layout, hall.positionX, hall.positionY, hall.type)
    : { x: 0.5, y: 0.5 };
  const worldWidth = 52 * 0.82;
  const worldDepth = worldWidth * (941 / 1672) * 0.76 / Math.cos(0.78);
  const x = (anchor.x - 0.5) * worldWidth + offset.x;
  const z = (anchor.y - 0.5) * worldDepth + offset.z;
  return {
    x: Math.min(1, Math.max(0, x / worldWidth + 0.5)),
    z: Math.min(1, Math.max(0, z / worldDepth + 0.5)),
  };
}

function cloneLayout(layout: VillageLayoutData) {
  return structuredClone(layout);
}

function applyTerrainBrush(layout: VillageLayoutData, point: { x: number; z: number }, mode: TerrainMode, radius: number, strength: number, material: VillageTerrainMaterial) {
  const terrain = layout.terrain!;
  const resolution = VILLAGE_TERRAIN_RESOLUTION;
  const heights = [...terrain.heights];
  const materials = [...terrain.materials];
  const worldWidth = 52 * 0.82;
  const worldDepth = worldWidth * (941 / 1672) * 0.76 / Math.cos(0.78);
  const targetIndex = Math.round(point.z * (resolution - 1)) * resolution + Math.round(point.x * (resolution - 1));
  const flatHeight = heights[targetIndex] ?? 0;
  const materialIndex = VILLAGE_TERRAIN_MATERIALS.indexOf(material);
  const heightAt = (x: number, z: number) => heights[Math.min(resolution - 1, Math.max(0, z)) * resolution + Math.min(resolution - 1, Math.max(0, x))] ?? 0;
  for (let row = 0; row < resolution; row++) {
    for (let column = 0; column < resolution; column++) {
      const nx = column / (resolution - 1);
      const nz = row / (resolution - 1);
      const distance = Math.hypot((nx - point.x) * worldWidth, (nz - point.z) * worldDepth);
      if (distance > radius) continue;
      const falloff = Math.pow(1 - distance / radius, 2) * (3 - 2 * (1 - distance / radius));
      const index = row * resolution + column;
      if (mode === "paint") materials[index] = materialIndex;
      else if (mode === "raise" || mode === "lower") heights[index] = Math.min(2.5, Math.max(-2.5, (heights[index] ?? 0) + (mode === "raise" ? 1 : -1) * strength * falloff));
      else if (mode === "flatten") heights[index] = (heights[index] ?? 0) + (flatHeight - (heights[index] ?? 0)) * falloff;
      else {
        const average = (heightAt(column - 1, row) + heightAt(column + 1, row) + heightAt(column, row - 1) + heightAt(column, row + 1)) / 4;
        heights[index] = (heights[index] ?? 0) + (average - (heights[index] ?? 0)) * falloff * Math.min(1, strength * 3);
      }
    }
  }
  return { ...layout, terrain: { resolution, heights, materials } };
}

function seededRandom(seed: number) {
  let state = seed >>> 0;
  return () => {
    state = (state + 0x6d2b79f5) | 0;
    let value = state;
    value = Math.imul(value ^ (value >>> 15), value | 1);
    value ^= value + Math.imul(value ^ (value >>> 7), value | 61);
    return ((value ^ (value >>> 14)) >>> 0) / 0x1_0000_0000;
  };
}

function makeDecorationCluster(point: { x: number; z: number }, asset: VillageDecorationAsset, count: number, radius: number, seed: number) {
  const random = seededRandom(seed);
  const worldWidth = 52 * 0.82;
  const worldDepth = worldWidth * (941 / 1672) * 0.76 / Math.cos(0.78);
  return Array.from({ length: count }, (_, index) => {
    const angle = random() * Math.PI * 2;
    const distance = count > 1 ? Math.sqrt(random()) * radius : 0;
    return {
      id: `decoration-${seed}-${index}-${Math.floor(random() * 1e8)}`,
      asset,
      x: Math.min(0.98, Math.max(0.02, point.x + Math.cos(angle) * distance / worldWidth)),
      z: Math.min(0.98, Math.max(0.02, point.z + Math.sin(angle) * distance / worldDepth)),
      scale: count > 1 ? 0.72 + random() * 0.45 : 1,
      rotation: random() * Math.PI * 2,
    };
  });
}

function generateBaseComposition(layout: VillageLayoutData, buildings: BuildingDraft[], preset: "compact" | "wide", seed: number) {
  const hall = buildings.find((building) => building.type === "TOWN_HALL");
  if (!hall) return layout;
  const hallKey = getVillageTileKey(hall.positionX, hall.positionY);
  const center = layout.anchors[hallKey] ?? getDefaultVillageAnchor(layout, hall.positionX, hall.positionY, hall.type);
  const buildingByType = new Map(buildings.map((building) => [building.type, building]));
  const sharedSlots = STARTER_BUILDING_LAYOUT.filter((slot) => slot.type !== "TOWN_HALL").map((slot) => ({
    building: buildingByType.get(slot.type), type: slot.type, x: slot.x, y: slot.y,
  }));
  const sharedTypes = new Set(STARTER_BUILDING_LAYOUT.map((slot) => slot.type));
  const extraSlots = buildings.filter((building) => building.id !== hall.id && !sharedTypes.has(building.type))
    .sort((a, b) => a.type.localeCompare(b.type))
    .map((building) => ({ building, type: building.type, x: building.positionX, y: building.positionY }));
  const ordered = [...sharedSlots, ...extraSlots];
  const radiusX = preset === "compact" ? 0.19 : 0.28;
  const radiusZ = preset === "compact" ? 0.25 : 0.34;
  const anchors = { ...layout.anchors, [hallKey]: center };
  ordered.forEach((slot, index) => {
    const ring = Math.floor(index / 8);
    const count = Math.min(8, ordered.length - ring * 8);
    const angle = -Math.PI / 2 + ((index % 8) / Math.max(1, count)) * Math.PI * 2 + ring * 0.19;
    const key = getVillageTileKey(slot.building?.positionX ?? slot.x, slot.building?.positionY ?? slot.y);
    anchors[key] = {
      ...(layout.anchors[key] ?? {}),
      x: Math.min(0.9, Math.max(0.1, center.x + Math.cos(angle) * radiusX * (1 + ring * 0.42))),
      y: Math.min(0.88, Math.max(0.12, center.y + Math.sin(angle) * radiusZ * (1 + ring * 0.42))),
    };
  });
  const random = seededRandom(seed + (preset === "compact" ? 11 : 23));
  const decorAssets: VillageDecorationAsset[] = ["garden", "well", "cart", "barrel", "crate", "bush"];
  const decorations = layout.decorations.filter((decoration) => !decoration.id.startsWith("generated-base-") || decoration.locked);
  const lockedDecorationIds = new Set(decorations.filter((item) => item.locked).map((item) => item.id));
  for (let index = 0; index < 14; index++) {
    const id = `generated-base-${preset}-${index}`;
    if (lockedDecorationIds.has(id)) continue;
    const angle = random() * Math.PI * 2;
    const radius = 0.36 + random() * 0.1;
    decorations.push({
      id,
      asset: decorAssets[Math.floor(random() * decorAssets.length)],
      x: Math.min(0.94, Math.max(0.06, center.x + Math.cos(angle) * radius)),
      z: Math.min(0.94, Math.max(0.06, center.y + Math.sin(angle) * radius * 0.72)),
      scale: 0.72 + random() * 0.25,
      rotation: random() * Math.PI * 2,
    });
  }
  const buildingNodes = [
    { building: hall, id: "shared-TOWN_HALL" },
    ...ordered.flatMap((slot) => slot.building ? [{ building: slot.building, id: `shared-${slot.type}` }] : []),
  ].map(({ building, id }) => {
    const anchor = anchors[getVillageTileKey(building.positionX, building.positionY)] ?? center;
    return { id, type: building.type, x: (anchor.x - 0.5) * VILLAGE_WORLD_WIDTH, z: (anchor.y - 0.5) * VILLAGE_WORLD_DEPTH };
  });
  const gate = layout.wall.gateSide === "north" ? { x: 0, z: -VILLAGE_WORLD_DEPTH * 0.43 }
    : layout.wall.gateSide === "east" ? { x: VILLAGE_WORLD_WIDTH * 0.43, z: 0 }
      : layout.wall.gateSide === "west" ? { x: -VILLAGE_WORLD_WIDTH * 0.43, z: 0 }
        : { x: 0, z: VILLAGE_WORLD_DEPTH * 0.43 };
  const generatedRoads = generateVillageRoadNetwork([...buildingNodes, { id: "shared-city-gate", type: "CITY_GATE", ...gate }], {
    worldWidth: VILLAGE_WORLD_WIDTH,
    worldDepth: VILLAGE_WORLD_DEPTH,
    visualTier: getVillageVisualTier(hall.level),
    heightAt: (x, z) => getVillageTerrainHeightOffset(layout, x / VILLAGE_WORLD_WIDTH + 0.5, z / VILLAGE_WORLD_DEPTH + 0.5),
  }).map((road) => ({
    id: `generated-road-${road.id}`,
    kind: road.kind,
    material: road.kind === "main" ? "cobble" as const : "stone" as const,
    width: road.width,
    points: road.points.map((point) => ({ x: Math.min(1, Math.max(0, point.x / VILLAGE_WORLD_WIDTH + 0.5)), z: Math.min(1, Math.max(0, point.z / VILLAGE_WORLD_DEPTH + 0.5)) })),
    source: "generated" as const,
  }));
  const lockedGeneratedRoadIds = new Set(layout.roads.filter((road) => road.source === "generated" && road.locked).map((road) => road.id));
  const roads = [
    ...layout.roads.filter((road) => road.source !== "generated" || road.locked),
    ...generatedRoads.filter((road) => !lockedGeneratedRoadIds.has(road.id)),
  ];
  return { ...layout, anchors, decorations, roads, plaza: { ...layout.plaza, enabled: true } };
}

function asModelSelection(asset: Asset): VillageLayoutModelSelection | null {
  if (asset.format !== "GLB" && asset.format !== "GLTF") return null;
  return {
    assetId: asset.id,
    name: asset.name,
    url: asset.url,
    resourceBaseUrl: asset.resourceBaseUrl,
    format: asset.format,
    origin: asset.origin,
  };
}

export function VillageDesignWorkbench({
  onBackToGallery,
}: {
  onBackToGallery: () => void;
}) {
  const { t } = useI18n();
  const storeBuildings = useGameStore((state) => state.buildings);
  const storeCityId = useGameStore((state) => state.cityId);
  const storeRace = useGameStore((state) => state.race);
  const [savedCityId, setSavedCityId] = useState<string | null>(null);
  const [cityIdResolved, setCityIdResolved] = useState(false);
  useEffect(() => {
    setSavedCityId(getCityId());
    setCityIdResolved(true);
  }, []);
  const designCityId = storeCityId ?? savedCityId;
  const { data: fetchedCity, isPending: cityPending, isError: cityError } = useCity(designCityId);
  const buildings = storeBuildings.length ? storeBuildings : fetchedCity?.buildings ?? [];
  const designRace = storeRace ?? fetchedCity?.race ?? null;
  const [editingRaceId, setEditingRaceId] = useState<RaceId>("HUMAN");
  useEffect(() => {
    const race = designRace?.toUpperCase();
    if (race === "HUMAN" || race === "ELF" || race === "ORC" || race === "DWARF") setEditingRaceId(race);
  }, [designRace]);
  const loadingLiveBuildings = storeBuildings.length === 0 && (!cityIdResolved || Boolean(designCityId && cityPending));
  const usingReferenceBuildings = !loadingLiveBuildings && buildings.length === 0;
  const { data, error: layoutLoadError, isPending: layoutPending, isError: layoutError, refetch } = useVillageLayout();
  const saveMutation = useSaveVillageLayout();
  const [assets, setAssets] = useState<Asset[]>([]);
  const [assetLoading, setAssetLoading] = useState(true);
  const [assetError, setAssetError] = useState("");
  const [draft, setDraft] = useState<VillageLayoutData | null>(null);
  const [hasUnpublishedChanges, setHasUnpublishedChanges] = useState(false);
  const [draftReady, setDraftReady] = useState(false);
  const [panel, setPanel] = useState<Panel>("buildings");
  const [mobilePanel, setMobilePanel] = useState<"list" | "inspector" | "scene">("scene");
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [selectedBuildingIds, setSelectedBuildingIds] = useState<Set<string>>(new Set());
  const [selectedRoadId, setSelectedRoadId] = useState<string | null>(null);
  const [selectedDecorationId, setSelectedDecorationId] = useState<string | null>(null);
  const [selectedDecorationIds, setSelectedDecorationIds] = useState<Set<string>>(new Set());
  const [transformMode, setTransformMode] = useState<"translate" | "rotate" | "scale">("translate");
  const [roadDrawing, setRoadDrawing] = useState(false);
  const [roadKind, setRoadKind] = useState<"main" | "secondary" | "trail">("secondary");
  const [roadWidth, setRoadWidth] = useState(0.8);
  const [roadMaterial, setRoadMaterial] = useState<"dirt" | "stone" | "cobble">("dirt");
  const [terrainMode, setTerrainMode] = useState<TerrainMode>("raise");
  const [terrainMaterial, setTerrainMaterial] = useState<VillageTerrainMaterial>("stone");
  const [terrainRadius, setTerrainRadius] = useState(3.5);
  const [terrainStrength, setTerrainStrength] = useState(0.18);
  const [decorationAsset, setDecorationAsset] = useState<VillageDecorationAsset>("well");
  const [decorationBrush, setDecorationBrush] = useState(false);
  const [decorationDensity, setDecorationDensity] = useState(5);
  const [decorationRadius, setDecorationRadius] = useState(3.5);
  const [prefabs, setPrefabs] = useState<VillagePrefabRecord[]>([]);
  const [prefabLoading, setPrefabLoading] = useState(false);
  const [prefabName, setPrefabName] = useState("");
  const [activePrefabId, setActivePrefabId] = useState("");
  const [villagePreset, setVillagePreset] = useState<"compact" | "wide">("compact");
  const [villageSeed, setVillageSeed] = useState(24017);
  const [planningBuildingType, setPlanningBuildingType] = useState<BuildingType>("FARM");
  const [versions, setVersions] = useState<Array<{ id: string; revision: number; createdAt: string; size: number }>>([]);
  const [selectedVersion, setSelectedVersion] = useState("");
  const [versionBusy, setVersionBusy] = useState(false);
  const [modelTier, setModelTier] = useState(1);
  const [cameraPreset, setCameraPreset] = useState<"overview" | "city" | "detail">("overview");
  const [modelSearch, setModelSearch] = useState("");
  const [modelCategoryFilter, setModelCategoryFilter] = useState<"Todos" | AssetCategory>("Edificios");
  const [modelOriginFilter, setModelOriginFilter] = useState<"Todos" | Asset["origin"]>("Todos");
  const [modelCollectionFilter, setModelCollectionFilter] = useState("Todas las colecciones");
  const [assetResultLimit, setAssetResultLimit] = useState(40);
  const [selectedModelId, setSelectedModelId] = useState("");
  const [notice, setNotice] = useState("");
  const [conflictLayout, setConflictLayout] = useState<VillageLayoutData | null>(null);
  const [conflictDraft, setConflictDraft] = useState<VillageLayoutData | null>(null);
  const [showSecretPrompt, setShowSecretPrompt] = useState(false);
  const [adminAction, setAdminAction] = useState<"publish" | "restore">("publish");
  const [adminSecret, setAdminSecretState] = useState(() => getAdminSecret());
  const historyRef = useRef<VillageLayoutData[]>([]);
  const redoRef = useRef<VillageLayoutData[]>([]);
  const importRef = useRef<HTMLInputElement>(null);
  const restoredRef = useRef(false);
  const draftRef = useRef<VillageLayoutData | null>(null);
  draftRef.current = draft;

  const activeLayout = draft ?? data ?? null;
  const hasLiveCityBuildings = buildings.length > 0;
  const cityContextMismatch = Boolean(designCityId && usingReferenceBuildings);
  const virtualBuildingsSignature = JSON.stringify(activeLayout?.editor?.virtualBuildings ?? []);
  const renderableBuildings = useMemo(() => {
    if (loadingLiveBuildings) return [];
    const sourceBuildings: BuildingDraft[] = hasLiveCityBuildings
      ? buildings.map((building) => ({
          ...building,
          displayName: t(BUILDING_NAMES[building.type] ?? building.type),
        }))
      : STARTER_BUILDING_LAYOUT.map(({ type, x, y }) => ({
          id: `design-reference-${type.toLowerCase()}`,
          type,
          level: 1,
          positionX: x,
          positionY: y,
          displayName: t(BUILDING_NAMES[type] ?? type),
        }));

    const placed = resolveVillageRenderableBuildings(sourceBuildings);
    const virtualBuildings = (JSON.parse(virtualBuildingsSignature) as NonNullable<VillageLayoutData["editor"]>["virtualBuildings"]) ?? [];
    return [...placed, ...virtualBuildings.map((building) => ({
      id: building.id,
      type: building.type,
      level: building.level,
      positionX: building.positionX,
      positionY: building.positionY,
      displayName: `${t(BUILDING_NAMES[building.type] ?? building.type)} · planificación`,
    }))];
  }, [buildings, hasLiveCityBuildings, loadingLiveBuildings, t, virtualBuildingsSignature]);
  const selectedBuilding = renderableBuildings.find((building) => building.id === selectedId) ?? renderableBuildings[0] ?? null;
  const selectedKey = selectedBuilding ? getVillageTileKey(selectedBuilding.positionX, selectedBuilding.positionY) : null;
  const selectedAnchor = selectedBuilding && activeLayout
    ? activeLayout.anchors[selectedKey!] ?? getDefaultVillageAnchor(activeLayout, selectedBuilding.positionX, selectedBuilding.positionY, selectedBuilding.type)
    : null;
  const selectedMeta = selectedKey && activeLayout ? activeLayout.editor?.buildings?.[selectedKey] ?? {} : {};
  const availableBuildingAssets = useMemo(() => assets, [assets]);
  const buildingAssetCollections = useMemo(() => [...new Set(availableBuildingAssets.map((asset) => asset.collection))].sort((a, b) => a.localeCompare(b)), [availableBuildingAssets]);
  const selectionForBuilding = selectedKey
    ? activeLayout?.modelSelectionsByRaceAndLevel?.[editingRaceId]?.[selectedKey]?.[String(modelTier)]
      ?? activeLayout?.modelSelectionsByRace?.[editingRaceId]?.[selectedKey]
      ?? activeLayout?.modelSelectionsByLevel?.[selectedKey]?.[String(modelTier)]
      ?? activeLayout?.modelSelections?.[selectedKey]
    : undefined;
  const selectedModel = assets.find((asset) => asset.id === (selectedModelId || selectionForBuilding?.assetId)) ?? null;
  const buildingAssets = useMemo(() => {
    const searchTerms = getAssetSearchTerms(modelSearch);
    return availableBuildingAssets
      .filter((asset) => modelCategoryFilter === "Todos" || asset.category === modelCategoryFilter)
      .filter((asset) => modelOriginFilter === "Todos" || asset.origin === modelOriginFilter)
      .filter((asset) => modelCollectionFilter === "Todas las colecciones" || asset.collection === modelCollectionFilter)
      .filter((asset) => {
        if (!searchTerms.length) return true;
        const searchable = normalizeAssetSearch(`${asset.name} ${asset.collection} ${asset.relativePath} ${asset.origin}`);
        return searchTerms.some((term) => searchable.includes(term)) || normalizeAssetSearch(modelSearch).split(" ").filter(Boolean).every((term) => searchable.includes(term));
      })
      .sort((a, b) => {
        const aSelected = a.id === (selectedModelId || selectionForBuilding?.assetId) ? 1 : 0;
        const bSelected = b.id === (selectedModelId || selectionForBuilding?.assetId) ? 1 : 0;
        return bSelected - aSelected || (a.origin === b.origin ? 0 : a.origin === "En juego" ? -1 : 1) || a.name.localeCompare(b.name);
      });
  }, [availableBuildingAssets, modelCategoryFilter, modelSearch, modelOriginFilter, modelCollectionFilter, selectedModelId, selectionForBuilding?.assetId]);
  const selectedRoad = activeLayout?.roads.find((road) => road.id === selectedRoadId) ?? null;
  const selectedDecoration = activeLayout?.decorations.find((item) => item.id === selectedDecorationId) ?? null;
  const activePrefab = prefabs.find((prefab) => prefab.id === activePrefabId) ?? null;
  const selectedLampId = selectedDecorationId?.startsWith("night-lamp-") ? selectedDecorationId : null;
  const selectedLampPosition = activeLayout && selectedLampId
    ? activeLayout.editor?.lampPositions?.[selectedLampId] ?? defaultNightLampPoint(selectedLampId, activeLayout, renderableBuildings)
    : null;
  const selectedLampTransform = selectedLampId ? activeLayout?.editor?.lampTransforms?.[selectedLampId] ?? { scale: 1, rotation: 0 } : null;
  const selectedIsVirtual = Boolean(selectedBuilding && activeLayout?.editor?.virtualBuildings?.some((item) => item.id === selectedBuilding.id));
  const collisionWarnings = useMemo(() => {
    if (!activeLayout) return [] as string[];
    const visible = renderableBuildings.filter((building) => !activeLayout.editor?.buildings?.[getVillageTileKey(building.positionX, building.positionY)]?.hidden);
    const warnings: string[] = [];
    for (let first = 0; first < visible.length; first++) {
      const a = visible[first];
      const anchorA = activeLayout.anchors[getVillageTileKey(a.positionX, a.positionY)] ?? getDefaultVillageAnchor(activeLayout, a.positionX, a.positionY, a.type);
      const ax = (anchorA.x - 0.5) * 52 * 0.82;
      const az = (anchorA.y - 0.5) * 52 * 0.82 * (941 / 1672) * 0.76 / Math.cos(0.78);
      for (let second = first + 1; second < visible.length; second++) {
        const b = visible[second];
        const anchorB = activeLayout.anchors[getVillageTileKey(b.positionX, b.positionY)] ?? getDefaultVillageAnchor(activeLayout, b.positionX, b.positionY, b.type);
        const bx = (anchorB.x - 0.5) * 52 * 0.82;
        const bz = (anchorB.y - 0.5) * 52 * 0.82 * (941 / 1672) * 0.76 / Math.cos(0.78);
        const clearance = (villageNavigationRadius(a.type) * (anchorA.scale ?? 1) + villageNavigationRadius(b.type) * (anchorB.scale ?? 1)) * 0.72;
        if (Math.hypot(ax - bx, az - bz) < clearance) warnings.push(`${a.displayName} / ${b.displayName}`);
      }
    }
    return warnings.slice(0, 8);
  }, [activeLayout, renderableBuildings]);
  const hasIncompleteRoad = activeLayout?.roads.some((road) => road.points.length < 2) ?? false;
  const planningBuildingCount = activeLayout?.editor?.virtualBuildings?.length ?? 0;
  const modelSelectionCount = Object.keys(activeLayout?.modelSelections ?? {}).length
    + Object.values(activeLayout?.modelSelectionsByLevel ?? {}).reduce((total, levels) => total + Object.keys(levels).length, 0)
    + Object.values(activeLayout?.modelSelectionsByRace ?? {}).reduce((total, selections) => total + Object.keys(selections).length, 0)
    + Object.values(activeLayout?.modelSelectionsByRaceAndLevel ?? {}).reduce((total, buildings) => total + Object.values(buildings).reduce((count, levels) => count + Object.keys(levels).length, 0), 0);

  useEffect(() => {
    let alive = true;
    fetch("/api/dev/3d-assets", { cache: "no-store" })
      .then(async (response) => {
        if (!response.ok) throw new Error(`No se pudo leer la biblioteca (${response.status})`);
        return response.json() as Promise<{ assets: Asset[] }>;
      })
      .then((result) => { if (alive) setAssets(result.assets); })
      .catch((error: unknown) => { if (alive) setAssetError(error instanceof Error ? error.message : "No se pudo leer la biblioteca 3D"); })
      .finally(() => { if (alive) setAssetLoading(false); });
    return () => { alive = false; };
  }, []);

  useEffect(() => {
    let alive = true;
    setPrefabLoading(true);
    fetch("/api/editor/prefabs", { cache: "no-store", headers: adminHeaders() })
      .then(async (response) => {
        if (!response.ok) throw new Error("No se pudieron cargar los prefabs.");
        return response.json() as Promise<{ prefabs: VillagePrefabRecord[] }>;
      })
      .then((result) => { if (alive) setPrefabs(result.prefabs ?? []); })
      .catch((error: unknown) => { if (alive) setNotice(error instanceof Error ? error.message : "No se pudieron cargar los prefabs."); })
      .finally(() => { if (alive) setPrefabLoading(false); });
    return () => { alive = false; };
  }, []);

  useEffect(() => {
    if (!data || restoredRef.current) return;
    restoredRef.current = true;
    try {
      const localDraft = window.localStorage.getItem(DRAFT_KEY);
      const restored = localDraft ? normalizeVillageLayout(JSON.parse(localDraft) as Partial<VillageLayoutData>) : data;
      const comparable = (layout: VillageLayoutData) => {
        const value = cloneLayout(layout);
        value.revision = 0;
        if (value.editor) delete value.editor.lastSelected;
        return JSON.stringify(value);
      };
      const pending = comparable(restored) !== comparable(data);
      setDraft(restored);
      setHasUnpublishedChanges(pending);
      if (pending) setNotice(`Se recuperó un borrador local distinto de la revisión publicada ${data.revision}. Publicalo para que aparezca en /play.`);
    } catch {
      setDraft(data);
      setHasUnpublishedChanges(false);
    }
    setDraftReady(true);
  }, [data]);

  useEffect(() => {
    if (!draftReady || !draft) return;
    // Old drafts contain generated road IDs (buildingA__buildingB). Keep paths
    // drawn with the editor's road-* IDs and remove the old automatic network.
    const roads = draft.roads.filter((road) => road.id.startsWith("road-") || road.id.startsWith("generated-road-"));
    if (roads.length === draft.roads.length) return;
    const next = { ...draft, roads };
    draftRef.current = next;
    setDraft(next);
    setHasUnpublishedChanges(true);
  }, [draftReady, draft]);

  useEffect(() => {
    if (!draftReady || !draft) return;
    window.localStorage.setItem(DRAFT_KEY, JSON.stringify(draft));
  }, [draft, draftReady]);

  const refreshVersions = useCallback(async () => {
    try {
      const response = await fetch("/api/editor/layout?history=1", { cache: "no-store", headers: adminHeaders() });
      if (!response.ok) return;
      const result = await response.json() as { versions: Array<{ id: string; revision: number; createdAt: string; size: number }> };
      setVersions(result.versions ?? []);
    } catch { /* Version history can be empty on a fresh layout. */ }
  }, []);

  useEffect(() => { void refreshVersions(); }, [refreshVersions]);

  useEffect(() => {
    if (!selectedId && activeLayout?.editor?.lastSelected && renderableBuildings.some((building) => building.id === activeLayout.editor?.lastSelected)) {
      setSelectedId(activeLayout.editor.lastSelected);
      setSelectedBuildingIds(new Set([activeLayout.editor.lastSelected]));
    } else if (!selectedId && renderableBuildings[0]) {
      setSelectedId(renderableBuildings[0].id);
      setSelectedBuildingIds(new Set([renderableBuildings[0].id]));
    }
  }, [activeLayout?.editor?.lastSelected, renderableBuildings, selectedId]);

  useEffect(() => {
    setCameraPreset(activeLayout?.editor?.cameraPreset ?? "overview");
  }, [activeLayout?.editor?.cameraPreset]);

  useEffect(() => {
    setSelectedModelId(selectionForBuilding?.assetId ?? "");
  }, [selectedKey, selectionForBuilding?.assetId]);

  useEffect(() => {
    if (selectedBuilding) setModelTier(getVillageVisualTier(selectedBuilding.level));
  }, [selectedBuilding?.id, selectedBuilding?.level]);

  const changeDraft = useCallback((update: (layout: VillageLayoutData) => VillageLayoutData) => {
    const base = draftRef.current ?? data;
    if (!base) return;
    historyRef.current = [...historyRef.current.slice(-49), cloneLayout(base)];
    redoRef.current = [];
    const updated = update(cloneLayout(base));
    const next = normalizeVillageLayout({ ...updated, sceneObjects: undefined });
    draftRef.current = next;
    setDraft(next);
    setHasUnpublishedChanges(true);
  }, [data]);

  const undo = () => {
    const previous = historyRef.current.pop();
    if (!previous || !draft) return;
    redoRef.current.push(cloneLayout(draft));
    draftRef.current = previous;
    setDraft(previous);
    setHasUnpublishedChanges(true);
  };
  const redo = () => {
    const next = redoRef.current.pop();
    if (!next || !draft) return;
    historyRef.current.push(cloneLayout(draft));
    draftRef.current = next;
    setDraft(next);
    setHasUnpublishedChanges(true);
  };

  const handleAnchorChange = useCallback((payload: { tileKey: string; anchor: VillageLayoutAnchor }) => {
    changeDraft((layout) => {
      const sourceBuilding = renderableBuildings.find((building) => getVillageTileKey(building.positionX, building.positionY) === payload.tileKey);
      const previous = sourceBuilding
        ? layout.anchors[payload.tileKey] ?? getDefaultVillageAnchor(layout, sourceBuilding.positionX, sourceBuilding.positionY, sourceBuilding.type)
        : layout.anchors[payload.tileKey] ?? payload.anchor;
      const movingGroup = sourceBuilding && selectedBuildingIds.has(sourceBuilding.id) && selectedBuildingIds.size > 1;
      const dx = payload.anchor.x - previous.x;
      const dy = payload.anchor.y - previous.y;
      const scaleRatio = (payload.anchor.scale ?? previous.scale ?? 1) / Math.max(0.1, previous.scale ?? 1);
      const rotationDelta = (payload.anchor.rotation ?? previous.rotation ?? 0) - (previous.rotation ?? 0);
      const anchors = { ...layout.anchors, [payload.tileKey]: { ...previous, ...payload.anchor } };
      const virtualBuildings = (layout.editor?.virtualBuildings ?? []).map((building) => {
        const key = getVillageTileKey(building.positionX, building.positionY);
        if (key === payload.tileKey) return { ...building, anchor: { ...building.anchor, ...payload.anchor } };
        if (!movingGroup || !selectedBuildingIds.has(building.id)) return building;
        const nextAnchor = { ...building.anchor, x: Math.min(0.98, Math.max(0.02, building.anchor.x + dx)), y: Math.min(0.98, Math.max(0.02, building.anchor.y + dy)), scale: Math.min(3, Math.max(0.35, (building.anchor.scale ?? 1) * scaleRatio)), rotation: (building.anchor.rotation ?? 0) + rotationDelta };
        anchors[key] = nextAnchor;
        return { ...building, anchor: nextAnchor };
      });
      if (movingGroup) {
        for (const building of renderableBuildings) {
          if (!selectedBuildingIds.has(building.id) || building.id === sourceBuilding?.id || layout.editor?.virtualBuildings?.some((item) => item.id === building.id)) continue;
          const key = getVillageTileKey(building.positionX, building.positionY);
          const current = layout.anchors[key] ?? getDefaultVillageAnchor(layout, building.positionX, building.positionY, building.type);
          anchors[key] = { ...current, x: Math.min(0.98, Math.max(0.02, current.x + dx)), y: Math.min(0.98, Math.max(0.02, current.y + dy)), scale: Math.min(3, Math.max(0.35, (current.scale ?? 1) * scaleRatio)), rotation: (current.rotation ?? 0) + rotationDelta };
        }
      }
      return { ...layout, anchors, editor: { ...(layout.editor ?? {}), virtualBuildings } };
    });
  }, [changeDraft, renderableBuildings, selectedBuildingIds]);

  const updateAnchor = (patch: Partial<VillageLayoutAnchor>) => {
    if (!selectedBuilding || !selectedKey || !activeLayout) return;
    const anchor = activeLayout.anchors[selectedKey] ?? getDefaultVillageAnchor(activeLayout, selectedBuilding.positionX, selectedBuilding.positionY, selectedBuilding.type);
    handleAnchorChange({ tileKey: selectedKey, anchor: { ...anchor, ...patch } });
  };

  const nudgeSelected = useCallback((dx: number, dy: number) => {
    if (!selectedBuilding || !selectedKey || !activeLayout) return;
    const anchor = activeLayout.anchors[selectedKey] ?? getDefaultVillageAnchor(activeLayout, selectedBuilding.positionX, selectedBuilding.positionY, selectedBuilding.type);
    handleAnchorChange({ tileKey: selectedKey, anchor: { ...anchor, x: Math.min(1, Math.max(0, anchor.x + dx)), y: Math.min(1, Math.max(0, anchor.y + dy)) } });
  }, [activeLayout, handleAnchorChange, selectedBuilding, selectedKey]);

  const selectBuilding = useCallback((id: string, additive = false) => {
    setSelectedDecorationId(null);
    setSelectedDecorationIds(new Set());
    setSelectedBuildingIds((current) => {
      if (!additive) return new Set([id]);
      const next = new Set(current);
      if (next.has(id)) next.delete(id); else next.add(id);
      return next;
    });
    setSelectedId(id);
    const building = renderableBuildings.find((item) => item.id === id);
    if (!building) return;
    const key = getVillageTileKey(building.positionX, building.positionY);
    const selectionBase = draftRef.current ?? activeLayout;
    if (selectionBase) {
      const selectedLayout = { ...selectionBase, editor: { ...(selectionBase.editor ?? {}), lastSelected: id } };
      draftRef.current = selectedLayout;
      setDraft(selectedLayout);
    }
    setSelectedRoadId(null);
    setPanel("buildings");
    setMobilePanel("inspector");
    setSelectedModelId(activeLayout?.modelSelections?.[key]?.assetId ?? "");
  }, [activeLayout, activeLayout?.modelSelections, renderableBuildings]);

  const handleGroundClick = useCallback((point: { x: number; z: number }) => {
    if (panel === "roads" && roadDrawing && selectedRoadId) {
      changeDraft((layout) => ({
        ...layout,
        roads: layout.roads.map((road) => road.id === selectedRoadId ? { ...road, points: [...road.points, point].slice(0, 64) } : road),
      }));
      return;
    }
    if (panel === "terrain" && activeLayout) {
      changeDraft((layout) => applyTerrainBrush(layout, point, terrainMode, terrainRadius, terrainStrength, terrainMaterial));
      return;
    }
    if (panel === "decorations") {
      if (activePrefab) {
        const stamp = Date.now();
        const created = activePrefab.objects.map((item, index) => ({
          ...item,
          id: `prefab-${activePrefab.id}-${stamp}-${index}`,
          x: Math.min(0.98, Math.max(0.02, point.x + item.x)),
          z: Math.min(0.98, Math.max(0.02, point.z + item.z)),
          locked: false,
        }));
        changeDraft((layout) => ({ ...layout, decorations: [...layout.decorations, ...created] }));
        setSelectedDecorationIds(new Set(created.map((item) => item.id)));
        setSelectedDecorationId(created.at(-1)?.id ?? null);
        return;
      }
      const count = decorationBrush ? decorationDensity : 1;
      const seed = Date.now() ^ Math.round(point.x * 1e6) ^ Math.round(point.z * 1e6);
      const created = makeDecorationCluster(point, decorationAsset, count, decorationBrush ? decorationRadius : 0, seed);
      changeDraft((layout) => ({ ...layout, decorations: [...layout.decorations, ...created] }));
      setSelectedDecorationId(created.at(-1)?.id ?? null);
    }
  }, [activeLayout, activePrefab, changeDraft, decorationAsset, decorationBrush, decorationDensity, decorationRadius, panel, roadDrawing, selectedRoadId, terrainMaterial, terrainMode, terrainRadius, terrainStrength]);

  const saveSelectedPrefab = useCallback(async () => {
    if (!activeLayout) return;
    const ids = selectedDecorationIds.size ? selectedDecorationIds : selectedDecorationId ? new Set([selectedDecorationId]) : new Set<string>();
    const source = activeLayout.decorations.filter((item) => ids.has(item.id));
    const name = prefabName.trim();
    if (!name || !source.length) {
      setNotice("Elegí al menos una decoración y escribí un nombre para guardar el prefab.");
      return;
    }
    const center = source.reduce((sum, item) => ({ x: sum.x + item.x / source.length, z: sum.z + item.z / source.length }), { x: 0, z: 0 });
    const objects = source.map((item, index) => ({ id: `prefab-item-${index + 1}`, asset: item.asset, x: item.x - center.x, z: item.z - center.z, scale: item.scale, rotation: item.rotation }));
    try {
      const response = await fetch("/api/editor/prefabs", { method: "POST", headers: adminHeaders(), body: JSON.stringify({ name, objects }) });
      const result = await response.json() as VillagePrefabRecord & { message?: string; error?: string };
      if (!response.ok) throw new Error(result.message ?? result.error ?? "No se pudo guardar el prefab.");
      setPrefabs((current) => [result, ...current.filter((item) => item.id !== result.id)]);
      setActivePrefabId(result.id);
      setPrefabName("");
      setNotice(`Prefab «${result.name}» guardado. Hacé clic en el terreno para colocarlo.`);
    } catch (error) {
      setNotice(error instanceof Error ? error.message : "No se pudo guardar el prefab.");
    }
  }, [activeLayout, prefabName, selectedDecorationId, selectedDecorationIds]);

  const deletePrefab = useCallback(async (id: string) => {
    try {
      const response = await fetch(`/api/editor/prefabs?id=${encodeURIComponent(id)}`, { method: "DELETE", headers: adminHeaders() });
      if (!response.ok) throw new Error("No se pudo eliminar el prefab.");
      setPrefabs((current) => current.filter((prefab) => prefab.id !== id));
      if (activePrefabId === id) setActivePrefabId("");
    } catch (error) {
      setNotice(error instanceof Error ? error.message : "No se pudo eliminar el prefab.");
    }
  }, [activePrefabId]);

  const handleDecorationSelect = useCallback(({ id, asset, point, scale, rotation, additive }: { id: string; asset?: VillageDecorationAsset; point?: { x: number; z: number }; scale?: number; rotation?: number; additive?: boolean }) => {
    setSelectedId(null);
    setSelectedBuildingIds(new Set());
    setSelectedDecorationId(id);
    setSelectedDecorationIds((current) => {
      if (!additive) return new Set([id]);
      const next = new Set(current);
      if (next.has(id)) next.delete(id); else next.add(id);
      return next;
    });
    setPanel("decorations");
    setMobilePanel("inspector");
    if (id.startsWith("generated-") && asset && point && activeLayout && !activeLayout.decorations.some((item) => item.id === id)) {
      changeDraft((layout) => ({ ...layout, decorations: [...layout.decorations, { id, asset, ...point, scale: scale ?? 1, rotation: rotation ?? 0 }] }));
    }
  }, [activeLayout, changeDraft]);

  const handleDecorationPositionChange = useCallback(({ id, point, asset, scale, rotation, mode }: { id: string; point: { x: number; z: number }; asset?: VillageDecorationAsset; scale?: number; rotation?: number; mode?: "translate" | "rotate" | "scale" }) => {
    setSelectedDecorationId(id);
    setPanel("decorations");
    setMobilePanel("inspector");
    if (id.startsWith("night-lamp-")) {
      changeDraft((layout) => ({
        ...layout,
        editor: {
          ...(layout.editor ?? {}),
          lampPositions: { ...(layout.editor?.lampPositions ?? {}), [id]: point },
          lampTransforms: { ...(layout.editor?.lampTransforms ?? {}), [id]: { ...(layout.editor?.lampTransforms?.[id] ?? { scale: 1, rotation: 0 }), scale: scale ?? 1, rotation: rotation ?? 0 } },
        },
      }));
      return;
    }
    changeDraft((layout) => {
      const source = layout.decorations.find((item) => item.id === id);
      const selectedIds = selectedDecorationIds.has(id) ? selectedDecorationIds : new Set([id]);
      const dx = source ? point.x - source.x : 0;
      const dz = source ? point.z - source.z : 0;
      const rotationDelta = mode === "rotate" && source ? (rotation ?? source.rotation) - source.rotation : 0;
      const scaleRatio = mode === "scale" && source ? (scale ?? source.scale) / Math.max(0.01, source.scale) : 1;
      const decorations = layout.decorations.some((item) => item.id === id)
        ? layout.decorations.map((item) => {
            if (!selectedIds.has(item.id) || !source) return item;
            const offsetX = item.x - source.x;
            const offsetZ = item.z - source.z;
            let x = item.x + dx; let z = item.z + dz;
            let nextScale = item.scale; let nextRotation = item.rotation;
            if (mode === "rotate") {
              x = point.x + offsetX * Math.cos(rotationDelta) - offsetZ * Math.sin(rotationDelta);
              z = point.z + offsetX * Math.sin(rotationDelta) + offsetZ * Math.cos(rotationDelta);
              nextRotation += rotationDelta;
            } else if (mode === "scale") {
              x = point.x + offsetX * scaleRatio;
              z = point.z + offsetZ * scaleRatio;
              nextScale *= scaleRatio;
            }
            if (item.id === id) { nextScale = scale ?? nextScale; nextRotation = rotation ?? nextRotation; }
            return { ...item, x: Math.min(0.99, Math.max(0.01, x)), z: Math.min(0.99, Math.max(0.01, z)), scale: Math.min(2.5, Math.max(0.25, nextScale)), rotation: nextRotation };
          })
        : asset ? [...layout.decorations, { id, asset, ...point, scale: scale ?? 1, rotation: rotation ?? 0 }] : layout.decorations;
      return { ...layout, decorations };
    });
  }, [changeDraft, selectedDecorationIds, transformMode]);

  const updateSelectedLampPosition = (point: { x: number; z: number }) => {
    if (!selectedLampId) return;
    changeDraft((layout) => ({
      ...layout,
      editor: { ...(layout.editor ?? {}), lampPositions: { ...(layout.editor?.lampPositions ?? {}), [selectedLampId]: point } },
    }));
  };

  const updateSelectedLampTransform = (patch: Partial<{ scale: number; rotation: number }>) => {
    if (!selectedLampId) return;
    changeDraft((layout) => ({
      ...layout,
      editor: { ...(layout.editor ?? {}), lampTransforms: { ...(layout.editor?.lampTransforms ?? {}), [selectedLampId]: { ...(layout.editor?.lampTransforms?.[selectedLampId] ?? { scale: 1, rotation: 0 }), ...patch } } },
    }));
  };

  const removeDecoration = useCallback((id: string) => {
    const isGenerated = /^generated-/i.test(id);
    changeDraft((layout) => ({
      ...layout,
      decorations: layout.decorations.filter((item) => item.id !== id),
      editor: {
        ...(layout.editor ?? {}),
        lampPositions: Object.fromEntries(Object.entries(layout.editor?.lampPositions ?? {}).filter(([lampId]) => lampId !== id)),
        suppressedGeneratedObjectIds: isGenerated
          ? [...new Set([...(layout.editor?.suppressedGeneratedObjectIds ?? []), id])]
          : layout.editor?.suppressedGeneratedObjectIds,
      },
    }));
    if (selectedDecorationId === id) setSelectedDecorationId(null);
  }, [changeDraft, selectedDecorationId]);

  const removeSelectedDecorations = useCallback(() => {
    const ids = selectedDecorationIds.size ? selectedDecorationIds : selectedDecorationId ? new Set([selectedDecorationId]) : new Set<string>();
    if (!ids.size) return;
    changeDraft((layout) => ({
      ...layout,
      decorations: layout.decorations.filter((item) => !ids.has(item.id)),
      editor: {
        ...(layout.editor ?? {}),
        lampPositions: Object.fromEntries(Object.entries(layout.editor?.lampPositions ?? {}).filter(([id]) => !ids.has(id))),
        suppressedGeneratedObjectIds: [...new Set([...(layout.editor?.suppressedGeneratedObjectIds ?? []), ...[...ids].filter((id) => /^generated-/i.test(id))])],
      },
    }));
    setSelectedDecorationId(null);
    setSelectedDecorationIds(new Set());
  }, [changeDraft, selectedDecorationId, selectedDecorationIds]);

  const duplicateSelectedDecorations = useCallback(() => {
    if (!activeLayout) return;
    const ids = selectedDecorationIds.size ? selectedDecorationIds : selectedDecorationId ? new Set([selectedDecorationId]) : new Set<string>();
    const sources = activeLayout.decorations.filter((item) => ids.has(item.id));
    if (!sources.length) return;
    const stamp = Date.now();
    const clones = sources.map((item, index) => ({
      ...item,
      id: `decoration-copy-${stamp}-${index}`,
      x: Math.min(0.98, item.x + 0.025),
      z: Math.min(0.98, item.z + 0.025),
      locked: false,
    }));
    changeDraft((layout) => ({ ...layout, decorations: [...layout.decorations, ...clones] }));
    setSelectedDecorationIds(new Set(clones.map((item) => item.id)));
    setSelectedDecorationId(clones.at(-1)?.id ?? null);
  }, [activeLayout, changeDraft, selectedDecorationId, selectedDecorationIds]);

  const handleBrushStroke = useCallback((points: Array<{ x: number; z: number }>) => {
    if (panel === "terrain") {
      const worldWidth = 52 * 0.82;
      const worldDepth = worldWidth * (941 / 1672) * 0.76 / Math.cos(0.78);
      let last: { x: number; z: number } | null = null;
      const spaced = points.filter((point) => {
        if (!last) { last = point; return true; }
        if (Math.hypot((point.x - last.x) * worldWidth, (point.z - last.z) * worldDepth) < terrainRadius * 0.34) return false;
        last = point;
        return true;
      });
      if (spaced.length) changeDraft((layout) => spaced.reduce((next, point) => applyTerrainBrush(next, point, terrainMode, terrainRadius, terrainStrength, terrainMaterial), layout));
      return;
    }
    if (panel === "decorations" && decorationBrush) {
      const worldWidth = 52 * 0.82;
      const worldDepth = worldWidth * (941 / 1672) * 0.76 / Math.cos(0.78);
      const spacing = Math.max(0.9, decorationRadius * 0.58);
      let last: { x: number; z: number } | null = null;
      const dabs = points.filter((point) => {
        if (!last) { last = point; return true; }
        if (Math.hypot((point.x - last.x) * worldWidth, (point.z - last.z) * worldDepth) < spacing) return false;
        last = point;
        return true;
      });
      const seed = Date.now();
      const created = dabs.flatMap((point, index) => makeDecorationCluster(point, decorationAsset, decorationDensity, decorationRadius * 0.55, seed + index * 101));
      if (created.length) {
        changeDraft((layout) => ({ ...layout, decorations: [...layout.decorations, ...created] }));
        setSelectedDecorationId(created.at(-1)?.id ?? null);
      }
    }
  }, [changeDraft, decorationAsset, decorationBrush, decorationDensity, decorationRadius, panel, terrainMaterial, terrainMode, terrainRadius, terrainStrength]);

  const handleRoadPointChange = useCallback((payload: { roadId: string; pointIndex: number; point: { x: number; z: number } }) => {
    changeDraft((layout) => ({
      ...layout,
      roads: layout.roads.map((road) => road.id === payload.roadId
        ? { ...road, points: road.points.map((point, index) => index === payload.pointIndex ? payload.point : point) }
        : road),
    }));
  }, [changeDraft]);

  const addRoad = () => {
    const id = `road-${Date.now()}`;
    changeDraft((layout) => ({ ...layout, roads: [...layout.roads, { id, kind: roadKind, material: roadMaterial, width: roadWidth, points: [] }] }));
    setSelectedRoadId(id);
    setPanel("roads");
    setRoadDrawing(true);
  };

  const chooseModel = (assetId: string) => {
    setSelectedModelId(assetId);
    if (!selectedKey) return;
    const asset = assets.find((item) => item.id === assetId);
    if (!asset) {
      changeDraft((layout) => {
        const byRace = { ...(layout.modelSelectionsByRaceAndLevel ?? {}) };
        const buildings = { ...(byRace[editingRaceId] ?? {}) };
        const levels = { ...(buildings[selectedKey] ?? {}) };
        delete levels[String(modelTier)];
        if (Object.keys(levels).length) buildings[selectedKey] = levels;
        else delete buildings[selectedKey];
        if (Object.keys(buildings).length) byRace[editingRaceId] = buildings;
        else delete byRace[editingRaceId];
        const generalByRace = { ...(layout.modelSelectionsByRace ?? {}) };
        const currentRace = { ...(generalByRace[editingRaceId] ?? {}) };
        delete currentRace[selectedKey];
        if (Object.keys(currentRace).length) generalByRace[editingRaceId] = currentRace;
        else delete generalByRace[editingRaceId];
        return { ...layout, modelSelectionsByRace: generalByRace, modelSelectionsByRaceAndLevel: byRace };
      });
      return;
    }
    const selection = asModelSelection(asset);
    if (!selection) return;
    changeDraft((layout) => ({
      ...layout,
      modelSelectionsByRaceAndLevel: {
        ...(layout.modelSelectionsByRaceAndLevel ?? {}),
        [editingRaceId]: {
          ...(layout.modelSelectionsByRaceAndLevel?.[editingRaceId] ?? {}),
          [selectedKey]: { ...(layout.modelSelectionsByRaceAndLevel?.[editingRaceId]?.[selectedKey] ?? {}), [String(modelTier)]: selection },
        },
      },
    }));
  };

  const applyModelToType = () => {
    const selection = selectedModel ? asModelSelection(selectedModel) : null;
    if (!selection || !selectedBuilding) return;
    changeDraft((layout) => {
      const modelSelectionsByRaceAndLevel = { ...(layout.modelSelectionsByRaceAndLevel ?? {}) };
      const raceBuildings = { ...(modelSelectionsByRaceAndLevel[editingRaceId] ?? {}) };
      renderableBuildings.filter((building) => building.type === selectedBuilding.type).forEach((building) => {
        const key = getVillageTileKey(building.positionX, building.positionY);
        raceBuildings[key] = { ...(raceBuildings[key] ?? {}), [String(modelTier)]: selection };
      });
      modelSelectionsByRaceAndLevel[editingRaceId] = raceBuildings;
      return { ...layout, modelSelectionsByRaceAndLevel };
    });
    setNotice(`Modelo de ${raceLabel(editingRaceId)} · etapa ${modelTier} aplicado a los edificios de tipo ${selectedBuilding.displayName}.`);
  };

  const cloneSelectedBuilding = () => {
    if (!activeLayout || !selectedBuilding) return;
    const sources = selectedBuildingIds.size
      ? renderableBuildings.filter((building) => selectedBuildingIds.has(building.id))
      : [selectedBuilding];
    const currentVirtual = activeLayout.editor?.virtualBuildings ?? [];
    const stamp = Date.now();
    const nextAnchors = { ...activeLayout.anchors };
    const nextSelections = { ...(activeLayout.modelSelectionsByLevel ?? {}) };
    const nextRaceSelections = { ...(activeLayout.modelSelectionsByRaceAndLevel ?? {}) };
    const clones = sources.map((building, index) => {
      const sourceKey = getVillageTileKey(building.positionX, building.positionY);
      const sourceAnchor = activeLayout.anchors[sourceKey] ?? getDefaultVillageAnchor(activeLayout, building.positionX, building.positionY, building.type);
      const id = `planning-${stamp}-${index}-${Math.floor(Math.random() * 1e5)}`;
      const positionX = -90000 - (currentVirtual.length + index) * 2 - 1;
      const positionY = -90000 - (currentVirtual.length + index) * 2 - 2;
      const key = getVillageTileKey(positionX, positionY);
      const anchor = { ...sourceAnchor, x: Math.min(0.96, sourceAnchor.x + 0.055), y: Math.min(0.94, sourceAnchor.y + 0.045) };
      nextAnchors[key] = anchor;
      const tier = getVillageVisualTier(building.level);
      const modelSelection = activeLayout.modelSelectionsByLevel?.[sourceKey]?.[String(tier)] ?? activeLayout.modelSelections?.[sourceKey];
      if (modelSelection) nextSelections[key] = { [String(tier)]: modelSelection };
      for (const [race, buildingsByRace] of Object.entries(activeLayout.modelSelectionsByRaceAndLevel ?? {})) {
        const selected = buildingsByRace[sourceKey]?.[String(tier)];
        if (!selected) continue;
        nextRaceSelections[race] = { ...(nextRaceSelections[race] ?? {}), [key]: { [String(tier)]: selected } };
      }
      return { id, type: building.type, level: building.level, positionX, positionY, anchor };
    });
    changeDraft((layout) => ({
      ...layout,
      anchors: nextAnchors,
      modelSelectionsByLevel: nextSelections,
      modelSelectionsByRaceAndLevel: nextRaceSelections,
      editor: { ...(layout.editor ?? {}), virtualBuildings: [...(layout.editor?.virtualBuildings ?? []), ...clones] },
    }));
    setSelectedId(clones[0]?.id ?? null);
    setSelectedBuildingIds(new Set(clones.map((item) => item.id)));
    setNotice(`${clones.length} vista${clones.length === 1 ? "" : "s"} duplicada${clones.length === 1 ? "" : "s"} para planificación. La partida no cambia.`);
  };

  const addPlanningBuilding = () => {
    if (!activeLayout) return;
    const virtualBuildings = activeLayout.editor?.virtualBuildings ?? [];
    const id = `planning-${Date.now()}-${Math.floor(Math.random() * 1e6)}`;
    const positionX = -80000 - virtualBuildings.length * 2 - 1;
    const positionY = -80000 - virtualBuildings.length * 2 - 2;
    const angle = virtualBuildings.length * 2.399;
    const anchor = {
      x: Math.min(0.92, Math.max(0.08, 0.5 + Math.cos(angle) * 0.18)),
      y: Math.min(0.9, Math.max(0.1, 0.5 + Math.sin(angle) * 0.26)),
      scale: 1,
      rotation: 0,
    };
    const key = getVillageTileKey(positionX, positionY);
    changeDraft((layout) => ({
      ...layout,
      anchors: { ...layout.anchors, [key]: anchor },
      editor: { ...(layout.editor ?? {}), virtualBuildings: [...(layout.editor?.virtualBuildings ?? []), { id, type: planningBuildingType, level: 1, positionX, positionY, anchor }] },
    }));
    setSelectedId(id);
    setNotice("Vista previa agregada al diseño. No crea un edificio en la partida.");
  };

  const removeSelectedVirtualBuilding = () => {
    if (!selectedBuilding || !activeLayout) return;
    const key = getVillageTileKey(selectedBuilding.positionX, selectedBuilding.positionY);
    changeDraft((layout) => {
      const anchors = { ...layout.anchors }; delete anchors[key];
      const modelSelectionsByLevel = { ...(layout.modelSelectionsByLevel ?? {}) }; delete modelSelectionsByLevel[key];
      return {
        ...layout,
        anchors,
        modelSelectionsByLevel,
        editor: { ...(layout.editor ?? {}), virtualBuildings: (layout.editor?.virtualBuildings ?? []).filter((building) => building.id !== selectedBuilding.id) },
      };
    });
    setSelectedId(null);
  };

  const updateSelectedMeta = (patch: { hidden?: boolean; locked?: boolean; note?: string; foundation?: "none" | "stone" | "wood"; entrySide?: "north" | "south" | "east" | "west"; interiorLights?: VillageLayoutInteriorLight[] }) => {
    if (!selectedKey || !activeLayout) return;
    changeDraft((layout) => ({
      ...layout,
      editor: {
        ...(layout.editor ?? {}),
        buildings: { ...(layout.editor?.buildings ?? {}), [selectedKey]: { ...(layout.editor?.buildings?.[selectedKey] ?? {}), ...patch } },
      },
    }));
  };

  const updateInteriorLight = (id: string, patch: Partial<VillageLayoutInteriorLight>) => {
    updateSelectedMeta({ interiorLights: (selectedMeta.interiorLights ?? []).map((light) => light.id === id ? { ...light, ...patch } : light) });
  };

  const addInteriorLight = () => {
    const lights = selectedMeta.interiorLights ?? [];
    if (lights.length >= 8) return;
    updateSelectedMeta({ interiorLights: [...lights, {
      id: `interior-light-${Date.now()}-${Math.floor(Math.random() * 10000)}`,
      x: 0.5, y: 0.58, z: 0.5, color: "#ffc56b", intensity: 2.2, distance: 9, alwaysOn: false,
    }] });
  };

  const handleSave = () => {
    if (!activeLayout || hasIncompleteRoad || loadingLiveBuildings || cityContextMismatch) return;
    saveMutation.mutate(activeLayout, {
      onSuccess: (saved) => { setConflictLayout(null); setConflictDraft(null); draftRef.current = saved; setDraft(saved); setHasUnpublishedChanges(false); setNotice(`Diseño publicado · revisión ${saved.revision}.`); setShowSecretPrompt(false); void refreshVersions(); },
      onError: (cause) => {
        const error = cause as Error & { status?: number; currentLayout?: VillageLayoutData };
        if (error.status === 409 && error.currentLayout) {
          setConflictLayout(normalizeVillageLayout(error.currentLayout));
          setConflictDraft(cloneLayout(activeLayout));
          setNotice(`Hay una revisión ${error.currentLayout.revision} más nueva. Tu borrador sigue guardado; podés cargarla y re aplicar tus cambios.`);
        } else if (error.status === 401 || error.status === 403) {
          setAdminAction("publish"); setShowSecretPrompt(true);
          setNotice("El servidor requiere autorización de administrador para publicar.");
        } else {
          setNotice(error.message || "No se pudo publicar el diseño compartido.");
        }
      },
    });
  };

  const saveLocalDraft = () => {
    if (!activeLayout) return;
    window.localStorage.setItem(DRAFT_KEY, JSON.stringify(activeLayout));
    setNotice("Borrador guardado solo en este navegador. Para verlo en /play, publicá la aldea al servidor.");
  };

  const restoreVersion = async () => {
    if (!selectedVersion) return;
    setVersionBusy(true);
    try {
      const response = await fetch(`/api/editor/layout?restore=${encodeURIComponent(selectedVersion)}`, { method: "POST", headers: { ...adminHeaders(), "If-Match": `\"${activeLayout?.revision ?? data?.revision ?? 0}\"` }, body: "{}" });
      if (!response.ok) throw new Error(response.status === 401 || response.status === 403 ? "Ingresá el secreto de administrador para restaurar." : "No se pudo restaurar la versión.");
      const restored = normalizeVillageLayout(await response.json() as Partial<VillageLayoutData>);
      changeDraft(() => restored);
      setNotice("Versión restaurada al borrador. Revisala y publicala cuando quieras.");
      await refreshVersions();
    } catch (error) {
      setNotice(error instanceof Error ? error.message : "No se pudo restaurar la versión.");
      setAdminAction("restore");
      setShowSecretPrompt(true);
    } finally { setVersionBusy(false); }
  };

  const generateBase = () => {
    if (!activeLayout) return;
    const gameBuildings = renderableBuildings.filter((building) => !building.id.startsWith("planning-"));
    changeDraft((layout) => generateBaseComposition(layout, gameBuildings, villagePreset, villageSeed));
    setNotice(`Distribución ${villagePreset === "compact" ? "compacta" : "amplia"} generada. Podés ajustar cada edificio y usar Deshacer.`);
  };

  const exportLayout = () => {
    if (!activeLayout) return;
    const blob = new Blob([`${JSON.stringify(activeLayout, null, 2)}\n`], { type: "application/json" });
    const url = URL.createObjectURL(blob);
    const link = document.createElement("a");
    link.href = url;
    link.download = "etheria-village-design.json";
    link.click();
    URL.revokeObjectURL(url);
  };

  const importLayout = async (file?: File) => {
    if (!file) return;
    try {
      const value = JSON.parse(await file.text()) as Partial<VillageLayoutData>;
      const imported = normalizeVillageLayout(value);
      changeDraft(() => imported);
      setNotice("Diseño importado como borrador. Publicalo al servidor para que aparezca en /play.");
    } catch {
      setNotice("El archivo no es un diseño de aldea válido.");
    }
  };

  useEffect(() => {
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.target instanceof HTMLInputElement || event.target instanceof HTMLTextAreaElement || event.target instanceof HTMLSelectElement) return;
      const step = event.shiftKey ? 0.025 : 0.005;
      if (!event.ctrlKey && !event.metaKey && event.key.toLowerCase() === "w") setTransformMode("translate");
      else if (!event.ctrlKey && !event.metaKey && event.key.toLowerCase() === "e") setTransformMode("rotate");
      else if (!event.ctrlKey && !event.metaKey && event.key.toLowerCase() === "r") setTransformMode("scale");
      else if (event.key === "ArrowUp") { event.preventDefault(); nudgeSelected(0, -step); }
      else if (event.key === "ArrowDown") { event.preventDefault(); nudgeSelected(0, step); }
      else if (event.key === "ArrowLeft") { event.preventDefault(); nudgeSelected(-step, 0); }
      else if (event.key === "ArrowRight") { event.preventDefault(); nudgeSelected(step, 0); }
      else if (event.key === "-") updateAnchor({ scale: Math.max(0.35, (selectedAnchor?.scale ?? 1) - 0.05) });
      else if (event.key === "=") updateAnchor({ scale: Math.min(3, (selectedAnchor?.scale ?? 1) + 0.05) });
      else if (event.key === "[") updateAnchor({ rotation: (selectedAnchor?.rotation ?? 0) - Math.PI / 12 });
      else if (event.key === "]") updateAnchor({ rotation: (selectedAnchor?.rotation ?? 0) + Math.PI / 12 });
      else if (event.key === "Delete" && (selectedDecorationIds.size || selectedDecorationId)) { event.preventDefault(); removeSelectedDecorations(); }
      else if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === "d") {
        event.preventDefault();
        if (selectedDecorationIds.size || selectedDecorationId) duplicateSelectedDecorations();
        else cloneSelectedBuilding();
      }
      else if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === "z") { event.preventDefault(); event.shiftKey ? redo() : undo(); }
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  });

  const inputClass = "w-full rounded-lg border border-white/10 bg-black/30 px-3 py-2 text-xs text-stone-100 outline-none focus:border-amber-300/50";
  const buttonClass = "etheria-editor-button inline-flex shrink-0 items-center justify-center gap-1.5 whitespace-nowrap border border-white/10 px-3 py-2 text-xs text-stone-200 transition hover:border-amber-200/30 disabled:cursor-not-allowed disabled:opacity-40";
  const lighting = activeLayout?.lighting ?? { sunIntensity: 1, ambientIntensity: 1, windowIntensity: 1, lanternIntensity: 1, shadows: true };
  const lightingPreview = activeLayout?.editor?.lightingPreview ?? "real-time";
  const lightingPreviewHour = activeLayout?.editor?.lightingPreviewHour ?? 12;
  const lightingPreviewClock = `${String(Math.floor(lightingPreviewHour)).padStart(2, "0")}:${String(Math.round((lightingPreviewHour % 1) * 60)).padStart(2, "0")}`;

  return (
    <main className="relative h-[100dvh] min-h-0 overflow-hidden bg-[#07100e] text-stone-100">
      {activeLayout && renderableBuildings.length > 0 && (
        <div className="absolute inset-0">
          <VillageThreeScene
            layout={activeLayout}
            buildings={renderableBuildings}
            cityId={designCityId}
            race={editingRaceId}
            selectedBuildingId={selectedBuilding?.id ?? null}
            onSelectBuilding={selectBuilding}
            selectedDecorationId={selectedDecorationId}
            onSelectDecoration={handleDecorationSelect}
            onDecorationPositionChange={handleDecorationPositionChange}
            editorMode
            editorTransformMode={transformMode}
            editorTool={panel === "roads" ? "roads" : panel === "decorations" ? "decorations" : panel === "terrain" ? "terrain" : "buildings"}
            showEditorGrid={activeLayout.editor?.showGrid ?? true}
            showEditorSafeAreas={activeLayout.editor?.showSafeAreas ?? true}
            snapEditorToGrid={activeLayout.editor?.snapToGrid ?? false}
            editorLayerVisibility={{
              buildings: activeLayout.editor?.layers?.buildings !== false,
              roads: activeLayout.editor?.layers?.roads !== false,
              decorations: activeLayout.editor?.layers?.decorations !== false,
              terrain: activeLayout.editor?.layers?.terrain !== false,
              lighting: activeLayout.editor?.layers?.lighting !== false,
            }}
            cameraPreset={cameraPreset}
            onAnchorChange={handleAnchorChange}
            onEditorGroundClick={handleGroundClick}
            editorBrushActive={panel === "terrain" || (panel === "decorations" && decorationBrush)}
            onEditorBrushStroke={handleBrushStroke}
            onRoadPointChange={handleRoadPointChange}
          />
        </div>
      )}
      {activeLayout && loadingLiveBuildings && <div className="absolute inset-0 z-10 flex items-center justify-center bg-[#07100e]/45 text-center text-sm text-amber-100"><div><p className="font-serif text-lg">Cargando tu ciudad</p><p className="mt-1 text-xs text-stone-400">Esperando los edificios reales antes de habilitar la edición.</p></div></div>}

      <header className="pointer-events-none absolute inset-x-0 top-0 z-20 flex items-start justify-between gap-3 p-3 sm:p-4">
        <div className="etheria-editor-panel pointer-events-auto flex min-w-0 items-center gap-2 rounded-2xl border border-amber-100/15 bg-[#09120fee] p-2 shadow-xl backdrop-blur-xl">
          <button onClick={onBackToGallery} className={buttonClass}><ArrowLeft size={14} /> Catálogo 3D</button>
          <div className="hidden min-w-0 sm:block">
            <p className="text-[9px] uppercase tracking-[0.23em] text-amber-300/60">Mesa de diseño</p>
            <h1 className="truncate font-serif text-sm text-amber-100">Aldea 3D</h1>
          </div>
        </div>
        <div className="etheria-editor-panel pointer-events-auto flex max-w-[calc(100vw-180px)] flex-nowrap justify-start gap-1.5 overflow-x-auto overscroll-x-contain rounded-2xl border border-amber-100/15 bg-[#09120fee] p-2 shadow-xl backdrop-blur-xl [scrollbar-width:none] 2xl:max-w-none 2xl:overflow-visible">
          <div className="mr-1 flex shrink-0 gap-1">
            {([["list", "Lista"], ["inspector", "Inspector"], ["scene", "Escena"]] as const).map(([value, label]) => { const Icon = value === "list" ? List : value === "inspector" ? SlidersHorizontal : Box; return <button key={value} onClick={() => setMobilePanel(value)} className={`etheria-editor-button inline-flex shrink-0 items-center gap-1.5 whitespace-nowrap px-2 py-2 text-[10px] ${mobilePanel === value ? "text-amber-100" : "text-stone-400"}`}><Icon size={13} />{label}</button>; })}
          </div>
          <button onClick={undo} className={buttonClass} title="Ctrl+Z"><Undo2 size={14} /> Deshacer</button>
          <button onClick={redo} className={buttonClass} title="Ctrl+Shift+Z"><Redo2 size={14} /> Rehacer</button>
          <button onClick={() => importRef.current?.click()} className={buttonClass}><Upload size={14} /> Importar</button>
          <input ref={importRef} type="file" accept="application/json,.json" className="hidden" onChange={(event) => { void importLayout(event.currentTarget.files?.[0]); event.currentTarget.value = ""; }} />
          <button onClick={exportLayout} className={buttonClass}><Download size={14} /> Exportar JSON</button>
          <button onClick={saveLocalDraft} disabled={!activeLayout} className={buttonClass}><Save size={14} /> Guardar borrador</button>
          <button onClick={() => { historyRef.current = []; redoRef.current = []; const restored = data ? cloneLayout(data) : null; draftRef.current = restored; setDraft(restored); setHasUnpublishedChanges(false); setNotice("Borrador descartado. Se recuperó la versión del servidor."); }} disabled={!data} className={buttonClass}><RotateCcw size={14} /> Descartar</button>
          <select value={selectedVersion} onChange={(event) => setSelectedVersion(event.target.value)} className={`${inputClass} w-auto max-w-44`} aria-label="Versión guardada">
            <option value="">Versiones guardadas ({versions.length})</option>
            {versions.map((version) => <option key={version.id} value={version.id}>Rev. {version.revision} · {new Date(version.createdAt).toLocaleString()}</option>)}
          </select>
          <button onClick={restoreVersion} disabled={!selectedVersion || versionBusy} className={buttonClass}><RotateCcw size={14} />{versionBusy ? "Restaurando…" : "Restaurar versión"}</button>
          <span className={`hidden shrink-0 self-center rounded-lg border px-2 py-1 text-[9px] sm:inline ${hasUnpublishedChanges ? "border-amber-200/30 bg-amber-200/10 text-amber-100" : "border-emerald-200/20 bg-emerald-200/5 text-emerald-100/70"}`} title="/play muestra la revisión publicada en el servidor; el borrador del navegador se conserva aparte.">
            Servidor r{data?.revision ?? 0} · {hasUnpublishedChanges ? "sin publicar" : "al día"}
          </span>
          <button onClick={handleSave} disabled={!activeLayout || saveMutation.isPending || hasIncompleteRoad || loadingLiveBuildings || cityContextMismatch} title="Publica la composición compartida que consume /play" className="etheria-editor-button inline-flex items-center justify-center gap-1.5 border border-amber-200/40 px-4 py-2 text-xs font-semibold text-amber-100 disabled:opacity-40">
            <Send size={14} /> {saveMutation.isPending ? "Publicando…" : "Publicar aldea"}
          </button>
        </div>
      </header>

      <aside className={`etheria-editor-panel absolute bottom-20 left-3 right-3 top-auto z-20 ${mobilePanel === "list" ? "flex" : "hidden"} h-[min(44vh,420px)] w-auto flex-col overflow-hidden rounded-2xl border border-amber-100/15 bg-[#09120fee] shadow-2xl backdrop-blur-xl 2xl:bottom-4 2xl:left-4 2xl:right-auto 2xl:top-[82px] 2xl:h-auto 2xl:w-[360px]`}>
        <div className="border-b border-white/10 p-3">
          <p className="text-[9px] uppercase tracking-[0.24em] text-amber-300/60">Constructor visual</p>
          <div className="mt-2 grid grid-cols-2 gap-1 rounded-xl bg-black/30 p-1">
            {([["buildings", "Edificios"], ["roads", "Caminos"], ["decorations", "Decoración"], ["terrain", "Terreno"], ["perimeter", "Muralla"]] as const).map(([value, label]) => {
              const Icon = EDITOR_PANEL_ICONS[value];
              return <button key={value} onClick={() => { setPanel(value); if (value !== "roads") setRoadDrawing(false); }} className={`etheria-editor-button inline-flex items-center justify-center gap-1.5 px-2 py-2 text-[10px] transition ${panel === value ? "text-amber-100" : "text-stone-400 hover:text-stone-200"}`}><Icon size={13} />{label}</button>;
            })}
          </div>
        </div>

        <div className="min-h-0 flex-1 overflow-y-auto p-3">
          {panel === "buildings" && (
            <div className="space-y-3">
              <div className="flex items-center justify-between">
                <h2 className="font-serif text-sm text-amber-100">Edificios de la aldea</h2>
                <span className="text-[10px] text-stone-500">{renderableBuildings.length}</span>
              </div>
              {usingReferenceBuildings && <p className="rounded-lg border border-amber-200/15 bg-amber-200/[0.05] px-2.5 py-2 text-[10px] leading-4 text-amber-100/80">{cityError ? "No se pudo leer tu ciudad; esta plantilla puede diferir de /play y no se puede publicar para esa ciudad." : "Sin partida activa: estás viendo la plantilla de referencia, no los edificios de /play."}</p>}
              <div className="space-y-2 rounded-xl border border-amber-200/15 bg-amber-200/[0.035] p-2.5">
                <label className="block space-y-1 text-[10px] text-stone-400">Distribución inicial
                  <select value={villagePreset} onChange={(event) => setVillagePreset(event.target.value as typeof villagePreset)} className={inputClass}>
                    <option value="compact">Medieval compacta</option><option value="wide">Aldea extendida</option>
                  </select>
                </label>
                <label className="block space-y-1 text-[10px] text-stone-400">Semilla de decoración
                  <input type="number" value={villageSeed} onChange={(event) => setVillageSeed(Number(event.target.value) || 0)} className={inputClass} />
                </label>
                <button onClick={generateBase} className={`${buttonClass} w-full border-amber-200/20 text-amber-100`}>✦ Generar distribución base</button>
                <p className="text-[9px] leading-4 text-stone-500">Coloca edificios en anillos alrededor del ayuntamiento y agrega decoración inicial. Deshacer recupera el diseño anterior.</p>
              </div>
              <div className="grid grid-cols-[1fr_auto] gap-2">
                <select value={planningBuildingType} onChange={(event) => setPlanningBuildingType(event.target.value as BuildingType)} className={inputClass} aria-label="Tipo de edificio de planificación">
                  {Object.entries(BUILDING_NAMES).map(([type, name]) => <option key={type} value={type}>{t(name)}</option>)}
                </select>
                <button onClick={addPlanningBuilding} className={buttonClass}>＋ Agregar</button>
              </div>
              {collisionWarnings.length > 0 && <div className="rounded-xl border border-rose-200/20 bg-rose-300/[0.06] p-2.5 text-[9px] leading-4 text-rose-100/80">
                <span className="font-semibold">Revisá posibles solapes ({collisionWarnings.length}{collisionWarnings.length === 8 ? "+" : ""})</span>
                <span className="mt-1 block">{collisionWarnings.slice(0, 3).join(" · ")}</span>
              </div>}
              {layoutPending && <p className="text-xs text-stone-400">Cargando la distribución…</p>}
              {layoutError && <button onClick={() => refetch()} className={buttonClass}>Reintentar lectura del diseño</button>}
              {loadingLiveBuildings && <p className="rounded-xl border border-white/10 p-3 text-xs leading-5 text-stone-400">Cargando los edificios de tu ciudad…</p>}
              {!loadingLiveBuildings && !layoutPending && renderableBuildings.length === 0 && <p className="rounded-xl border border-white/10 p-3 text-xs leading-5 text-stone-400">No hay edificios disponibles para mostrar.</p>}
              <div className="space-y-1.5">
                {renderableBuildings.map((building) => {
                  const key = getVillageTileKey(building.positionX, building.positionY);
                  const isSelected = selectedBuildingIds.has(building.id) || selectedBuilding?.id === building.id;
                  const hasModel = Boolean(activeLayout?.modelSelectionsByLevel?.[key]?.[String(getVillageVisualTier(building.level))] ?? activeLayout?.modelSelections?.[key]);
                  return <button key={building.id} onClick={(event) => selectBuilding(building.id, event.shiftKey)} className={`flex w-full items-center gap-2 rounded-xl border p-2.5 text-left ${isSelected ? "border-amber-200/45 bg-amber-200/[0.09]" : "border-white/[0.08] bg-white/[0.025] hover:border-white/20"}`}>
                    <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-lg bg-black/30 text-lg">{hasModel ? "🏛️" : "⌂"}</span>
                    <span className="min-w-0 flex-1">
                      <span className="block truncate text-xs text-stone-100">{building.displayName}</span>
                      <span className="mt-0.5 block truncate font-mono text-[9px] text-stone-500">Nv {building.level} · {key} · {hasModel ? "modelo asignado" : "modelo del juego"}</span>
                    </span>
                    <span className="text-[9px] text-amber-200/70">›</span>
                  </button>;
                })}
              </div>
            </div>
          )}

          {panel === "roads" && (
            <div className="space-y-3">
              <div>
                <h2 className="font-serif text-sm text-amber-100">Trazado de caminos</h2>
                <p className="mt-1 text-[10px] leading-4 text-stone-400">Dibujá cada camino haciendo clic en el terreno. Queda fijo al mover edificios y podés ajustar sus puntos después.</p>
              </div>
              <label className="block space-y-1 text-[10px] text-stone-400">Tipo
                <select value={roadKind} onChange={(event) => setRoadKind(event.target.value as typeof roadKind)} className={inputClass}>
                  <option value="main">Principal</option><option value="secondary">Secundario</option><option value="trail">Sendero</option>
                </select>
              </label>
              <label className="block space-y-1 text-[10px] text-stone-400">Superficie
                <select value={roadMaterial} onChange={(event) => setRoadMaterial(event.target.value as typeof roadMaterial)} className={inputClass}>
                  <option value="dirt">Tierra compactada</option><option value="stone">Losa de piedra</option><option value="cobble">Adoquín</option>
                </select>
              </label>
              <label className="block space-y-1 text-[10px] text-stone-400">Ancho · {roadWidth.toFixed(2)}
                <input type="range" min="0.45" max="2.3" step="0.05" value={roadWidth} onChange={(event) => setRoadWidth(Number(event.target.value))} className="w-full accent-amber-300" />
              </label>
              <button onClick={addRoad} className="w-full rounded-xl border border-amber-200/30 bg-amber-200/10 px-3 py-2.5 text-xs text-amber-100">＋ Dibujar camino nuevo</button>
              {selectedRoad && <div className="rounded-xl border border-amber-200/20 bg-amber-200/[0.04] p-3">
                <div className="flex items-center justify-between gap-2">
                  <span className="text-xs text-amber-100">{selectedRoad.kind === "main" ? "Principal" : selectedRoad.kind === "trail" ? "Sendero" : "Secundario"} · {selectedRoad.points.length} puntos</span>
                  <button onClick={() => { changeDraft((layout) => ({ ...layout, roads: layout.roads.filter((road) => road.id !== selectedRoad.id) })); setSelectedRoadId(null); setRoadDrawing(false); }} className="text-xs text-rose-300">Eliminar</button>
                </div>
                <label className="mt-2 flex items-center gap-2 text-[10px] text-stone-300"><input type="checkbox" checked={Boolean(selectedRoad.locked)} onChange={(event) => changeDraft((layout) => ({ ...layout, roads: layout.roads.map((road) => road.id === selectedRoad.id ? { ...road, locked: event.target.checked } : road) }))} className="accent-amber-300" />Conservar al regenerar la aldea</label>
                <label className="mt-3 block text-[10px] text-stone-400">Ancho · {selectedRoad.width.toFixed(2)}
                  <input type="range" min="0.35" max="3" step="0.05" value={selectedRoad.width} onChange={(event) => changeDraft((layout) => ({ ...layout, roads: layout.roads.map((road) => road.id === selectedRoad.id ? { ...road, width: Number(event.target.value) } : road) }))} className="w-full accent-amber-300" />
                </label>
                <label className="mt-2 block text-[10px] text-stone-400">Superficie
                  <select value={selectedRoad.material} onChange={(event) => changeDraft((layout) => ({ ...layout, roads: layout.roads.map((road) => road.id === selectedRoad.id ? { ...road, material: event.target.value as typeof road.material } : road) }))} className={inputClass}>
                    <option value="dirt">Tierra compactada</option><option value="stone">Losa de piedra</option><option value="cobble">Adoquín</option>
                  </select>
                </label>
                <div className="mt-2 flex gap-2">
                  <button onClick={() => setRoadDrawing((value) => !value)} className={`${buttonClass} flex-1`}>{roadDrawing ? "Terminar trazado" : "Continuar dibujando"}</button>
                  <button onClick={() => changeDraft((layout) => ({ ...layout, roads: layout.roads.map((road) => road.id === selectedRoad.id ? { ...road, points: road.points.slice(0, -1) } : road) }))} disabled={!selectedRoad.points.length} className={buttonClass}>Deshacer punto</button>
                </div>
              </div>}
              {activeLayout?.roads.map((road) => <button key={road.id} onClick={() => { setSelectedRoadId(road.id); setRoadDrawing(false); }} className={`w-full rounded-lg border px-3 py-2 text-left text-[10px] ${selectedRoadId === road.id ? "border-amber-200/40 text-amber-100" : "border-white/10 text-stone-400"}`}>{road.kind} · {road.points.length} puntos · ancho {road.width.toFixed(1)}</button>)}
              {hasIncompleteRoad && <p className="text-[10px] text-amber-200/80">Cada camino necesita al menos dos puntos antes de guardar.</p>}
            </div>
          )}

          {panel === "terrain" && activeLayout && (
            <div className="space-y-3">
              <div>
                <h2 className="font-serif text-sm text-amber-100">Terreno y materiales</h2>
                <p className="mt-1 text-[10px] leading-4 text-stone-400">Pintá el suelo o esculpí colinas y zonas planas. Cada clic aplica un pincel suave; deshacer recupera el trazo.</p>
              </div>
              <label className="block space-y-1 text-[10px] text-stone-400">Herramienta
                <select value={terrainMode} onChange={(event) => setTerrainMode(event.target.value as TerrainMode)} className={inputClass}>
                  <option value="raise">Elevar</option><option value="lower">Bajar</option><option value="smooth">Suavizar</option><option value="flatten">Aplanar</option><option value="paint">Pintar material</option>
                </select>
              </label>
              {terrainMode === "paint" && <label className="block space-y-1 text-[10px] text-stone-400">Material del pincel
                <select value={terrainMaterial} onChange={(event) => setTerrainMaterial(event.target.value as VillageTerrainMaterial)} className={inputClass}>
                  {VILLAGE_TERRAIN_MATERIALS.map((material) => <option key={material} value={material}>{({ grass: "Pasto", dirt: "Tierra", stone: "Piedra", mud: "Barro", cobble: "Adoquín" })[material]}</option>)}
                </select>
              </label>}
              <label className="block text-[10px] text-stone-400">Radio del pincel · {terrainRadius.toFixed(1)} m
                <input type="range" min="1" max="9" step="0.25" value={terrainRadius} onChange={(event) => setTerrainRadius(Number(event.target.value))} className="w-full accent-amber-300" />
              </label>
              {terrainMode !== "paint" && <label className="block text-[10px] text-stone-400">Intensidad · {terrainStrength.toFixed(2)}
                <input type="range" min="0.04" max="0.5" step="0.02" value={terrainStrength} onChange={(event) => setTerrainStrength(Number(event.target.value))} className="w-full accent-amber-300" />
              </label>}
              <div className="rounded-xl border border-sky-200/15 bg-sky-200/[0.035] p-3 text-[10px] leading-4 text-sky-100/75">Los caminos, edificios y la muralla siguen la altura editada. El mapa usa 33 × 33 muestras para mantener un borrador liviano.</div>
            </div>
          )}

          {panel === "decorations" && (
            <div className="space-y-3">
              <h2 className="font-serif text-sm text-amber-100">Objetos y vegetación</h2>
              <p className="text-[10px] leading-4 text-stone-400">Elegí un elemento y colocá instancias con clic sobre el terreno.</p>
              <label className="block space-y-1 text-[10px] text-stone-400">Elemento
                <select value={decorationAsset} onChange={(event) => setDecorationAsset(event.target.value as VillageDecorationAsset)} className={inputClass}>
                  {DECORATION_ASSETS.map((asset) => <option key={asset} value={asset}>{DECORATION_LABELS[asset]}</option>)}
                </select>
              </label>
              <div className="grid grid-cols-3 gap-1 rounded-xl border border-white/10 bg-black/25 p-1" aria-label="Herramienta de transformación">
                {([["translate", "Mover (W)"], ["rotate", "Girar (E)"], ["scale", "Escalar (R)"]] as const).map(([mode, label]) => { const Icon = TRANSFORM_ICONS[mode]; return <button key={mode} type="button" onClick={() => setTransformMode(mode)} className={`etheria-editor-button inline-flex items-center justify-center gap-1 px-2 py-2 text-[9px] ${transformMode === mode ? "text-amber-100" : "text-stone-400 hover:text-stone-200"}`}><Icon size={12} />{label}</button>; })}
              </div>
              <p className="text-[9px] leading-4 text-stone-500">Arrastrá en la escena: mover desplaza, girar usa el movimiento horizontal y escalar el vertical.</p>
              <div className="space-y-2 rounded-xl border border-sky-200/15 bg-sky-200/[0.035] p-2.5">
                <h3 className="text-[9px] uppercase tracking-wider text-sky-100/80">Prefabs de decoración</h3>
                <div className="grid grid-cols-[1fr_auto] gap-1.5">
                  <input value={prefabName} onChange={(event) => setPrefabName(event.target.value)} maxLength={80} placeholder="Nombre del prefab" className={inputClass} />
                  <button type="button" onClick={() => void saveSelectedPrefab()} disabled={prefabLoading || !(selectedDecorationIds.size || selectedDecorationId)} className={buttonClass}>Guardar selección</button>
                </div>
                {prefabLoading && <p className="text-[9px] text-stone-500">Cargando prefabs…</p>}
                {!prefabLoading && !prefabs.length && <p className="text-[9px] text-stone-500">Seleccioná objetos y guardalos como un conjunto reutilizable.</p>}
                <div className="space-y-1">
                  {prefabs.map((prefab) => <div key={prefab.id} className={`flex items-center gap-1 rounded-lg border p-1 ${activePrefabId === prefab.id ? "border-sky-200/40 bg-sky-200/[0.06]" : "border-white/10"}`}>
                    <button type="button" onClick={() => { setActivePrefabId(activePrefabId === prefab.id ? "" : prefab.id); setDecorationBrush(false); }} className="min-w-0 flex-1 truncate px-1.5 py-1 text-left text-[10px] text-stone-200">{prefab.name} <span className="text-stone-500">· {prefab.objects.length}</span></button>
                    <button type="button" onClick={() => void deletePrefab(prefab.id)} title="Eliminar prefab" aria-label="Eliminar prefab" className="px-1 text-rose-300"><Trash2 size={13} /></button>
                  </div>)}
                </div>
                {activePrefab && <p className="text-[9px] leading-4 text-sky-100/75">Prefab «{activePrefab.name}» activo. Hacé clic en el terreno para colocarlo.</p>}
              </div>
              <label className="flex items-center justify-between rounded-xl border border-white/10 bg-white/[0.03] p-3 text-xs">Pincel de dispersión
                <input type="checkbox" checked={decorationBrush} onChange={(event) => setDecorationBrush(event.target.checked)} className="accent-amber-300" />
              </label>
              {decorationBrush && <>
                <label className="block text-[10px] text-stone-400">Radio · {decorationRadius.toFixed(1)} m
                  <input type="range" min="1" max="9" step="0.25" value={decorationRadius} onChange={(event) => setDecorationRadius(Number(event.target.value))} className="w-full accent-amber-300" />
                </label>
                <label className="block text-[10px] text-stone-400">Elementos por clic · {decorationDensity}
                  <input type="range" min="2" max="16" step="1" value={decorationDensity} onChange={(event) => setDecorationDensity(Number(event.target.value))} className="w-full accent-amber-300" />
                </label>
              </>}
              <div className="rounded-xl border border-emerald-200/20 bg-emerald-200/[0.04] p-3 text-[10px] leading-4 text-emerald-100/80">{decorationBrush ? "Desactivá el pincel para seleccionar y mover elementos." : "Arrastrá una decoración o farola directamente en la escena."} {activePrefab ? "Hacé clic para colocar el prefab activo." : "Hacé clic en el terreno para agregar el elemento elegido."} Las decoraciones automáticas se vuelven editables al seleccionarlas.</div>
              <div className="space-y-1.5">
                <p className="text-[9px] uppercase tracking-wider text-stone-500">Farolas · arrastrá para mover</p>
                {NIGHT_LAMP_OFFSETS.map((_, index) => {
                  const id = `night-lamp-${index}`;
                  const point = activeLayout ? activeLayout.editor?.lampPositions?.[id] ?? defaultNightLampPoint(id, activeLayout, renderableBuildings) : null;
                  return <button key={id} type="button" aria-pressed={selectedDecorationId === id} onClick={(event) => handleDecorationSelect({ id, additive: event.shiftKey })} className={`flex w-full items-center justify-between rounded-lg border px-2.5 py-2 text-left text-xs ${selectedDecorationId === id ? "border-amber-200/40 bg-amber-200/[0.06] text-amber-100" : "border-white/10 text-stone-300 hover:border-amber-200/25"}`}>
                    <span>🏮 Farola {index + 1}</span><span className="text-[9px] text-stone-500">{point ? `${point.x.toFixed(2)}, ${point.z.toFixed(2)}` : "—"}</span>
                  </button>;
                })}
              </div>
              <div className="space-y-1.5">
                <p className="text-[9px] uppercase tracking-wider text-stone-500">Otras decoraciones</p>
                {activeLayout?.decorations.map((item) => <div key={item.id} className={`flex items-center gap-2 rounded-lg border p-2 ${selectedDecorationId === item.id ? "border-amber-200/40" : "border-white/10"}`}>
                  <button onClick={(event) => handleDecorationSelect({ id: item.id, asset: item.asset, point: { x: item.x, z: item.z }, scale: item.scale, rotation: item.rotation, additive: event.shiftKey })} className="min-w-0 flex-1 text-left text-xs text-stone-200">{DECORATION_LABELS[item.asset]} <span className="text-[9px] text-stone-500">· {item.x.toFixed(2)}, {item.z.toFixed(2)}</span></button>
                  <button type="button" aria-label={item.locked ? "Desbloquear decoración" : "Conservar decoración al regenerar"} title={item.locked ? "Desbloquear al regenerar" : "Conservar al regenerar"} onClick={() => changeDraft((layout) => ({ ...layout, decorations: layout.decorations.map((decoration) => decoration.id === item.id ? { ...decoration, locked: !item.locked } : decoration) }))} className={`px-1 ${item.locked ? "text-amber-200" : "text-stone-500"}`}>{item.locked ? "🔒" : "◇"}</button>
                  <button onClick={() => removeDecoration(item.id)} className="px-1 text-rose-300">×</button>
                </div>)}
                {!activeLayout?.decorations.length && <p className="text-[10px] text-stone-500">Todavía no hay objetos manuales.</p>}
              </div>
              {selectedDecoration && <div className="space-y-2">
                <div className="flex items-center justify-between"><span className="text-[10px] text-amber-100">{selectedDecoration.id.startsWith("generated-") ? "Objeto generado" : "Objeto manual"}</span><button type="button" onClick={() => removeDecoration(selectedDecoration.id)} className="text-[10px] text-rose-300">Eliminar objeto</button></div>
                <div className="grid grid-cols-2 gap-2">
                  <label className="text-[9px] text-stone-500">X
                    <input type="number" min="0" max="1" step="0.005" value={selectedDecoration.x.toFixed(3)} onChange={(event) => changeDraft((layout) => ({ ...layout, decorations: layout.decorations.map((item) => item.id === selectedDecoration.id ? { ...item, x: Math.max(0, Math.min(1, Number(event.target.value))) } : item) }))} className={inputClass} />
                  </label>
                  <label className="text-[9px] text-stone-500">Z
                    <input type="number" min="0" max="1" step="0.005" value={selectedDecoration.z.toFixed(3)} onChange={(event) => changeDraft((layout) => ({ ...layout, decorations: layout.decorations.map((item) => item.id === selectedDecoration.id ? { ...item, z: Math.max(0, Math.min(1, Number(event.target.value))) } : item) }))} className={inputClass} />
                  </label>
                </div>
                <label className="block text-[10px] text-stone-400">Tamaño · {selectedDecoration.scale.toFixed(2)}
                  <input type="range" min="0.25" max="2.5" step="0.05" value={selectedDecoration.scale} onChange={(event) => changeDraft((layout) => ({ ...layout, decorations: layout.decorations.map((item) => item.id === selectedDecoration.id ? { ...item, scale: Number(event.target.value) } : item) }))} className="w-full accent-amber-300" />
                </label>
                <div className="flex items-center gap-2 text-[10px] text-stone-400">
                  <span className="flex-1">Giro · {Math.round(selectedDecoration.rotation * 180 / Math.PI)}°</span>
                  <button onClick={() => changeDraft((layout) => ({ ...layout, decorations: layout.decorations.map((item) => item.id === selectedDecoration.id ? { ...item, rotation: item.rotation - Math.PI / 12 } : item) }))} className={buttonClass}>↶</button>
                  <button onClick={() => changeDraft((layout) => ({ ...layout, decorations: layout.decorations.map((item) => item.id === selectedDecoration.id ? { ...item, rotation: item.rotation + Math.PI / 12 } : item) }))} className={buttonClass}>↷</button>
                </div>
              </div>}
              {selectedLampId && selectedLampPosition && <div className="space-y-2 rounded-xl border border-amber-200/15 bg-amber-200/[0.035] p-3">
                <div className="flex items-center justify-between"><h3 className="text-[10px] uppercase tracking-wider text-amber-100/80">Farola seleccionada</h3><button type="button" onClick={() => updateSelectedLampPosition(defaultNightLampPoint(selectedLampId, activeLayout!, renderableBuildings))} className="text-[9px] text-stone-400 hover:text-amber-100">Restablecer</button></div>
                <div className="grid grid-cols-2 gap-2">
                  <label className="text-[9px] text-stone-500">X
                    <input type="number" min="0" max="1" step="0.005" value={selectedLampPosition.x.toFixed(3)} onChange={(event) => updateSelectedLampPosition({ ...selectedLampPosition, x: Math.max(0, Math.min(1, Number(event.target.value))) })} className={inputClass} />
                  </label>
                  <label className="text-[9px] text-stone-500">Z
                    <input type="number" min="0" max="1" step="0.005" value={selectedLampPosition.z.toFixed(3)} onChange={(event) => updateSelectedLampPosition({ ...selectedLampPosition, z: Math.max(0, Math.min(1, Number(event.target.value))) })} className={inputClass} />
                  </label>
                </div>
                {selectedLampTransform && <>
                  <label className="block text-[9px] text-stone-400">Tamaño · {selectedLampTransform.scale.toFixed(2)}×
                    <input type="range" min="0.25" max="3" step="0.05" value={selectedLampTransform.scale} onChange={(event) => updateSelectedLampTransform({ scale: Number(event.target.value) })} className="w-full accent-amber-300" />
                  </label>
                  <div className="flex items-center gap-2 text-[9px] text-stone-400"><span className="flex-1">Giro · {Math.round(selectedLampTransform.rotation * 180 / Math.PI)}°</span><button type="button" onClick={() => updateSelectedLampTransform({ rotation: selectedLampTransform.rotation - Math.PI / 12 })} className={buttonClass}>↶</button><button type="button" onClick={() => updateSelectedLampTransform({ rotation: selectedLampTransform.rotation + Math.PI / 12 })} className={buttonClass}>↷</button></div>
                </>}
              </div>}
            </div>
          )}

          {panel === "perimeter" && activeLayout && (
            <div className="space-y-4">
              <div>
                <h2 className="font-serif text-sm text-amber-100">Muralla</h2>
                <p className="mt-1 text-[10px] leading-4 text-stone-400">Ajustá la protección del perímetro de la aldea.</p>
              </div>
              <label className="flex items-center justify-between rounded-xl border border-white/10 bg-white/[0.03] p-3 text-xs">Muralla
                <input type="checkbox" checked={activeLayout.wall.enabled} onChange={(event) => changeDraft((layout) => ({ ...layout, wall: { ...layout.wall, enabled: event.target.checked } }))} className="accent-amber-300" />
              </label>
              <label className="block text-[10px] text-stone-400">Ancho · {(activeLayout.wall.width ?? VILLAGE_LAYOUT_WORLD_WIDTH * 0.78).toFixed(1)} m
                <input type="range" min="8" max={VILLAGE_LAYOUT_WORLD_WIDTH - activeLayout.wall.clearanceX * 2} step="0.1" value={activeLayout.wall.width ?? VILLAGE_LAYOUT_WORLD_WIDTH * 0.78} onChange={(event) => changeDraft((layout) => ({ ...layout, wall: { ...layout.wall, width: Number(event.target.value) } }))} className="w-full accent-amber-300" />
              </label>
              <label className="block text-[10px] text-stone-400">Profundidad · {(activeLayout.wall.depth ?? VILLAGE_LAYOUT_WORLD_DEPTH * 0.78).toFixed(1)} m
                <input type="range" min="6" max={VILLAGE_LAYOUT_WORLD_DEPTH - activeLayout.wall.clearanceZ * 2} step="0.1" value={activeLayout.wall.depth ?? VILLAGE_LAYOUT_WORLD_DEPTH * 0.78} onChange={(event) => changeDraft((layout) => ({ ...layout, wall: { ...layout.wall, depth: Number(event.target.value) } }))} className="w-full accent-amber-300" />
              </label>
              <label className="block text-[10px] text-stone-400">Separación horizontal · {activeLayout.wall.clearanceX.toFixed(1)}
                <input type="range" min="0.75" max="6" step="0.1" value={activeLayout.wall.clearanceX} onChange={(event) => changeDraft((layout) => ({ ...layout, wall: { ...layout.wall, clearanceX: Number(event.target.value) } }))} className="w-full accent-amber-300" />
              </label>
              <label className="block text-[10px] text-stone-400">Separación vertical · {activeLayout.wall.clearanceZ.toFixed(1)}
                <input type="range" min="0.75" max="6" step="0.1" value={activeLayout.wall.clearanceZ} onChange={(event) => changeDraft((layout) => ({ ...layout, wall: { ...layout.wall, clearanceZ: Number(event.target.value) } }))} className="w-full accent-amber-300" />
              </label>
              <label className="block space-y-1 text-[10px] text-stone-400">Entrada
                <select value={activeLayout.wall.gateSide} onChange={(event) => changeDraft((layout) => ({ ...layout, wall: { ...layout.wall, gateSide: event.target.value as VillageLayoutData["wall"]["gateSide"] } }))} className={inputClass}>
                  <option value="north">Norte</option><option value="south">Sur</option><option value="east">Este</option><option value="west">Oeste</option>
                </select>
              </label>
              <div className="grid grid-cols-2 gap-2 text-[10px]">
                {([["showGrid", "Cuadrícula"], ["showSafeAreas", "Áreas seguras"], ["snapToGrid", "Ajustar a cuadrícula"]] as const).map(([key, label]) => <label key={key} className="flex items-center gap-2 rounded-lg border border-white/10 p-2"><input type="checkbox" checked={activeLayout.editor?.[key] ?? false} onChange={(event) => changeDraft((layout) => ({ ...layout, editor: { ...(layout.editor ?? {}), [key]: event.target.checked } }))} className="accent-amber-300" />{label}</label>)}
              </div>
              <div className="space-y-1.5 rounded-xl border border-white/10 bg-black/20 p-2.5 text-[10px]">
                <p className="text-[9px] uppercase tracking-wider text-stone-500">Ajuste inteligente</p>
                {([["snapToRoads", "Caminos"], ["snapToBuildings", "Edificios"], ["snapToObjects", "Decoración"]] as const).map(([key, label]) => <label key={key} className="flex items-center justify-between text-stone-300"><span>Acercar a {label.toLowerCase()}</span><input type="checkbox" checked={activeLayout.editor?.[key] ?? true} onChange={(event) => changeDraft((layout) => ({ ...layout, editor: { ...(layout.editor ?? {}), [key]: event.target.checked } }))} className="accent-amber-300" /></label>)}
              </div>
            </div>
          )}
        </div>

        <div className="border-t border-white/10 p-3 text-[9px] text-stone-500">
          {activeLayout ? <>
            <span>{Math.max(0, renderableBuildings.length - planningBuildingCount)} edificios de partida · {planningBuildingCount} vistas de planificación · {modelSelectionCount} modelos elegidos · {activeLayout.roads.length} caminos</span>
            {planningBuildingCount > 0 && <span className="mt-1 block text-amber-200/80">Las vistas de planificación no aparecen en /play hasta que esos edificios existan en la partida.</span>}
          </> : layoutPending ? "Leyendo diseño…" : "No se pudo cargar el diseño"}
          {assetLoading && <span className="ml-2 text-amber-200/70">· cargando catálogo</span>}
          {assetError && <span className="mt-1 block text-rose-300">{assetError}</span>}
        </div>
      </aside>

      <aside className={`etheria-editor-panel absolute bottom-20 left-3 right-3 top-auto z-20 ${mobilePanel === "inspector" ? "flex" : "hidden"} h-[min(44vh,420px)] w-auto flex-col overflow-hidden rounded-2xl border border-amber-100/15 bg-[#09120fee] shadow-2xl backdrop-blur-xl 2xl:bottom-4 2xl:left-auto 2xl:right-4 2xl:top-[82px] 2xl:h-auto 2xl:w-[360px]`}>
        <div className="border-b border-white/10 p-3">
          <p className="text-[9px] uppercase tracking-[0.24em] text-amber-300/60">Inspector</p>
          <h2 className="mt-1 truncate font-serif text-sm text-amber-100">{selectedBuilding?.displayName ?? (selectedDecoration ? DECORATION_LABELS[selectedDecoration.asset] : selectedLampId ? "Farola" : "Seleccioná un objeto")}</h2>
          {selectedBuilding && <p className="mt-1 text-[10px] text-stone-500">Nivel {selectedBuilding.level} · {selectedBuilding.type} · casilla {selectedKey}</p>}
          {(selectedBuilding || selectedDecoration || selectedLampId) && <div className="mt-2 grid grid-cols-3 gap-1">
            {([["translate", "Mover (W)"], ["rotate", "Girar (E)"], ["scale", "Escalar (R)"]] as const).map(([mode, label]) => { const Icon = TRANSFORM_ICONS[mode]; return <button key={mode} type="button" onClick={() => setTransformMode(mode)} className={`etheria-editor-button inline-flex items-center justify-center gap-1 px-2 py-1.5 text-[9px] ${transformMode === mode ? "text-amber-100" : "text-stone-400"}`}><Icon size={12} />{label}</button>; })}
          </div>}
        </div>
        <div className="min-h-0 flex-1 space-y-4 overflow-y-auto p-3">
          {activeLayout && <section className="space-y-3 rounded-xl border border-sky-200/15 bg-sky-200/[0.035] p-3">
            <div className="flex items-center justify-between gap-2">
              <div><h3 className="text-[10px] uppercase tracking-wider text-sky-100/85">Iluminación y horario</h3><p className="mt-1 text-[9px] text-stone-500">Vista previa del editor · {lightingPreview === "real-time" ? "hora local" : lightingPreview === "day" ? "día" : lightingPreview === "night" ? "noche" : lightingPreviewClock}</p></div>
              <span className="text-sky-200" aria-hidden="true">{lightingPreview === "night" || (lightingPreview === "custom" && (lightingPreviewHour < 6 || lightingPreviewHour >= 19)) ? <Moon size={17} /> : <Sun size={17} />}</span>
            </div>
            <div className="grid grid-cols-3 gap-1">
              {([["real-time", "Hora real"], ["day", "Día"], ["night", "Noche"]] as const).map(([mode, label]) => { const Icon = mode === "real-time" ? Clock : mode === "day" ? Sun : Moon; return <button key={mode} type="button" onClick={() => changeDraft((layout) => ({ ...layout, editor: { ...(layout.editor ?? {}), lightingPreview: mode } }))}
                className={`etheria-editor-button inline-flex items-center justify-center gap-1 px-2 py-1.5 text-[9px] transition ${lightingPreview === mode ? "text-sky-100" : "text-stone-400 hover:text-stone-100"}`}><Icon size={12} />{label}</button>; })}
            </div>
            <label className="block space-y-1 text-[9px] text-stone-400">Hora de la escena · {lightingPreviewClock}
              <input type="range" min="0" max="23.75" step="0.25" value={lightingPreviewHour} onChange={(event) => changeDraft((layout) => ({ ...layout, editor: { ...(layout.editor ?? {}), lightingPreview: "custom", lightingPreviewHour: Number(event.target.value) } }))} className="w-full accent-sky-300" />
            </label>
            <div className="space-y-2 border-t border-white/10 pt-2">
              <label className="block text-[9px] text-stone-400">Luz solar · {lighting.sunIntensity.toFixed(2)}×
                <input type="range" min="0" max="2" step="0.05" value={lighting.sunIntensity} onChange={(event) => changeDraft((layout) => ({ ...layout, lighting: { ...(layout.lighting ?? lighting), sunIntensity: Number(event.target.value) } }))} className="w-full accent-amber-300" />
              </label>
              <label className="block text-[9px] text-stone-400">Luz ambiental · {lighting.ambientIntensity.toFixed(2)}×
                <input type="range" min="0" max="2" step="0.05" value={lighting.ambientIntensity} onChange={(event) => changeDraft((layout) => ({ ...layout, lighting: { ...(layout.lighting ?? lighting), ambientIntensity: Number(event.target.value) } }))} className="w-full accent-amber-300" />
              </label>
              <div className="grid grid-cols-2 gap-2">
                <label className="block text-[9px] text-stone-400">Ventanas · {lighting.windowIntensity.toFixed(1)}×
                  <input type="range" min="0" max="3" step="0.1" value={lighting.windowIntensity} onChange={(event) => changeDraft((layout) => ({ ...layout, lighting: { ...(layout.lighting ?? lighting), windowIntensity: Number(event.target.value) } }))} className="w-full accent-orange-300" />
                </label>
                <label className="block text-[9px] text-stone-400">Faroles · {lighting.lanternIntensity.toFixed(1)}×
                  <input type="range" min="0" max="3" step="0.1" value={lighting.lanternIntensity} onChange={(event) => changeDraft((layout) => ({ ...layout, lighting: { ...(layout.lighting ?? lighting), lanternIntensity: Number(event.target.value) } }))} className="w-full accent-orange-300" />
                </label>
              </div>
              <label className="flex items-center gap-2 rounded-lg border border-white/10 p-2 text-[9px] text-stone-300"><input type="checkbox" checked={lighting.shadows} onChange={(event) => changeDraft((layout) => ({ ...layout, lighting: { ...(layout.lighting ?? lighting), shadows: event.target.checked } }))} className="accent-amber-300" />Sombras dinámicas</label>
            </div>
            <p className="text-[9px] leading-4 text-stone-500">El botón día/noche cambia solo la vista previa. Al jugar, el ciclo sigue la hora local real.</p>
          </section>}
          {activeLayout && <section className="space-y-2 rounded-xl border border-emerald-200/15 bg-emerald-200/[0.035] p-3">
            <div className="flex items-center justify-between">
              <h3 className="text-[10px] uppercase tracking-wider text-emerald-100/80">Personajes caminantes</h3>
              <span className="text-[10px] tabular-nums text-emerald-100">×{(activeLayout.editor?.walkerScale ?? 0.75).toFixed(2)}</span>
            </div>
            <label className="block text-[9px] text-stone-400">Escala global
              <input type="range" min="0.4" max="2" step="0.05" value={activeLayout.editor?.walkerScale ?? 0.75} onChange={(event) => changeDraft((layout) => ({ ...layout, editor: { ...(layout.editor ?? {}), walkerScale: Number(event.target.value) } }))} className="w-full accent-emerald-300" />
            </label>
            <p className="text-[9px] leading-4 text-stone-500">Ajusta el tamaño de Knight y de los aldeanos de reserva en toda la aldea.</p>
          </section>}
          {selectedBuilding && selectedAnchor && selectedKey ? <>
            <section className="space-y-2 rounded-xl border border-orange-200/15 bg-orange-200/[0.035] p-3">
              <div className="flex items-center justify-between gap-2">
                <div><h3 className="text-[10px] uppercase tracking-wider text-orange-100/85">Luces interiores</h3><p className="mt-1 text-[9px] text-stone-500">{(selectedMeta.interiorLights ?? []).length} colocadas · posiciones relativas al modelo</p></div>
                <button type="button" onClick={addInteriorLight} disabled={(selectedMeta.interiorLights ?? []).length >= 8} className={`${buttonClass} px-2 py-1.5 text-[9px]`}><Lamp size={12} /> Añadir luz</button>
              </div>
              {(selectedMeta.interiorLights ?? []).length === 0 && <p className="rounded-lg border border-white/10 p-2 text-[9px] leading-4 text-stone-500">Agregá una luz y ajustá su posición X, altura y profundidad para ubicarla dentro del edificio. Por defecto se enciende de noche.</p>}
              {(selectedMeta.interiorLights ?? []).map((light, index) => <div key={light.id} className="space-y-2 rounded-lg border border-white/10 bg-black/20 p-2">
                <div className="flex items-center justify-between">
                  <span className="text-[9px] font-medium text-orange-100">Luz {index + 1}</span>
                  <div className="flex items-center gap-2"><input type="color" aria-label={`Color de luz ${index + 1}`} value={light.color} onChange={(event) => updateInteriorLight(light.id, { color: event.target.value })} className="h-6 w-8 cursor-pointer rounded border border-white/10 bg-transparent p-0.5" />
                    <button type="button" aria-label={`Eliminar luz ${index + 1}`} onClick={() => updateSelectedMeta({ interiorLights: (selectedMeta.interiorLights ?? []).filter((item) => item.id !== light.id) })} className="text-xs text-rose-300">Eliminar</button></div>
                </div>
                <div className="grid grid-cols-3 gap-2">
                  {([["x", "X"], ["y", "Altura"], ["z", "Z"]] as const).map(([axis, label]) => <label key={axis} className="text-[8px] text-stone-500">{label} · {light[axis].toFixed(2)}
                    <input type="range" min="0" max="1" step="0.01" value={light[axis]} onChange={(event) => updateInteriorLight(light.id, { [axis]: Number(event.target.value) })} className="w-full accent-orange-300" />
                  </label>)}
                </div>
                <div className="grid grid-cols-2 gap-2">
                  <label className="text-[8px] text-stone-500">Intensidad · {light.intensity.toFixed(1)}
                    <input type="range" min="0.1" max="8" step="0.1" value={light.intensity} onChange={(event) => updateInteriorLight(light.id, { intensity: Number(event.target.value) })} className="w-full accent-orange-300" />
                  </label>
                  <label className="text-[8px] text-stone-500">Alcance · {light.distance.toFixed(0)} m
                    <input type="range" min="1" max="40" step="1" value={light.distance} onChange={(event) => updateInteriorLight(light.id, { distance: Number(event.target.value) })} className="w-full accent-orange-300" />
                  </label>
                </div>
                <label className="flex items-center gap-2 text-[8px] text-stone-400"><input type="checkbox" checked={light.alwaysOn} onChange={(event) => updateInteriorLight(light.id, { alwaysOn: event.target.checked })} className="accent-orange-300" />Encendida también de día</label>
              </div>)}
              <p className="text-[8px] leading-4 text-stone-500">Hasta 8 luces por edificio. Las luces se guardan con el diseño y se actualizan al mover sus controles.</p>
            </section>
            <section className="space-y-2">
              <div className="flex items-center justify-between"><h3 className="text-[10px] uppercase tracking-wider text-stone-400">Modelo del edificio</h3>{selectionForBuilding && <button onClick={() => chooseModel("")} className="text-[9px] text-rose-300">Quitar nivel {modelTier}</button>}</div>
              <label className="block space-y-1 text-[10px] text-stone-400">Nivel visual
                <select value={modelTier} onChange={(event) => setModelTier(Number(event.target.value))} className={inputClass}>{[1, 2, 3, 4, 5].map((tier) => <option key={tier} value={tier}>Etapa {tier}</option>)}</select>
              </label>
              <label className="block space-y-1 text-[10px] text-stone-400">Apariencia de raza
                <select value={editingRaceId} onChange={(event) => setEditingRaceId(event.target.value as RaceId)} className={inputClass}>
                  {(Object.keys(RACE_LABELS) as RaceId[]).map((race) => <option key={race} value={race}>{RACE_LABELS[race]}</option>)}
                </select>
              </label>
              <p className="text-[9px] leading-4 text-stone-500">La distribución y los caminos son compartidos; cada raza puede usar su propio modelo. Orcos conserva su paleta amarilla si no se asigna un modelo específico.</p>
              <label className="block space-y-1 text-[9px] text-stone-500"><span className="inline-flex items-center gap-1"><Search size={12} />Buscar entre todos los assets 3D</span>
                <input value={modelSearch} onChange={(event) => { setModelSearch(event.target.value); setAssetResultLimit(40); }} placeholder="Ej.: ayuntamiento, cuartel, castillo…" className={inputClass} />
              </label>
              <div className="grid grid-cols-3 gap-2">
                <label className="block space-y-1 text-[9px] text-stone-500">Categoría
                  <select value={modelCategoryFilter} onChange={(event) => { setModelCategoryFilter(event.target.value as "Todos" | AssetCategory); setAssetResultLimit(40); }} className={inputClass}>
                    <option value="Todos">Todos</option><option value="Edificios">Edificios</option><option value="Personajes">Personajes</option><option value="Naturaleza">Naturaleza</option><option value="Terreno">Terreno</option><option value="Objetos">Objetos</option>
                  </select>
                </label>
                <label className="block space-y-1 text-[9px] text-stone-500">Origen
                  <select value={modelOriginFilter} onChange={(event) => { setModelOriginFilter(event.target.value as typeof modelOriginFilter); setAssetResultLimit(40); }} className={inputClass}>
                    <option value="Todos">Todos los assets</option><option value="En juego">En juego</option><option value="Pack local">Pack local</option>
                  </select>
                </label>
                <label className="block space-y-1 text-[9px] text-stone-500">Colección
                  <select value={modelCollectionFilter} onChange={(event) => { setModelCollectionFilter(event.target.value); setAssetResultLimit(40); }} className={inputClass}>
                    <option>Todas las colecciones</option>{buildingAssetCollections.map((collection) => <option key={collection} value={collection}>{collection}</option>)}
                  </select>
                </label>
              </div>
              <div className="flex items-center justify-between gap-2 text-[9px] text-stone-500">
                <span>{assetLoading ? "Cargando biblioteca…" : `${buildingAssets.length.toLocaleString("es-AR")} assets encontrados`}</span>
                <button onClick={() => { chooseModel(""); setNotice("Se restauró el modelo automático del juego para este edificio y nivel."); }} className="text-amber-200/80 hover:text-amber-100">Usar automático</button>
              </div>
              {assetError && <p className="rounded-lg border border-rose-300/20 bg-rose-300/5 p-2 text-[9px] text-rose-200">{assetError}</p>}
              {!assetLoading && buildingAssets.length === 0 && <p className="rounded-lg border border-white/10 p-3 text-[10px] leading-4 text-stone-500">No hay modelos con esos filtros. Probá otro nombre, origen o colección.</p>}
              <div className="max-h-64 space-y-1 overflow-y-auto overscroll-contain pr-1">
                {buildingAssets.slice(0, assetResultLimit).map((asset) => {
                  const isSelected = asset.id === (selectedModelId || selectionForBuilding?.assetId);
                  const canApply = asset.format === "GLB" || asset.format === "GLTF";
                  return <button key={asset.id} type="button" onClick={() => { if (canApply) chooseModel(asset.id); }} aria-pressed={isSelected} aria-disabled={!canApply}
                    className={`w-full rounded-lg border px-2.5 py-2 text-left transition ${isSelected ? "border-amber-200/50 bg-amber-200/10" : "border-white/10 bg-black/20 hover:border-amber-200/25 hover:bg-white/[0.04]"} ${canApply ? "" : "cursor-not-allowed opacity-55"}`}>
                    <span className="flex items-start justify-between gap-2">
                      <span className="min-w-0 truncate text-[10px] text-stone-100">{asset.name}</span>
                      <span className="flex shrink-0 gap-1">
                        <span className={`rounded px-1.5 py-0.5 text-[8px] ${asset.origin === "En juego" ? "bg-emerald-300/10 text-emerald-200" : "bg-sky-300/10 text-sky-200"}`}>{asset.origin}</span>
                        {!canApply && <span className="rounded bg-stone-300/10 px-1.5 py-0.5 text-[8px] text-stone-400">Solo vista</span>}
                      </span>
                    </span>
                    <span className="mt-1 block truncate text-[8px] text-stone-500">{asset.collection} · {asset.format} · {asset.relativePath}</span>
                    {isSelected && <span className="mt-1 block text-[8px] uppercase tracking-wide text-amber-200">Seleccionado para este edificio</span>}
                  </button>;
                })}
              </div>
              {buildingAssets.length > assetResultLimit && <button type="button" onClick={() => setAssetResultLimit((limit) => limit + 40)} className={`${buttonClass} w-full`}>
                Mostrar 40 más · quedan {(buildingAssets.length - assetResultLimit).toLocaleString("es-AR")}
              </button>}
              <p className="text-[9px] leading-4 text-stone-500">La biblioteca lista todos los formatos. GLB y GLTF se pueden previsualizar, aplicar al edificio y promover al publicar; OBJ y FBX quedan disponibles para inspección en el catálogo 3D.</p>
              {selectedModel && <div className="rounded-xl border border-amber-200/15 bg-amber-200/[0.04] p-2.5">
                <p className="truncate text-xs text-amber-100">{selectedModel.name}</p>
                <p className="mt-1 truncate text-[9px] text-stone-500">{selectedModel.collection} · {selectedModel.relativePath}</p>
                {selectedModel.origin === "Pack local" && <p className="mt-1 text-[9px] text-amber-200/75">El catálogo local solo se usa en desarrollo. Al publicar, se validan y optimizan el modelo y sus dependencias, y se copian a Vercel Blob.</p>}
              </div>}
              <button onClick={applyModelToType} disabled={!selectedModel} className={`${buttonClass} w-full`}>Aplicar a todos los {selectedBuilding.displayName.toLocaleLowerCase()} · {raceLabel(editingRaceId)}</button>
            </section>

            <section className="space-y-2 border-t border-white/10 pt-3">
              <div className="flex items-center justify-between"><h3 className="text-[10px] uppercase tracking-wider text-stone-400">Posición y tamaño</h3><button onClick={() => { changeDraft((layout) => { const anchors = { ...layout.anchors }; delete anchors[selectedKey]; return { ...layout, anchors }; }); }} className="text-[9px] text-stone-400">Restablecer</button></div>
              <div className="grid grid-cols-2 gap-2">
                <label className="text-[9px] text-stone-500">X
                  <input type="number" min="0" max="1" step="0.005" value={selectedAnchor.x.toFixed(3)} onChange={(event) => updateAnchor({ x: Math.max(0, Math.min(1, Number(event.target.value))) })} className={inputClass} />
                </label>
                <label className="text-[9px] text-stone-500">Z
                  <input type="number" min="0" max="1" step="0.005" value={selectedAnchor.y.toFixed(3)} onChange={(event) => updateAnchor({ y: Math.max(0, Math.min(1, Number(event.target.value))) })} className={inputClass} />
                </label>
              </div>
              <div className="grid grid-cols-[1fr_auto] items-center gap-2">
                <label className="text-[9px] text-stone-500">Escala · {(selectedAnchor.scale ?? 1).toFixed(2)}
                  <input type="range" min="0.35" max="3" step="0.05" value={selectedAnchor.scale ?? 1} onChange={(event) => updateAnchor({ scale: Number(event.target.value) })} className="w-full accent-amber-300" />
                </label>
                <div className="flex items-center gap-1"><button onClick={() => updateAnchor({ rotation: (selectedAnchor.rotation ?? 0) - Math.PI / 12 })} className={buttonClass}>↶</button><button onClick={() => updateAnchor({ rotation: (selectedAnchor.rotation ?? 0) + Math.PI / 12 })} className={buttonClass}>↷</button></div>
              </div>
              <p className="text-[9px] text-stone-500">Giro: {Math.round(((selectedAnchor.rotation ?? 0) * 180) / Math.PI)}° · arrastrá el edificio en la escena</p>
              <div className="grid grid-cols-2 gap-2 text-[10px]">
                <label className="flex items-center gap-2 rounded-lg border border-white/10 p-2"><input type="checkbox" checked={Boolean(selectedMeta.locked)} onChange={(event) => updateSelectedMeta({ locked: event.target.checked })} className="accent-amber-300" />Bloquear</label>
                <label className="flex items-center gap-2 rounded-lg border border-white/10 p-2"><input type="checkbox" checked={Boolean(selectedMeta.hidden)} onChange={(event) => updateSelectedMeta({ hidden: event.target.checked })} className="accent-amber-300" />Ocultar</label>
              </div>
              <div className="grid grid-cols-2 gap-2">
                <label className="block space-y-1 text-[9px] text-stone-500">Cimiento
                  <select value={selectedMeta.foundation ?? "stone"} onChange={(event) => updateSelectedMeta({ foundation: event.target.value as "none" | "stone" | "wood" })} className={inputClass}>
                    <option value="none">Sin cimiento</option><option value="stone">Piedra</option><option value="wood">Madera</option>
                  </select>
                </label>
                <label className="block space-y-1 text-[9px] text-stone-500">Entrada
                  <select value={selectedMeta.entrySide ?? "south"} onChange={(event) => updateSelectedMeta({ entrySide: event.target.value as "north" | "south" | "east" | "west" })} className={inputClass}>
                    <option value="north">Norte</option><option value="south">Sur</option><option value="east">Este</option><option value="west">Oeste</option>
                  </select>
                </label>
              </div>
              <textarea value={selectedMeta.note ?? ""} onChange={(event) => updateSelectedMeta({ note: event.target.value })} placeholder="Nota de diseño para este edificio…" className={`${inputClass} min-h-16 resize-y`} />
              <div className="grid grid-cols-2 gap-2 border-t border-white/10 pt-3">
                <button onClick={cloneSelectedBuilding} className={buttonClass}>＋ Duplicar para planificar</button>
                {selectedIsVirtual && <button onClick={removeSelectedVirtualBuilding} className={`${buttonClass} text-rose-200`}>Eliminar vista previa</button>}
              </div>
              {selectedIsVirtual && <p className="text-[9px] leading-4 text-amber-100/70">Edificio visual de planificación. No crea ni mejora edificios de la partida.</p>}
            </section>
          </> : <p className="rounded-xl border border-white/10 p-3 text-xs leading-5 text-stone-400">No hay edificios disponibles para seleccionar.</p>}
        </div>
        <div className="border-t border-white/10 p-3">
          <div className="mb-2 flex items-center justify-between text-[9px] text-stone-500"><span>Vista de la aldea</span><span>rueda: zoom · cámara fija</span></div>
          <div className="grid grid-cols-2 gap-2">
            <button onClick={() => changeDraft((layout) => ({ ...layout, editor: { ...(layout.editor ?? {}), showGrid: !(layout.editor?.showGrid ?? true) } }))} className={buttonClass}>{activeLayout?.editor?.showGrid ? "Ocultar cuadrícula" : "Mostrar cuadrícula"}</button>
            <button onClick={() => changeDraft((layout) => ({ ...layout, editor: { ...(layout.editor ?? {}), snapToGrid: !layout.editor?.snapToGrid } }))} className={buttonClass}>{activeLayout?.editor?.snapToGrid ? "Ajuste activo" : "Ajustar a cuadrícula"}</button>
          </div>
          <div className="mt-2 grid grid-cols-2 gap-1.5">
            {([ ["buildings", "Edificios"], ["roads", "Caminos"], ["decorations", "Decoración"], ["terrain", "Terreno"], ["lighting", "Luces"] ] as const).map(([key, label]) => {
              const visible = activeLayout?.editor?.layers?.[key] !== false;
              return <button key={key} type="button" aria-pressed={visible} onClick={() => changeDraft((layout) => ({
                ...layout,
                editor: { ...(layout.editor ?? {}), layers: { ...(layout.editor?.layers ?? {}), [key]: !visible } },
              }))} className={`${buttonClass} text-[10px] ${visible ? "text-amber-100" : "text-stone-500 line-through"}`}>{visible ? "◉" : "○"} {label}</button>;
            })}
          </div>
          <div className="mt-2 grid grid-cols-3 gap-1">
            {([["overview", "Aldea"], ["city", "Barrio"], ["detail", "Detalle"]] as const).map(([value, label]) => <button key={value} onClick={() => { setCameraPreset(value); changeDraft((layout) => ({ ...layout, editor: { ...(layout.editor ?? {}), cameraPreset: value } })); }} className={`${buttonClass} px-1`}>{label}</button>)}
          </div>
        </div>
      </aside>

      {showSecretPrompt && <div className="absolute left-1/2 top-1/2 z-40 w-[min(420px,calc(100vw-32px))] -translate-x-1/2 -translate-y-1/2 rounded-2xl border border-amber-200/25 bg-[#0b1512] p-5 shadow-2xl">
        <button onClick={() => setShowSecretPrompt(false)} className="absolute right-3 top-3 text-stone-500">×</button>
        <h2 className="font-serif text-lg text-amber-100">{adminAction === "restore" ? "Restaurar versión del servidor" : "Publicar diseño del servidor"}</h2>
        <p className="mt-2 text-xs leading-5 text-stone-400">Esta acción requiere el secreto de administrador. El borrador local y el archivo JSON conservan los cambios.</p>
        <input type="password" value={adminSecret} onChange={(event) => setAdminSecretState(event.target.value)} placeholder="Secreto de administrador" className={`${inputClass} mt-3`} />
        <button onClick={() => { setAdminSecret(adminSecret.trim()); setShowSecretPrompt(false); window.setTimeout(adminAction === "restore" ? restoreVersion : handleSave, 0); }} className="mt-3 w-full rounded-xl border border-amber-200/35 bg-amber-200/15 px-4 py-2.5 text-xs text-amber-100">{adminAction === "restore" ? "Restaurar con este secreto" : "Publicar con este secreto"}</button>
      </div>}

      {(notice || hasIncompleteRoad) && <div className="absolute bottom-4 left-1/2 z-30 max-w-[min(560px,calc(100vw-32px))] -translate-x-1/2 rounded-xl border border-white/10 bg-[#09120fee] px-4 py-2.5 text-center text-[10px] text-amber-100/90 shadow-xl">
        {hasIncompleteRoad ? "Terminá o eliminá los caminos con menos de dos puntos antes de guardar." : notice}
        {conflictDraft && <button onClick={() => {
          const blob = new Blob([`${JSON.stringify(conflictDraft, null, 2)}\n`], { type: "application/json" });
          const url = URL.createObjectURL(blob); const link = document.createElement("a");
          link.href = url; link.download = `etheria-village-draft-conflict-${conflictDraft.revision}.json`; link.click(); URL.revokeObjectURL(url);
        }} className="ml-2 rounded-md border border-white/15 px-2 py-1 text-stone-200">Descargar mi borrador</button>}
        {conflictLayout && <button onClick={() => {
          const latest = normalizeVillageLayout(conflictLayout);
          draftRef.current = latest;
          setDraft(latest);
          setHasUnpublishedChanges(false);
          setNotice(`Se cargó la revisión ${latest.revision}. Tu borrador anterior sigue disponible para descargar o reaplicar.`);
        }} className="ml-2 rounded-md border border-amber-200/25 px-2 py-1 text-amber-100">Cargar rev. {conflictLayout.revision}</button>}
        {conflictLayout && conflictDraft && <button onClick={() => {
          const restoredDraft = normalizeVillageLayout({ ...conflictDraft, revision: conflictLayout.revision });
          draftRef.current = restoredDraft;
          setDraft(restoredDraft);
          setHasUnpublishedChanges(true);
          setNotice(`Tu borrador se reaplicó sobre la revisión ${conflictLayout.revision}. Publicalo para confirmar esos cambios.`);
        }} className="ml-2 rounded-md border border-emerald-200/25 px-2 py-1 text-emerald-100">Reaplicar mi borrador</button>}
        {notice && <button onClick={() => setNotice("")} className="ml-3 text-stone-500">×</button>}
      </div>}
      {!activeLayout && <div className="absolute inset-0 z-10 flex flex-col items-center justify-center gap-2 px-6 text-center text-sm text-stone-300">{layoutPending ? "Cargando diseño de aldea…" : <><span>No se pudo cargar el diseño de aldea.</span>{layoutError && layoutLoadError instanceof Error && <span className="max-w-lg text-xs text-amber-100/75">{layoutLoadError.message}</span>}</>}</div>}
    </main>
  );
}
