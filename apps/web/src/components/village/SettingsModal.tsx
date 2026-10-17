"use client";

import { useI18n } from "@/i18n";
import { useMatecitoAuth } from "@/hooks/useMatecitoAuth";
import { useAudioStore } from "@/stores/audioStore";
import { Modal } from "@/components/ui/Modal";
import { GearIcon } from "@/components/hud/HudIcons";
import { HeraldryEditor } from "@/components/game/HeraldryEditor";
import { useUpdatePlayerHeraldry } from "@/hooks/useCity";

interface Props {
  onClose: () => void;
}

export function SettingsModal({ onClose }: Props) {
  const { t, locale, setLocale } = useI18n();
  const auth = useMatecitoAuth();
  const updateHeraldry = useUpdatePlayerHeraldry();
  const {
    masterVolume,
    musicVolume,
    ambientVolume,
    buildingVolume,
    unitsVolume,
    uiVolume,
    combatVolume,
    isMuted,
    setMasterVolume,
    setMusicVolume,
    setAmbientVolume,
    setBuildingVolume,
    setUnitsVolume,
    setUiVolume,
    setCombatVolume,
    toggleMute,
  } = useAudioStore();

  const handleLogout = async () => {
    await auth.signOut();
    localStorage.removeItem("etheria_world_id");
    localStorage.removeItem("etheria_pending_race");
    localStorage.removeItem("etheria_pending_city_name");
    setTimeout(() => {
      window.location.replace("/");
    }, 200);
  };

  const options = [
    { code: "es" as const, label: "Español" },
    { code: "en" as const, label: "English" },
  ];
  const volumeGroups = [
    { key: "master", label: t("play.settings.master"), value: masterVolume, setValue: setMasterVolume },
    { key: "music", label: t("play.settings.music"), value: musicVolume, setValue: setMusicVolume },
    { key: "ambience", label: t("play.settings.ambience"), value: ambientVolume, setValue: setAmbientVolume },
    { key: "buildings", label: t("play.settings.buildings"), value: buildingVolume, setValue: setBuildingVolume },
    { key: "units", label: t("play.settings.units"), value: unitsVolume, setValue: setUnitsVolume },
    { key: "ui", label: t("play.settings.ui"), value: uiVolume, setValue: setUiVolume },
    { key: "combat", label: t("play.settings.combat"), value: combatVolume, setValue: setCombatVolume },
  ];

  return (
    <Modal
      isOpen
      onClose={onClose}
      title={t("play.settings.title")}
      headerIcon={<GearIcon className="h-5 w-5" />}
      size="sm"
    >
      <div className="px-5 py-4 space-y-5">
        {/* Language */}
        <div>
          <label className="mb-2 block text-[11px] font-semibold uppercase tracking-wider text-stone-400">
            {t("play.settings.language")}
          </label>
          <div className="flex gap-2">
            {options.map((opt) => (
              <button
                key={opt.code}
                onClick={() => setLocale(opt.code)}
                className={`flex-1 rounded-xl border px-4 py-2.5 text-sm font-medium transition-colors ${
                  locale === opt.code
                    ? "border-amber-300/35 bg-amber-300/10 text-amber-100"
                    : "border-white/10 text-white/55 hover:text-white/80 hover:border-white/20"
                }`}
              >
                {opt.label}
              </button>
            ))}
          </div>
        </div>

        {/* Player identity */}
        {auth.user && (
          <div className="space-y-2">
            <label className="block text-[11px] font-semibold uppercase tracking-wider text-stone-400">Heráldica del jugador y la ciudad</label>
            <HeraldryEditor
              initialValue={auth.user.heraldry}
              seed={auth.user.id}
              saving={updateHeraldry.isPending}
              onSave={(heraldry) => updateHeraldry.mutateAsync(heraldry)}
            />
          </div>
        )}

        {/* Audio */}
        <div>
          <div className="mb-2 flex items-center justify-between">
            <label className="block text-[11px] font-semibold uppercase tracking-wider text-stone-400">
              {t("play.settings.audio")}
            </label>
            <button
              onClick={toggleMute}
              className={`rounded-lg border px-2.5 py-1 text-[11px] font-medium transition-colors ${
                isMuted
                  ? "border-red-300/20 bg-red-500/10 text-red-200"
                  : "border-white/10 text-white/55 hover:text-white/80"
              }`}
            >
              {isMuted ? t("play.settings.unmute") : t("play.settings.mute")}
            </button>
          </div>
          <div className="max-h-[min(58vh,440px)] space-y-3 overflow-y-auto pr-1">
            {volumeGroups.map((group) => (
              <label key={group.key} className="block">
                <span className="mb-1 flex items-center justify-between text-[11px] font-semibold uppercase tracking-wider text-stone-400">
                  <span>{group.label}</span>
                  <span className="tabular-nums">{Math.round(group.value * 100)}%</span>
                </span>
                <input
                  type="range"
                  min="0"
                  max="1"
                  step="0.05"
                  value={group.value}
                  aria-label={group.label}
                  onChange={(event) => group.setValue(parseFloat(event.target.value))}
                  className="h-1.5 w-full cursor-pointer appearance-none rounded-full bg-white/10 accent-amber-400"
                  disabled={isMuted}
                />
              </label>
            ))}
          </div>
        </div>

        <a
          href="/assets/ui/etheria/ATTRIBUTION.md"
          target="_blank"
          rel="noreferrer"
          className="inline-flex items-center gap-1 text-xs text-white/45 underline decoration-white/20 underline-offset-2 hover:text-amber-200"
        >
          {t("play.settings.assetCredits")}
        </a>

        {/* Logout */}
        <div className="border-t border-white/8 pt-4">
          <button
            onClick={handleLogout}
            className="w-full rounded-xl border border-red-300/20 bg-red-900/20 px-4 py-2.5 text-sm font-medium text-red-200 transition-colors hover:bg-red-900/35 hover:text-red-100"
          >
            {t("play.settings.logout")}
          </button>
        </div>
      </div>
    </Modal>
  );
}
