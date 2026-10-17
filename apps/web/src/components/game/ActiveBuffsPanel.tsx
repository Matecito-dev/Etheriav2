"use client";

import { useMemo, useState } from "react";
import { useGameStore } from "@/stores/gameStore";
import { useWorldSeason, useWinterPressure } from "@/hooks/useCity";
import { useI18n } from "@/i18n";
import { getAllianceBuffs, getTechBuffs, getSeasonBuffs, getWinterDebuffs, getZoneBuffs, type ActiveBuff } from "@/lib/buffData";

function formatCountdown(expiresAt: string): string {
  const diff = new Date(expiresAt).getTime() - Date.now();
  if (diff <= 0) return "0m";
  const h = Math.floor(diff / 3600000);
  const m = Math.floor((diff % 3600000) / 60000);
  return h > 0 ? `${h}h ${m}m` : `${m}m`;
}

function BuffIcon({ buff }: { buff: ActiveBuff }) {
  const [tapped, setTapped] = useState(false);
  const iconPath = buff.id.startsWith("alliance-peace-")
    ? "/assets/ui/buffs/buff-peace.png"
    : buff.id.startsWith("alliance-dishonor-")
      ? "/assets/ui/buffs/buff-dishonor.png"
      : buff.id.startsWith("tech-")
        ? "/assets/ui/buffs/buff-tech.png"
        : buff.id.startsWith("winter-")
          ? "/assets/ui/buffs/buff-winter.png"
          : buff.id === "zone-effect"
            ? "/assets/ui/buffs/buff-zone.png"
            : "/assets/ui/buffs/buff-alliance.png";
  return (
    <div className="relative group flex items-center">
      <button
        onClick={() => setTapped((prev) => !prev)}
        onBlur={() => setTapped(false)}
        className="cursor-pointer leading-none min-h-[34px] min-w-[34px] flex items-center justify-center rounded-full border border-amber-200/20 bg-[#101613]/90 shadow-[0_3px_10px_rgba(0,0,0,.3)] transition-transform hover:scale-110"
        aria-label={buff.label}
      >
        <img src={iconPath} alt="" className="h-7 w-7 object-contain" draggable={false} />
      </button>
      <div className={`absolute top-full left-1/2 -translate-x-1/2 mt-2 z-[200] pointer-events-none ${tapped ? 'block' : 'hidden group-hover:block'}`}>
        <div className="border border-amber-200/20 rounded-xl bg-[#101613]/95 p-3 text-xs min-w-[180px] max-w-[260px] text-white shadow-[0_12px_30px_rgba(0,0,0,0.5)] backdrop-blur-md">
          <div className={`font-bold text-sm mb-1 ${buff.type === "debuff" ? "text-red-600" : "text-emerald-600"}`}>
            {buff.label}
          </div>
          <div className="text-white/70 leading-relaxed">{buff.description}</div>
          {buff.expiresAt && (
            <div className="text-amber-600 mt-1.5 text-[10px]">
              {formatCountdown(buff.expiresAt)}
            </div>
          )}
          <div className="text-amber-200/55 mt-1.5 text-[10px] uppercase tracking-wider">{buff.source}</div>
        </div>
      </div>
    </div>
  );
}

export function ActiveBuffsPanel() {
  const { t } = useI18n();
  const techBonuses = useGameStore((s) => s.techBonuses);
  const posX = useGameStore((s) => s.posX);
  const posY = useGameStore((s) => s.posY);
  const cityId = useGameStore((s) => s.cityId);
  const allianceMembership = useGameStore((s) => s.allianceMembership);
  const cachedSeasonState = useGameStore((s) => s.seasonState);

  const { data: seasonData } = useWorldSeason(false);
  const season = seasonData?.season ?? cachedSeasonState;
  const { data: winterData } = useWinterPressure(cityId, season?.currentSeason === "WINTER");

  const buffs = useMemo(() => {
    const result: ActiveBuff[] = [];

    result.push(...getAllianceBuffs((allianceMembership as any)?.effects ?? [], t));

    if (techBonuses) {
      result.push(...getTechBuffs(techBonuses, t));
    }

    if (season) {
      // Season modifiers are already shown in SeasonHUD - skip duplicated info
    }

    if (winterData) {
      result.push(...getWinterDebuffs(winterData, t));
    }

    if (posX && posY) {
      result.push(...getZoneBuffs(posX, posY, t));
    }

    return result;
  }, [techBonuses, allianceMembership, season, winterData, posX, posY, t]);

  if (buffs.length === 0) return null;

  return (
    <div className="pointer-events-auto flex items-center gap-1.5">
      {buffs.map((buff) => (
        <BuffIcon key={buff.id} buff={buff} />
      ))}
    </div>
  );
}
