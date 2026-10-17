import { useAudioStore } from "@/stores/audioStore";
import { getTrackPaths, AUDIO_DELAY_MIN_MS, AUDIO_DELAY_MAX_MS } from "@/data/audioTracks";
import audioSprite from "@/data/audioSprite.json";

let ctx: AudioContext | null = null;
let gainNode: GainNode | null = null;
let masterGainNode: GainNode | null = null;
let sfxGainNodes: Record<"ui" | "building" | "units" | "combat", GainNode> | null = null;
let currentSource: AudioBufferSourceNode | null = null;
let delayTimeout: ReturnType<typeof setTimeout> | null = null;
let storeUnsubscribe: (() => void) | null = null;
let initialized = false;
let unlocked = false;
const bufferCache = new Map<string, AudioBuffer>();
const SOUND_EFFECT_GROUPS = {
  ui: "ui",
  construction: "building",
  battle: "combat",
} as const;

function randomDelay(): number {
  return AUDIO_DELAY_MIN_MS + Math.random() * (AUDIO_DELAY_MAX_MS - AUDIO_DELAY_MIN_MS);
}

function pickRandom(): string {
  const tracks = getTrackPaths();
  return tracks[Math.floor(Math.random() * tracks.length)];
}

function syncVolume() {
  if (!gainNode && !masterGainNode && !sfxGainNodes) return;
  const { masterVolume, musicVolume, uiVolume, buildingVolume, unitsVolume, combatVolume, isMuted } = useAudioStore.getState();
  if (masterGainNode) masterGainNode.gain.value = isMuted ? 0 : masterVolume;
  if (gainNode) gainNode.gain.value = musicVolume;
  if (sfxGainNodes) {
    sfxGainNodes.ui.gain.value = uiVolume;
    sfxGainNodes.building.gain.value = buildingVolume;
    sfxGainNodes.units.gain.value = unitsVolume;
    sfxGainNodes.combat.gain.value = combatVolume;
  }
}

function stopCurrent() {
  if (delayTimeout) {
    clearTimeout(delayTimeout);
    delayTimeout = null;
  }
  if (currentSource) {
    try { currentSource.stop(); } catch { /* already stopped */ }
    currentSource.disconnect();
    currentSource = null;
  }
}

async function fetchAndDecode(path: string): Promise<AudioBuffer | null> {
  if (!ctx) return null;
  if (bufferCache.has(path)) return bufferCache.get(path)!;
  try {
    const resp = await fetch(path);
    if (!resp.ok) throw new Error(`HTTP ${resp.status}`);
    const arrayBuf = await resp.arrayBuffer();
    const buffer = await ctx.decodeAudioData(arrayBuf);
    bufferCache.set(path, buffer);
    return buffer;
  } catch (e) {
    console.warn("[AudioEngine] Failed to load track:", path, e);
    return null;
  }
}

function playBuffer(buffer: AudioBuffer) {
  if (!ctx || !gainNode) return;
  stopCurrent();

  const source = ctx.createBufferSource();
  source.buffer = buffer;
  source.loop = false;
  source.connect(gainNode);

  source.onended = () => {
    if (currentSource === source) currentSource = null;
    scheduleNext();
  };

  source.start(0);
  currentSource = source;
}

function scheduleNext() {
  delayTimeout = setTimeout(playRandom, randomDelay());
}

async function playRandom() {
  if (!unlocked || !ctx) return;
  stopCurrent();
  const path = pickRandom();
  const buffer = await fetchAndDecode(path);
  if (!buffer) {
    scheduleNext();
    return;
  }
  playBuffer(buffer);
}

function createContext() {
  if (ctx) return;
  ctx = new AudioContext();
  masterGainNode = ctx.createGain();
  masterGainNode.connect(ctx.destination);
  gainNode = ctx.createGain();
  gainNode.connect(masterGainNode);
  sfxGainNodes = {
    ui: ctx.createGain(),
    building: ctx.createGain(),
    units: ctx.createGain(),
    combat: ctx.createGain(),
  };
  Object.values(sfxGainNodes).forEach((node) => node.connect(masterGainNode!));
  syncVolume();
}

