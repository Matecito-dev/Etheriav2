import { Howl, Howler } from "howler";
import type { BuildingType } from "@etheria/shared";
import { useAudioStore } from "@/stores/audioStore";

type SoundPosition = { x: number; z: number };
type ConstructionStep = "foundation" | "frame" | "structure" | "roof" | "finishing";

const CONSTRUCTION_LOOP = "/assets/audio/village/construction/construction-site.ogg";
const BUILDING_AUDIO_ROOT = "/assets/audio/village/buildings";
const CONSTRUCTION_AUDIO_ROOT = "/assets/audio/village/construction";
const MAX_SPATIAL_SFX = 3;

const BUILDING_ACCENTS: Record<BuildingType, string[]> = {
  TOWN_HALL: ["bell_01.ogg", "bell_02.ogg", "bell_03.ogg"],
  GOLD_MINE: ["stone_01.ogg", "stone_02.ogg", "stone_03.ogg", "stone_04.ogg"],
  LUMBER_MILL: ["wood_hit_01.ogg", "wood_hit_03.ogg", "wood_hit_06.ogg", "wood_hit_08.ogg"],
  QUARRY: ["stone_02.ogg", "stone_03.ogg", "stone_04.ogg"],
  FARM: ["wood_hit_01.ogg", "wood_hit_04.ogg", "wood_hit_07.ogg"],
  BARRACKS: ["metal_hit_01.ogg", "metal_hit_03.ogg", "metal_hit_05.ogg"],
  STABLE: ["wood_hit_02.ogg", "wood_hit_05.ogg", "wood_hit_09.ogg"],
  ALLIANCE_CENTER: ["bell_01.ogg", "bell_03.ogg"],
  LIBRARY: ["bell_02.ogg", "bell_03.ogg"],
  STORAGE: ["wood_hit_03.ogg", "wood_hit_05.ogg", "wood_hit_08.ogg"],
  TOWER: ["metal_hit_02.ogg", "metal_hit_04.ogg", "metal_hit_05.ogg"],
  MARKET: ["bell_01.ogg", "bell_02.ogg", "wood_hit_04.ogg"],
};

const CONSTRUCTION_VARIANTS: Record<ConstructionStep, string[]> = {
  foundation: ["stone_01.ogg", "stone_02.ogg", "stone_03.ogg", "stone_04.ogg"].map((file) => `${CONSTRUCTION_AUDIO_ROOT}/${file}`),
  frame: ["wood_hammer_01.ogg", "wood_hammer_02.ogg"].map((file) => `${CONSTRUCTION_AUDIO_ROOT}/${file}`),
  structure: ["hammer_01.ogg", "hammer_02.ogg", "hammer_03.ogg", "hammer_04.ogg"].map((file) => `${CONSTRUCTION_AUDIO_ROOT}/${file}`),
  roof: [
    `${CONSTRUCTION_AUDIO_ROOT}/hammer_02.ogg`,
    `${CONSTRUCTION_AUDIO_ROOT}/hammer_03.ogg`,
    `${BUILDING_AUDIO_ROOT}/metal_hit_01.ogg`,
    `${BUILDING_AUDIO_ROOT}/metal_hit_03.ogg`,
  ],
  finishing: ["bell_01.ogg", "bell_02.ogg", "bell_03.ogg"].map((file) => `${BUILDING_AUDIO_ROOT}/${file}`),
};

let activeScenes = 0;
let constructionLoop: Howl | null = null;
let unsubscribe: (() => void) | null = null;
let constructionPosition: SoundPosition | null = null;
let listenerPosition: SoundPosition = { x: 0, z: 0 };
let cameraZoomRatio = 1;
const effectCache = new Map<string, Howl>();
const activeSpatialEffects = new Map<string, { sound: Howl; id: number }>();

function createSpatialSound(src: string, loop = false) {
  const sound = new Howl({ src: [src], format: ["ogg"], loop, preload: true, volume: 0 });
  sound.pannerAttr({
    // Howler 2.2.4 falls back to undefined (not its documented defaults) for
    // omitted cone fields on an individual Howl. Chromium rejects those values
    // when it creates the Web Audio PannerNode.
    coneInnerAngle: 360,
    coneOuterAngle: 360,
    coneOuterGain: 0,
    panningModel: "HRTF",
    distanceModel: "inverse",
    refDistance: 5,
    maxDistance: 30,
    rolloffFactor: 0.32,
  });
  return sound;
}

function fadeLoop(sound: Howl, targetVolume: number) {
  const currentVolume = sound.volume();
  if (Math.abs(currentVolume - targetVolume) < 0.01) return;
  sound.fade(currentVolume, targetVolume, 500);
}

function ensureAudio() {
  if (typeof window === "undefined") return;
  // The village camera zooms toward a fixed target, so the listener stays at
  // the town center while construction and building sounds are positioned in-world.
  Howler.pos(0, 0, 0);
  Howler.orientation(0, 0, -1, 0, 1, 0);
  Howler.autoUnlock = true;
  constructionLoop ??= createSpatialSound(CONSTRUCTION_LOOP, true);
}

