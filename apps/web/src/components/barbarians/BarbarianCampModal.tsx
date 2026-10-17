"use client";

import { useState } from "react";
import { ModalBase } from "@/components/ui/ModalBase";
import { useGameStore } from "@/stores/gameStore";
import { useBarbarianCampDetail, useAttackBarbarianCamp, useScoutTarget } from "@/hooks/useCity";
import { useToastStore } from "@/stores/toastStore";
import { hapticHeavy } from "@/lib/native";
import { UnitAssetIcon } from "@/components/ui/UnitAssetIcon";
import { ResourceIconSVG } from "@/components/village/ResourceIconSVG";
import { GameIcon } from "@/components/ui/GameIcon";

type UnitType = "WARRIOR" | "ARCHER" | "CAVALRY" | "SIEGE" | "SPY";

const ARCHETYPE_LABELS: Record<string, string> = {
  RAIDERS: "Raiders",
  HUNTERS: "Hunters",
  MARAUDERS: "Marauders",
  WARHOST: "Warhost",
  NOMADS: "Nomads",
};

const UNIT_LABELS: Record<UnitType, string> = {
  WARRIOR: "Warriors",
  ARCHER: "Archers",
  CAVALRY: "Cavalry",
  SIEGE: "Siege",
  SPY: "Spies",
};

