import { create } from "zustand";

export interface AudioState {
  masterVolume: number;
  musicVolume: number;
  ambientVolume: number;
  buildingVolume: number;
  unitsVolume: number;
  uiVolume: number;
  combatVolume: number;
  isMuted: boolean;
  isUnlocked: boolean;
  lastViewKey: string;
  setMasterVolume: (volume: number) => void;
  setMusicVolume: (volume: number) => void;
  setAmbientVolume: (volume: number) => void;
  setBuildingVolume: (volume: number) => void;
  setUnitsVolume: (volume: number) => void;
  setUiVolume: (volume: number) => void;
  setCombatVolume: (volume: number) => void;
  toggleMute: () => void;
  setMuted: (muted: boolean) => void;
  unlock: () => void;
  notifyViewChange: () => void;
}

type AudioPreferences = Pick<
  AudioState,
  "masterVolume" | "musicVolume" | "ambientVolume" | "buildingVolume" | "unitsVolume" | "uiVolume" | "combatVolume" | "isMuted"
>;

const DEFAULT_PREFERENCES: AudioPreferences = {
  masterVolume: 1,
  musicVolume: 0.5,
  ambientVolume: 0.3,
  buildingVolume: 0.45,
  unitsVolume: 0.45,
  uiVolume: 0.35,
  combatVolume: 0.45,
  isMuted: false,
};

function clamp(value: number): number {
  return Math.max(0, Math.min(1, Number.isFinite(value) ? value : 0));
}

function loadAudioState(): AudioPreferences {
  if (typeof window === "undefined") return DEFAULT_PREFERENCES;
  try {
    const raw = localStorage.getItem("etheria_audio");
    if (raw) {
      const parsed = JSON.parse(raw);
      const oldSfxLevel = clamp((parsed.musicVolume ?? DEFAULT_PREFERENCES.musicVolume) * 0.55);
      return {
        masterVolume: clamp(parsed.masterVolume ?? DEFAULT_PREFERENCES.masterVolume),
        musicVolume: clamp(parsed.musicVolume ?? DEFAULT_PREFERENCES.musicVolume),
        ambientVolume: clamp(parsed.ambientVolume ?? DEFAULT_PREFERENCES.ambientVolume),
        buildingVolume: clamp(parsed.buildingVolume ?? oldSfxLevel),
        unitsVolume: clamp(parsed.unitsVolume ?? oldSfxLevel),
        uiVolume: clamp(parsed.uiVolume ?? oldSfxLevel),
        combatVolume: clamp(parsed.combatVolume ?? oldSfxLevel),
        isMuted: Boolean(parsed.isMuted),
      };
    }
  } catch {
    /* Ignore corrupt local preferences and use defaults. */
  }
  return DEFAULT_PREFERENCES;
}

function persist(state: AudioPreferences) {
  if (typeof window === "undefined") return;
  try {
    localStorage.setItem("etheria_audio", JSON.stringify(state));
  } catch {
    /* Audio preferences should not break game interactions if storage is blocked. */
  }
}

function updatePreference(
  set: (partial: Partial<AudioState>) => void,
  key: keyof Omit<AudioPreferences, "isMuted">,
  value: number,
) {
  const clamped = clamp(value);
  set({ [key]: clamped });
  persist({ ...useAudioStore.getState(), [key]: clamped });
}

export const useAudioStore = create<AudioState>((set) => ({
  ...loadAudioState(),
  isUnlocked: false,
  lastViewKey: "",
  unlock: () => set({ isUnlocked: true }),
  notifyViewChange: () => set({ lastViewKey: Date.now().toString() }),
  setMasterVolume: (volume) => updatePreference(set, "masterVolume", volume),
  setMusicVolume: (volume) => updatePreference(set, "musicVolume", volume),
  setAmbientVolume: (volume) => updatePreference(set, "ambientVolume", volume),
  setBuildingVolume: (volume) => updatePreference(set, "buildingVolume", volume),
  setUnitsVolume: (volume) => updatePreference(set, "unitsVolume", volume),
  setUiVolume: (volume) => updatePreference(set, "uiVolume", volume),
  setCombatVolume: (volume) => updatePreference(set, "combatVolume", volume),
  toggleMute: () => {
    set((state) => {
      const isMuted = !state.isMuted;
      persist({ ...state, isMuted });
      return { isMuted };
    });
  },
  setMuted: (isMuted) => {
    set({ isMuted });
    persist({ ...useAudioStore.getState(), isMuted });
  },
}));