function syncVillageAudio() {
  ensureAudio();
  if (!constructionLoop) return;
  const { isUnlocked, isMuted, masterVolume, buildingVolume } = useAudioStore.getState();
  Howler.volume(masterVolume);
  Howler.mute(isMuted);

  const pageIsAudible = activeScenes > 0 && isUnlocked && !isMuted && masterVolume > 0 && !document.hidden;
  const spatialScale = 1 / cameraZoomRatio;
  if (!pageIsAudible || buildingVolume <= 0 || !constructionPosition) {
    constructionLoop.pause();
  } else {
    constructionLoop.pos(
      (constructionPosition.x - listenerPosition.x) * spatialScale,
      0,
      (constructionPosition.z - listenerPosition.z) * spatialScale,
    );
    if (!constructionLoop.playing()) {
      constructionLoop.volume(0);
      constructionLoop.play();
    }
    fadeLoop(constructionLoop, buildingVolume * 0.11);
  }
}

function onVisibilityChange() {
  if (document.hidden) {
    constructionLoop?.pause();
  } else {
    syncVillageAudio();
  }
}

function getEffect(path: string) {
  let sound = effectCache.get(path);
  if (!sound) {
    sound = createSpatialSound(path);
    effectCache.set(path, sound);
  }
  return sound;
}

function playSpatialEffect(path: string, position: SoundPosition, baseVolume: number) {
  const { isUnlocked, isMuted, masterVolume, buildingVolume } = useAudioStore.getState();
  if (
    activeScenes === 0 || !isUnlocked || isMuted || masterVolume <= 0 || buildingVolume <= 0 ||
    document.hidden || activeSpatialEffects.size >= MAX_SPATIAL_SFX
  ) return;
  if (!Number.isFinite(position.x) || !Number.isFinite(position.z)) return;

  const sound = getEffect(path);
  const id = sound.play();
  const token = `${path}:${id}`;
  activeSpatialEffects.set(token, { sound, id });
  const spatialScale = 1 / cameraZoomRatio;
  sound.pos(
    (position.x - listenerPosition.x) * spatialScale,
    0,
    (position.z - listenerPosition.z) * spatialScale,
    id,
  );
  sound.volume(baseVolume * buildingVolume * (0.88 + Math.random() * 0.12), id);
  sound.rate(0.94 + Math.random() * 0.12, id);
  sound.once("end", () => activeSpatialEffects.delete(token), id);
}

function pickVariant(variants: string[]) {
  return variants[Math.floor(Math.random() * variants.length)];
}

/** Play a quiet, positional material cue when a building is selected. */
export function playVillageBuildingAccent(type: BuildingType, position: SoundPosition) {
  const variants = BUILDING_ACCENTS[type];
  if (!variants?.length) return;
  playSpatialEffect(`${BUILDING_AUDIO_ROOT}/${pickVariant(variants)}`, position, 0.28);
}

/** Play one varied positional cue when an active building enters a new work phase. */
export function playVillageConstructionStep(step: ConstructionStep, position: SoundPosition) {
  const variants = CONSTRUCTION_VARIANTS[step];
  if (!variants?.length) return;
  playSpatialEffect(pickVariant(variants), position, step === "finishing" ? 0.34 : 0.24);
}

/** Keep one quiet construction-site layer at a time to avoid sound pile-up. */
export function updateVillageConstructionSite(position: SoundPosition | null) {
  const isSame = position && constructionPosition &&
    Math.abs(position.x - constructionPosition.x) < 0.05 && Math.abs(position.z - constructionPosition.z) < 0.05;
  if (isSame || (!position && !constructionPosition)) return;
  constructionPosition = position ? { ...position } : null;
  syncVillageAudio();
}

/** Match positional falloff to the orthographic camera's zoom-only distance. */
export function setVillageAudioZoom(relativeZoom: number) {
  cameraZoomRatio = Number.isFinite(relativeZoom) ? Math.min(2.8, Math.max(0.45, relativeZoom)) : 1;
  syncVillageAudio();
}

/** Keep positional ambience aligned with the fixed village-camera target. */
export function setVillageAudioListener(position: SoundPosition) {
  if (!Number.isFinite(position.x) || !Number.isFinite(position.z)) return;
  if (Math.abs(position.x - listenerPosition.x) < 0.01 && Math.abs(position.z - listenerPosition.z) < 0.01) return;
  listenerPosition = { ...position };
  Howler.pos(0, 0, 0);
  syncVillageAudio();
}

/** Start local village ambience and release its audio handles when the scene unmounts. */
export function startVillageAmbience() {
  if (typeof window === "undefined") return () => undefined;
  ensureAudio();
  activeScenes += 1;
  if (!unsubscribe) {
    unsubscribe = useAudioStore.subscribe(syncVillageAudio);
    document.addEventListener("visibilitychange", onVisibilityChange);
  }
  syncVillageAudio();

  let stopped = false;
  return () => {
    if (stopped) return;
    stopped = true;
    activeScenes = Math.max(0, activeScenes - 1);
    if (activeScenes === 0) {
      constructionLoop?.pause();
      for (const { sound, id } of activeSpatialEffects.values()) sound.stop(id);
      activeSpatialEffects.clear();
      effectCache.forEach((sound) => sound.unload());
      effectCache.clear();
      constructionPosition = null;
      unsubscribe?.();
      unsubscribe = null;
      document.removeEventListener("visibilitychange", onVisibilityChange);
    }
  };
}