export function BarbarianCampModal() {
  const { selectedCamp, showCampModal, setShowCampModal, setSelectedCamp, units } = useGameStore();
  const [selectedUnits, setSelectedUnits] = useState<Record<UnitType, number>>({
    WARRIOR: 0, ARCHER: 0, CAVALRY: 0, SIEGE: 0, SPY: 0,
  });
  const { data, isLoading } = useBarbarianCampDetail(selectedCamp?.id ?? null);
  const attackCamp = useAttackBarbarianCamp();
  const scoutTarget = useScoutTarget();
  const addToast = useToastStore((s) => s.addToast);

  const cityId = useGameStore((s) => s.cityId);

  const totalSelected = Object.values(selectedUnits).reduce((s, v) => s + v, 0);
  const canAttack = totalSelected > 0 && !!cityId && !attackCamp.isPending;

  const handleAttack = async () => {
    if (!selectedCamp || !cityId || !canAttack) return;

    const attackUnits = Object.entries(selectedUnits)
      .filter(([, count]) => count > 0)
      .map(([type, count]) => ({ type, count }));

    hapticHeavy();
    const result = await attackCamp.mutateAsync({
      campId: selectedCamp.id,
      cityId,
      units: attackUnits,
    });

    // Battle is MARCHING — units travel to the camp, result resolves later via worker
    const seconds = result.travelTime ?? 0;
    const etaText = seconds < 90 ? `${seconds}s` : `${Math.round(seconds / 60)} min`;
    addToast({ type: "success", title: "¡Fuerzas en marcha!", message: `Tu ejército llegará al campamento en ${etaText}.` });
    setShowCampModal(false);
    setSelectedCamp(null);
    setSelectedUnits({ WARRIOR: 0, ARCHER: 0, CAVALRY: 0, SIEGE: 0, SPY: 0 });
  };

  const handleScout = () => {
    if (!selectedCamp || !cityId || scoutTarget.isPending) return;
    scoutTarget.mutate(
      { cityId, targetType: "BARBARIAN_CAMP", targetId: selectedCamp.id },
      {
        onSuccess: () => addToast({ type: "success", title: "Espionaje", message: "Reporte de campamento creado sin revelar niebla." }),
        onError: (error) => addToast({ type: "error", title: "Espionaje", message: error.message }),
      }
    );
  };

  const adjustUnit = (type: UnitType, delta: number) => {
    const available = units?.find((u) => u.type === type)?.count ?? 0;
    setSelectedUnits((prev) => ({
      ...prev,
      [type]: Math.max(0, Math.min(available, prev[type] + delta)),
    }));
  };

  if (!showCampModal || !selectedCamp) return null;

  const archetypeLabel = ARCHETYPE_LABELS[selectedCamp.archetype] ?? selectedCamp.archetype;

  const closeModal = () => {
    setShowCampModal(false);
    setSelectedCamp(null);
  };

  return (
    <ModalBase
      isOpen
      onClose={closeModal}
      size="md"
      title={selectedCamp.name}
      subtitle={`${archetypeLabel} · Level ${selectedCamp.level}`}
      zIndex="z-50"
      headerIcon={(
        <span className="relative grid h-10 w-10 place-items-center">
          <GameIcon name="barbarian" size={27} className="text-amber-300" />
        </span>
      )}
      footer={(
        <div>
          <button
            type="button"
            onClick={handleScout}
            disabled={!cityId || scoutTarget.isPending}
            className="mb-2 w-full rounded-xl border border-etheria-gold/40 px-4 py-2.5 text-sm font-medium text-etheria-gold-soft hover:bg-etheria-gold/10 disabled:cursor-not-allowed disabled:opacity-40"
          >
            {scoutTarget.isPending ? "Espiando..." : "Espiar campamento"}
          </button>
          <button
            type="button"
            onClick={handleAttack}
            disabled={!canAttack}
            className="w-full rounded-xl border border-rose-400/25 bg-rose-900/45 px-4 py-2.5 text-sm font-semibold text-rose-100 hover:bg-rose-900/65 disabled:cursor-not-allowed disabled:opacity-40"
          >
            {attackCamp.isPending ? "Attacking..." : totalSelected > 0 ? `Attack with ${totalSelected} units` : "Select units to attack"}
          </button>
          {attackCamp.error && <p className="mt-2 text-center text-xs text-red-300">{(attackCamp.error as Error).message}</p>}
        </div>
      )}
    >
        <div className="space-y-4">
          {isLoading ? (
            <div className="flex items-center justify-center py-8 text-etheria-text-muted">
              <span className="text-sm">Loading camp details...</span>
            </div>
          ) : data ? (
            <div className="space-y-4">
              {/* Power */}
              <div className="flex items-center justify-between rounded-xl border border-white/5 bg-black/20 px-3 py-2">
                <span className="text-sm text-etheria-text-muted">Estimated Power</span>
                <span className="text-sm font-semibold text-etheria-gold">{data.army.power}</span>
              </div>

              {/* Army composition */}
              <div>
                <h3 className="mb-2 text-sm font-medium text-etheria-gold-soft">Enemy Army</h3>
                <div className="space-y-1">
                  {Object.entries(data.army.units).map(([type, count]) => (
                    count > 0 && (
                      <div key={type} className="flex items-center justify-between text-sm">
                        <span className="flex items-center gap-2 text-etheria-text-muted"><UnitAssetIcon type={type as UnitType} size={24} />{UNIT_LABELS[type as UnitType] ?? type}</span>
                        <span className="font-medium text-red-300">{count}</span>
                      </div>
                    )
                  ))}
                </div>
              </div>

              {/* Estimated rewards */}
              <div>
                <h3 className="mb-2 text-sm font-medium text-etheria-gold-soft">Estimated Rewards</h3>
                <div className="grid grid-cols-2 gap-2">
                  <div className="rounded-xl border border-white/5 bg-black/20 px-3 py-2">
                    <span className="flex items-center gap-1 text-xs text-etheria-text-muted"><ResourceIconSVG type="gold" size={15} /> Gold</span>
                    <p className="text-sm font-semibold text-yellow-400">{data.estimatedReward.gold.toLocaleString()}</p>
                  </div>
                  <div className="rounded-xl border border-white/5 bg-black/20 px-3 py-2">
                    <span className="flex items-center gap-1 text-xs text-etheria-text-muted"><ResourceIconSVG type="wood" size={15} /> Wood</span>
                    <p className="text-sm font-semibold text-green-400">{data.estimatedReward.wood.toLocaleString()}</p>
                  </div>
                  <div className="rounded-xl border border-white/5 bg-black/20 px-3 py-2">
                    <span className="flex items-center gap-1 text-xs text-etheria-text-muted"><ResourceIconSVG type="stone" size={15} /> Stone</span>
                    <p className="text-sm font-semibold text-stone-400">{data.estimatedReward.stone.toLocaleString()}</p>
                  </div>
                  <div className="rounded-xl border border-white/5 bg-black/20 px-3 py-2">
                    <span className="flex items-center gap-1 text-xs text-etheria-text-muted"><ResourceIconSVG type="food" size={15} /> Food</span>
                    <p className="text-sm font-semibold text-orange-400">{data.estimatedReward.food.toLocaleString()}</p>
                  </div>
                </div>
              </div>

              {/* Unit selection */}
              <div>
                <h3 className="mb-2 text-sm font-medium text-etheria-gold-soft">Your Forces</h3>
                <div className="space-y-2">
                  {(Object.keys(UNIT_LABELS) as UnitType[]).map((type) => {
                    const available = units?.find((u) => u.type === type)?.count ?? 0;
                    if (available === 0) return null;
                    const selected = selectedUnits[type];
                    return (
                      <div key={type} className="flex items-center justify-between rounded-xl border border-white/5 bg-black/20 px-3 py-2">
                        <div className="flex items-center gap-2">
                          <UnitAssetIcon type={type} size={28} />
                          <span className="text-sm text-etheria-text-muted">{UNIT_LABELS[type]}</span>
                          <span className="text-xs text-etheria-text-muted">({available})</span>
                        </div>
                        <div className="flex items-center gap-1">
                          <button
                            type="button"
                            onClick={() => adjustUnit(type, -10)}
                            className="rounded-lg border border-white/10 bg-white/5 px-2 py-1 text-xs text-etheria-text-muted hover:bg-white/10"
                          >
                            -10
                          </button>
                          <button
                            type="button"
                            onClick={() => adjustUnit(type, -1)}
                            className="rounded-lg border border-white/10 bg-white/5 px-2 py-1 text-xs text-etheria-text-muted hover:bg-white/10"
                          >
                            -1
                          </button>
                          <span className="w-10 text-center text-sm font-semibold text-etheria-gold">{selected}</span>
                          <button
                            type="button"
                            onClick={() => adjustUnit(type, 1)}
                            className="rounded-lg border border-white/10 bg-white/5 px-2 py-1 text-xs text-etheria-text-muted hover:bg-white/10"
                          >
                            +1
                          </button>
                          <button
                            type="button"
                            onClick={() => adjustUnit(type, 10)}
                            className="rounded-lg border border-white/10 bg-white/5 px-2 py-1 text-xs text-etheria-text-muted hover:bg-white/10"
                          >
                            +10
                          </button>
                        </div>
                      </div>
                    );
                  })}
                </div>
                {totalSelected > 0 && (
                  <p className="mt-2 text-xs text-etheria-gold-soft">Total: {totalSelected} units selected</p>
                )}
              </div>
            </div>
          ) : (
            <div className="flex items-center justify-center py-8 text-red-400">
              <span className="text-sm">Failed to load camp details</span>
            </div>
          )}
        </div>
    </ModalBase>
  );
}