function playEffect(name: keyof typeof SOUND_EFFECT_GROUPS) {
  const state = useAudioStore.getState();
  const group = SOUND_EFFECT_GROUPS[name];
  const groupVolume = {
    ui: state.uiVolume,
    building: state.buildingVolume,
    units: state.unitsVolume,
    combat: state.combatVolume,
  }[group];
  if (!unlocked || !ctx || !sfxGainNodes || state.isMuted || state.masterVolume <= 0 || groupVolume <= 0 || ctx.state !== "running") return;
  const [offsetMs, durationMs] = audioSprite.sprites[name];
  void fetchAndDecode(audioSprite.src).then((buffer) => {
    if (!buffer || !ctx || !sfxGainNodes || !unlocked || ctx.state !== "running") return;
    const source = ctx.createBufferSource();
    source.buffer = buffer;
    source.connect(sfxGainNodes[group]);
    source.onended = () => source.disconnect();
    source.start(0, offsetMs / 1000, durationMs / 1000);
  });
}

// Gesture-qualifying events: touchstart does NOT count as a user gesture for
// AudioContext.resume() on some Android WebViews — touchend/click/pointerup do.
const UNLOCK_EVENTS: Array<keyof DocumentEventMap> = ["click", "touchend", "pointerup", "keydown"];

function removeUnlockListeners() {
  for (const evt of UNLOCK_EVENTS) document.removeEventListener(evt, handleUnlockEvent);
}

function handleUnlockEvent() {
  if (unlocked) {
    removeUnlockListeners();
    return;
  }
  if (!ctx) createContext();
  if (!ctx) return;
  const finish = () => {
    unlocked = true;
    useAudioStore.getState().unlock();
    removeUnlockListeners();
  };
  if (ctx.state === "suspended") {
    // If resume() is rejected (gesture not accepted), keep the listeners and
    // retry on the next interaction instead of staying silent forever.
    ctx.resume().then(finish).catch(() => {});
  } else {
    finish();
  }
}

export const AudioEngine = {
  init() {
    if (initialized) return;
    initialized = true;

    for (const evt of UNLOCK_EVENTS) {
      document.addEventListener(evt, handleUnlockEvent);
    }

    // Pause audio when page goes to background (mobile rotation / tab switch / lock screen)
    document.addEventListener("visibilitychange", () => {
      if (document.hidden || document.visibilityState === "hidden") {
        AudioEngine.stop();
        if (ctx && ctx.state === "running") {
          ctx.suspend();
        }
      } else {
        if (ctx && ctx.state === "suspended") {
          ctx.resume().then(() => {
            if (unlocked) AudioEngine.playScene();
          });
        }
      }
    });

    storeUnsubscribe = useAudioStore.subscribe((state, prev) => {
      if (
        state.masterVolume !== prev.masterVolume ||
        state.musicVolume !== prev.musicVolume ||
        state.uiVolume !== prev.uiVolume ||
        state.buildingVolume !== prev.buildingVolume ||
        state.unitsVolume !== prev.unitsVolume ||
        state.combatVolume !== prev.combatVolume ||
        state.isMuted !== prev.isMuted
      ) {
        syncVolume();
      }
    });
  },

  async playScene() {
    if (typeof window === "undefined") return;
    if (!initialized) this.init();
    if (!unlocked) return;
    await playRandom();
  },

  playEffect,

  stop() {
    stopCurrent();
  },

  destroy() {
    this.stop();
    storeUnsubscribe?.();
    storeUnsubscribe = null;
    initialized = false;
    unlocked = false;
    bufferCache.clear();
    if (ctx) {
      ctx.close().catch(() => {});
      ctx = null;
      gainNode = null;
      masterGainNode = null;
      sfxGainNodes = null;
    }
  },
};
