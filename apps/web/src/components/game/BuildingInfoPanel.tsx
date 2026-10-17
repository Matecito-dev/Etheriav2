"use client";

import { useGameStore } from "@/stores/gameStore";
import { useUpgradeBuilding } from "@/hooks/useCity";
import { BUILDING_SIZES, formatTime } from "@/lib/constants";
import { Panel } from "@/components/ui/Panel";
import { PanelHeader } from "@/components/ui/PanelHeader";
import { ProgressBar } from "@/components/ui/ProgressBar";
import { Badge } from "@/components/ui/Badge";
import { toastError } from "@/stores/toastStore";
import { useI18n } from "@/i18n";
import { getBuildingNameKey, getBuildingDescriptionKey } from "@/lib/constants";
import { BuildingSprite } from "@/components/village/BuildingIcon";
import { GameIcon } from "@/components/ui/GameIcon";

export function BuildingInfoPanel() {
  const { t } = useI18n();
  const selectedBuilding = useGameStore((s) => s.selectedBuilding);
  const cityId = useGameStore((s) => s.cityId);
  const resources = useGameStore((s) => s.resources);
  const setSelectedBuilding = useGameStore((s) => s.setSelectedBuilding);
  const setShowResearch = useGameStore((s) => s.setShowResearch);
  const upgradeMutation = useUpgradeBuilding();

  if (!selectedBuilding || !cityId) return null;

  const size = BUILDING_SIZES[selectedBuilding.type] ?? { w: 1, h: 1 };

  const handleUpgrade = () => {
    upgradeMutation.mutate(
      { cityId, buildingId: selectedBuilding.id },
      {
        onSuccess: () => {
          setSelectedBuilding(null);
        },
        onError: (err) => {
          toastError("Upgrade Failed", err.message);
        },
      }
    );
  };

  return (
    <div className="pointer-events-auto absolute left-4 top-[56px] z-30 w-[300px]">
      <Panel variant="wood" animation="slide-left" className="overflow-hidden">
        <PanelHeader
          title={t(getBuildingNameKey(selectedBuilding.type))}
          icon={<BuildingSprite type={selectedBuilding.type} level={selectedBuilding.level} size={28} />}
          onClose={() => setSelectedBuilding(null)}
        />

        <div className="p-4 space-y-4">
          {/* Level Badge */}
          <div className="flex items-center gap-3 rounded-xl border border-amber-200/10 bg-black/20 p-2.5">
            <div className="relative grid h-16 w-16 shrink-0 place-items-center">
              <span aria-hidden="true" className="absolute inset-1 rounded-full border border-amber-200/35 bg-[radial-gradient(circle_at_35%_30%,rgba(226,190,115,.2),rgba(7,16,14,.92)_72%)] shadow-[inset_0_0_0_3px_rgba(209,166,83,.08),0_3px_12px_rgba(0,0,0,.35)]" />
              <BuildingSprite type={selectedBuilding.type} level={selectedBuilding.level} size={42} className="relative z-10" />
            </div>
            <div className="min-w-0 flex-1">
              <Badge variant="gold" size="lg">Level {selectedBuilding.level}</Badge>
              <p className="mt-1 text-[10px] text-etheria-text-dim">{size.w}×{size.h} tiles</p>
            </div>
          </div>

          {/* Description */}
          {selectedBuilding.type && (
            <p className="text-xs text-etheria-text-muted leading-relaxed">{t(getBuildingDescriptionKey(selectedBuilding.type))}</p>
          )}

          {/* Stats */}
          <div className="space-y-2">
            <div className="flex justify-between text-xs">
              <span className="text-etheria-text-dim">Position</span>
              <span className="text-etheria-text">({selectedBuilding.positionX}, {selectedBuilding.positionY})</span>
            </div>
            <div className="flex justify-between text-xs">
              <span className="text-etheria-text-dim">Built</span>
              <span className="text-etheria-text">
                {new Date(selectedBuilding.createdAt).toLocaleDateString()}
              </span>
            </div>
          </div>

          {/* Upgrade Section */}
          <div className="border-t border-etheria-border pt-3">
            <h4 className="text-xs font-bold uppercase tracking-wider text-etheria-gold mb-3">Upgrade to Level {selectedBuilding.level + 1}</h4>

            {/* Placeholder costs - server will validate */}
            <div className="grid grid-cols-2 gap-2 mb-3 text-xs">
              <div className="bg-etheria-bg-light/50 rounded px-2 py-1.5">
                <span className="text-etheria-text-dim">Gold</span>
                <p className="text-amber-400 font-bold">Server calculated</p>
              </div>
              <div className="bg-etheria-bg-light/50 rounded px-2 py-1.5">
                <span className="text-etheria-text-dim">Time</span>
                <p className="text-blue-400 font-bold">Server calculated</p>
              </div>
            </div>

            <button
              onClick={handleUpgrade}
              disabled={upgradeMutation.isPending}
              className="etheria-upgrade-button w-full min-h-14 px-5 py-2.5 font-bold transition-all text-sm uppercase tracking-wider disabled:cursor-wait"
            >
              {upgradeMutation.isPending ? (
                <span className="flex items-center justify-center gap-2">
                  <GameIcon name="hourglass" size={16} className="animate-pulse" /> Upgrading...
                </span>
              ) : (
                <span className="flex items-center justify-center gap-2"><span aria-hidden="true">⬆</span> Upgrade</span>
              )}
            </button>

            {upgradeMutation.isError && (
              <p className="mt-2 text-xs text-red-400 text-center">{upgradeMutation.error.message}</p>
            )}
          </div>

          {/* Special Actions */}
          {selectedBuilding.type === "LIBRARY" && (
            <button
              onClick={() => {
                setShowResearch(true);
                setSelectedBuilding(null);
              }}
              className="w-full bg-gradient-to-r from-blue-700 to-blue-600 hover:from-blue-600 hover:to-blue-500 text-white font-bold py-2 px-4 rounded-lg transition-all text-sm uppercase tracking-wider"
            >
              <span className="inline-flex items-center justify-center gap-2"><GameIcon name="research" size={17} /> Open Research</span>
            </button>
          )}

          {selectedBuilding.type === "BARRACKS" && (
            <div className="text-xs text-etheria-text-dim text-center">
              Train units from the Battle Panel
            </div>
          )}
        </div>
      </Panel>
    </div>
  );
}
