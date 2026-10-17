import { create } from "zustand";
import type { HeraldryConfig } from "@etheria/shared";

interface HeraldryState {
  playerHeraldry: HeraldryConfig | null;
  setPlayerHeraldry: (heraldry: HeraldryConfig | null) => void;
}

export const useHeraldryStore = create<HeraldryState>((set) => ({
  playerHeraldry: null,
  setPlayerHeraldry: (playerHeraldry) => set({ playerHeraldry }),
}));
