"use client";

import { useEffect, useState } from "react";
import {
  HERALDRY_COLORS,
  HeraldryConfigSchema,
  createDefaultHeraldry,
  type HeraldryConfig,
  type HeraldryPattern,
  type HeraldryShape,
  type HeraldrySymbol,
} from "@etheria/shared";
import { HeraldicEmblem } from "@/components/HeraldicEmblem";

const SHAPES: Array<[HeraldryShape, string]> = [["heater", "Clásico"], ["round", "Redondo"], ["kite", "En punta"], ["banner", "Gonfalón"]];
const PATTERNS: Array<[HeraldryPattern, string]> = [["solid", "Liso"], ["diagonal", "Banda"], ["perPale", "Partido"], ["perFess", "Cortado"], ["quartered", "Cuartelado"], ["chevron", "Chevron"]];
const SYMBOLS: Array<[HeraldrySymbol, string]> = [["wolf", "Lobo"], ["eagle", "Águila"], ["dragon", "Dragón"], ["castle", "Castillo"], ["sword", "Espada"], ["crown", "Corona"], ["axe", "Hacha"], ["tree", "Árbol"], ["star", "Estrella"]];

export function HeraldryEditor({
  initialValue,
  seed,
  saving = false,
  onSave,
  saveLabel = "Guardar emblema",
  mode = "player",
}: {
  initialValue?: unknown;
  seed: string;
  saving?: boolean;
  onSave: (config: HeraldryConfig) => Promise<unknown> | unknown;
  saveLabel?: string;
  mode?: "player" | "alliance";
}) {
  const [draft, setDraft] = useState<HeraldryConfig>(() => HeraldryConfigSchema.parse(initialValue ?? createDefaultHeraldry(seed)));
  const [feedback, setFeedback] = useState("");

  useEffect(() => {
    setDraft(HeraldryConfigSchema.safeParse(initialValue).success ? HeraldryConfigSchema.parse(initialValue) : createDefaultHeraldry(seed));
  }, [initialValue, seed]);

  const update = <K extends keyof HeraldryConfig>(key: K, value: HeraldryConfig[K]) => {
    setFeedback("");
    setDraft((current) => ({ ...current, [key]: value }));
  };

  const save = async () => {
    setFeedback("");
    try {
      await onSave(draft);
      setFeedback("Emblema guardado.");
    } catch (error) {
      setFeedback(error instanceof Error ? error.message : "No se pudo guardar el emblema.");
    }
  };

  return (
    <div className="grid gap-4 rounded-2xl border border-amber-100/10 bg-black/20 p-4 sm:grid-cols-[minmax(0,1fr)_auto]">
      <div className="min-w-0 space-y-3">
        <div>
          <label className="mb-1 block text-[10px] font-semibold uppercase tracking-[0.16em] text-white/45">Forma del escudo</label>
          <div className="grid grid-cols-2 gap-1.5">
            {SHAPES.map(([value, label]) => <button key={value} type="button" onClick={() => update("shape", value)} className={`rounded-lg border px-2 py-2 text-xs ${draft.shape === value ? "border-amber-300/60 bg-amber-300/10 text-amber-100" : "border-white/10 text-white/55 hover:bg-white/5"}`}>{label}</button>)}
          </div>
        </div>

        <div className="grid grid-cols-2 gap-2">
          <label className="text-[10px] font-semibold uppercase tracking-[0.16em] text-white/45">Símbolo
            <select value={draft.symbol} onChange={(event) => update("symbol", event.target.value as HeraldrySymbol)} className="mt-1 block w-full rounded-lg border border-white/10 bg-[#101815] p-2 text-xs normal-case tracking-normal text-white">
              {SYMBOLS.map(([value, label]) => <option key={value} value={value}>{label}</option>)}
            </select>
          </label>
          <label className="text-[10px] font-semibold uppercase tracking-[0.16em] text-white/45">Diseño
            <select value={draft.pattern} onChange={(event) => update("pattern", event.target.value as HeraldryPattern)} className="mt-1 block w-full rounded-lg border border-white/10 bg-[#101815] p-2 text-xs normal-case tracking-normal text-white">
              {PATTERNS.map(([value, label]) => <option key={value} value={value}>{label}</option>)}
            </select>
          </label>
        </div>

        {[{ key: "primaryColor" as const, label: "Color principal" }, { key: "secondaryColor" as const, label: "Color secundario" }].map(({ key, label }) => (
          <div key={key}>
            <label className="mb-1 block text-[10px] font-semibold uppercase tracking-[0.16em] text-white/45">{label}</label>
            <div className="flex flex-wrap gap-1.5">
              {HERALDRY_COLORS.map((color) => <button key={color} type="button" aria-label={`${label} ${color}`} aria-pressed={draft[key] === color} onClick={() => update(key, color)} className={`h-7 w-7 rounded-full border-2 transition ${draft[key] === color ? "scale-110 border-white" : "border-white/20 hover:scale-105"}`} style={{ backgroundColor: color }} />)}
            </div>
          </div>
        ))}
      </div>

      <div className="flex items-center justify-center gap-3 sm:flex-col sm:justify-start">
        {mode === "alliance" ? (
          <div className="text-center"><HeraldicEmblem config={draft} seed={seed} display="alliance-standard" size={104} /><p className="mt-1 text-[9px] uppercase tracking-widest text-white/35">Estandarte</p></div>
        ) : (
          <>
            <div className="text-center"><HeraldicEmblem config={draft} seed={seed} display="shield" size={88} /><p className="mt-1 text-[9px] uppercase tracking-widest text-white/35">Perfil</p></div>
            <div className="text-center"><HeraldicEmblem config={draft} seed={seed} display="city-banner" size={88} /><p className="mt-1 text-[9px] uppercase tracking-widest text-white/35">Ciudad</p></div>
          </>
        )}
      </div>

      <div className="flex items-center justify-between gap-3 sm:col-span-2">
        <p aria-live="polite" className="min-h-4 text-xs text-amber-100/70">{feedback}</p>
        <button type="button" onClick={save} disabled={saving} className="shrink-0 rounded-xl border border-amber-300/40 bg-amber-300/15 px-4 py-2.5 text-xs font-semibold text-amber-100 transition hover:bg-amber-300/25 disabled:opacity-50">{saving ? "Guardando…" : saveLabel}</button>
      </div>
    </div>
  );
}
