"use client";

import { useGameStore } from "@/stores/gameStore";
import { useBuildBuilding } from "@/hooks/useCity";
import { BUILDING_SIZES, getBuildingDescriptionKey, getBuildingNameKey } from "@/lib/constants";
import { toastError, toastSuccess } from "@/stores/toastStore";
import { useI18n } from "@/i18n";
import { BuildingSprite } from "@/components/village/BuildingIcon";
import { AudioEngine } from "@/lib/AudioEngine";

export function BuildConfirmationModal() {
  const { t } = useI18n();
  const store = useGameStore();
  const buildMutation = useBuildBuilding();
  const { buildMode, selectedBuildingType, selectedTile, cityId } = store;

  if (!buildMode || !selectedBuildingType || !selectedTile || !cityId) return null;

  const size = BUILDING_SIZES[selectedBuildingType] ?? { w: 1, h: 1 };

  const handleBuild = () => {
    buildMutation.mutate(
      {
        cityId,
        type: selectedBuildingType,
        positionX: selectedTile.x,
        positionY: selectedTile.y,
      },
      {
        onSuccess: () => {
          AudioEngine.playEffect("construction");
          store.setBuildMode(false);
          store.setSelectedBuildingType(null);
          store.setSelectedTile(null);
          toastSuccess(
            t("play.buildConfirm.started"),
            `${t(getBuildingNameKey(selectedBuildingType))} ${t("play.buildConfirm.startedAt")} (${selectedTile.x}, ${selectedTile.y})`
          );
        },
        onError: (err) => {
          toastError(t("play.buildConfirm.failed"), err.message);
        },
      }
    );
  };

  const handleCancel = () => {
    store.setBuildMode(false);
    store.setSelectedBuildingType(null);
    store.setSelectedTile(null);
  };

  return (
    <div className="pointer-events-auto absolute bottom-20 left-1/2 z-30 -translate-x-1/2">
      <div className="etheria-modal-panel etheria-modal-panel-centered animate-slide-in-up w-[min(380px,calc(100vw-24px))] overflow-hidden">
        <div className="etheria-modal-header flex items-center gap-3 px-4 py-3">
            <div className="flex h-12 w-12 shrink-0 items-center justify-center rounded-xl border border-amber-200/15 bg-black/25">
              <BuildingSprite type={selectedBuildingType} size={42} />
            </div>
            <div className="min-w-0">
              <h3 className="truncate font-display text-sm font-bold text-etheria-gold-soft">{t(getBuildingNameKey(selectedBuildingType))}</h3>
              <p className="text-[10px] text-white/45">
                {t("play.buildConfirm.position")}: ({selectedTile.x}, {selectedTile.y}) · {t("play.buildConfirm.size")}: {size.w}x{size.h}
              </p>
            </div>
          </div>

          <div className="px-4 py-3">
          <p className="mb-4 text-xs leading-relaxed text-white/60">{t(getBuildingDescriptionKey(selectedBuildingType))}</p>

          <div className="flex gap-2">
            <button
              onClick={handleBuild}
              disabled={buildMutation.isPending}
              className="etheria-action-button min-h-12 flex-1 px-4 py-2.5 text-sm font-bold uppercase tracking-wider transition-all disabled:cursor-wait"
            >
              {buildMutation.isPending ? (
                <span className="flex items-center justify-center gap-2">
                  <svg className="h-4 w-4 animate-spin" viewBox="0 0 24 24" fill="none" aria-hidden="true">
                    <circle cx="12" cy="12" r="9" stroke="currentColor" strokeWidth="3" className="opacity-25" />
                    <path d="M21 12a9 9 0 0 0-9-9" stroke="currentColor" strokeWidth="3" strokeLinecap="round" className="opacity-90" />
                  </svg> {t("play.buildConfirm.building")}
                </span>
              ) : (
                t("play.buildConfirm.confirm")
              )}
            </button>
            <button
              onClick={handleCancel}
              className="min-h-12 flex-1 rounded-xl border border-white/10 bg-white/5 px-4 py-2.5 text-sm font-semibold text-white/70 transition-all hover:bg-white/10"
            >
              {t("play.buildConfirm.cancel")}
            </button>
          </div>

          {buildMutation.isError && (
            <p className="mt-2 text-center text-xs text-red-400">{buildMutation.error.message}</p>
          )}
        </div>
      </div>
    </div>
  );
}
