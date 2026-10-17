"use client";

import { useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { useGameStore } from "@/stores/gameStore";
import { Modal } from "@/components/ui/Modal";
import { GameIcon } from "@/components/ui/GameIcon";
import { HeraldicEmblem } from "@/components/HeraldicEmblem";

type Category = "military" | "defense" | "commerce" | "pve" | "development" | "power";
interface RankingRow {
  rank: number;
  userId: string;
  playerName: string;
  cityId: string | null;
  cityName: string | null;
  cityCount: number;
  heraldry?: unknown;
  power: number;
  primaryValue: number;
  isMe: boolean;
  alliance: { name: string; tag: string } | null;
  stats: {
    pvpWins: number; pvpLosses: number; pvpUnitsKilled: number; pvpUnitsLost: number;
    defenseWins: number; defenseLosses: number; defenseUnitsKilled: number; defenseUnitsLost: number;
    caravansDelivered: number; marketOffersAccepted: number; resourcesSent: number; resourcesReceived: number;
    pveWins: number; pveLosses: number; pveCampWins: number; pveBotWins: number;
    citiesFounded: number; buildingLevelsGained: number; technologiesCompleted: number;
  };
}

const categories: { id: Category; label: string; metric: string }[] = [
  { id: "military", label: "Militar", metric: "victorias PvP" },
  { id: "defense", label: "Defensa", metric: "defensas ganadas" },
  { id: "commerce", label: "Comercio", metric: "operaciones" },
  { id: "pve", label: "PvE", metric: "encuentros ganados" },
  { id: "development", label: "Desarrollo", metric: "progreso" },
  { id: "power", label: "Poder", metric: "poder total" },
];

function contextFor(row: RankingRow, category: Category) {
  if (category === "military") return `${row.stats.pvpLosses} derrotas · ${row.stats.pvpUnitsKilled.toLocaleString()} unidades enemigas derrotadas`;
  if (category === "defense") return `${row.stats.defenseLosses} derrotas · ${row.stats.defenseUnitsKilled.toLocaleString()} unidades enemigas derrotadas`;
  if (category === "commerce") return `${row.stats.caravansDelivered} caravanas · ${row.stats.marketOffersAccepted} ofertas · ${row.stats.resourcesSent.toLocaleString()} recursos enviados`;
  if (category === "pve") return `${row.stats.pveCampWins} campamentos · ${row.stats.pveBotWins} victorias contra bots · ${row.stats.pveLosses} derrotas`;
  if (category === "development") return `${row.stats.citiesFounded} ciudades · ${row.stats.buildingLevelsGained} niveles · ${row.stats.technologiesCompleted} tecnologías`;
  return `${row.cityCount} ciudades · ${row.stats.pvpWins} victorias PvP · ${row.stats.pveWins} encuentros PvE`;
}

export function RankingsPanel({ onClose, onOpenProfile }: { onClose: () => void; onOpenProfile?: (cityId: string) => void }) {
  const cityId = useGameStore((s) => s.cityId);
  const worldId = useGameStore((s) => s.worldId);
  const [category, setCategory] = useState<Category>("power");
  const worldParams = new URLSearchParams();
  if (worldId) worldParams.set("worldId", worldId);
  else if (cityId) worldParams.set("cityId", cityId);
  const querySuffix = worldParams.toString();
  const categoryMeta = categories.find((item) => item.id === category)!;

  const { data, isLoading, isError } = useQuery<{ rankings: RankingRow[]; total: number }>({
    queryKey: ["rankings", worldId, cityId, category],
    queryFn: async () => {
      const res = await fetch(`/api/rankings?category=${category}&limit=50${querySuffix ? `&${querySuffix}` : ""}`, { credentials: "include" });
      if (!res.ok) throw new Error("No se pudo cargar el ranking");
      return res.json();
    },
    staleTime: 60000,
    refetchInterval: 120000,
  });

  const { data: myRank } = useQuery<{ rank: number; value: number; power: number; total: number }>({
    queryKey: ["my-rank", cityId, worldId, category],
    queryFn: async () => {
      const res = await fetch(`/api/rankings/my-rank?category=${category}${querySuffix ? `&${querySuffix}` : ""}`, { credentials: "include" });
      if (!res.ok) return { rank: 0, value: 0, power: 0, total: 0 };
      return res.json();
    },
    enabled: !!cityId,
    staleTime: 60000,
  });
  const myRow = data?.rankings.find((row) => row.isMe);

  return (
    <Modal
      isOpen
      onClose={onClose}
      title="Rankings del mundo"
      subtitle={myRank && myRank.rank > 0 ? `Tu posición: #${myRank.rank} de ${myRank.total} · ${myRank.value.toLocaleString()} ${categoryMeta.metric}` : undefined}
      headerIcon={<GameIcon name="medal" size={20} className="text-white" />}
      contentClass="p-0"
    >
      <div className="border-b border-white/8 px-3 pt-3">
        <div className="flex gap-1 overflow-x-auto pb-2" role="tablist" aria-label="Categorías de ranking">
          {categories.map((item) => (
            <button
              key={item.id}
              type="button"
              role="tab"
              aria-selected={category === item.id}
              onClick={() => setCategory(item.id)}
              className={`shrink-0 rounded-lg border px-3 py-2 text-xs font-semibold transition ${category === item.id ? "border-amber-200/30 bg-amber-400/15 text-amber-100" : "border-white/5 bg-black/15 text-white/55 hover:bg-white/5 hover:text-white/80"}`}
            >
              {item.label}
            </button>
          ))}
        </div>
      </div>

      {myRow && (
        <div className="flex items-center gap-3 border-b border-amber-200/10 bg-amber-300/[0.06] px-4 py-3">
          <span className="flex h-8 w-8 items-center justify-center rounded-full border border-amber-200/20 bg-amber-400/15 text-sm font-bold text-amber-100">#{myRow.rank}</span>
          <HeraldicEmblem config={myRow.heraldry} seed={myRow.userId} size={34} />
          <div className="min-w-0 flex-1">
            <p className="truncate text-sm font-semibold text-amber-50">{myRow.playerName}</p>
            <p className="truncate text-xs text-white/50">{myRow.cityCount} ciudades · {contextFor(myRow, category)}</p>
          </div>
          <span className="shrink-0 text-sm font-bold text-amber-200">{myRow.primaryValue.toLocaleString()}</span>
        </div>
      )}

      {isLoading ? (
        <div className="py-8 text-center text-sm text-white/45">Calculando ranking del mundo...</div>
      ) : isError ? (
        <div className="py-8 text-center text-sm text-rose-300">No se pudo cargar el ranking.</div>
      ) : (
        <ul className="divide-y divide-white/5">
          {(data?.rankings ?? []).map((row) => {
            const isTopThree = row.rank <= 3;
            return (
              <li
                key={row.userId}
                onClick={() => !row.isMe && row.cityId && onOpenProfile?.(row.cityId)}
                className={`flex items-center gap-3 px-4 py-3 ${row.isMe ? "bg-amber-300/[0.06]" : row.cityId ? "cursor-pointer hover:bg-white/[0.035]" : ""}`}
              >
                <span className="flex w-7 shrink-0 flex-col items-center justify-center text-sm font-bold text-white/35">
                  {isTopThree ? <GameIcon name="medal" size={16} className={row.rank === 1 ? "text-amber-500" : row.rank === 2 ? "text-stone-400" : "text-amber-700"} /> : `#${row.rank}`}
                  {isTopThree && <span className="text-[8px] leading-none text-white/45">#{row.rank}</span>}
                </span>
                <HeraldicEmblem config={row.heraldry} seed={row.userId} size={34} />
                <div className="min-w-0 flex-1">
                  <p className={`truncate text-sm font-semibold ${row.isMe ? "text-amber-100" : "text-white/80"}`}>{row.playerName}</p>
                  <p className="truncate text-[11px] text-white/40">
                    {row.cityCount} ciudades{row.alliance ? ` · [${row.alliance.tag}] ${row.alliance.name}` : ""} · {contextFor(row, category)}
                  </p>
                </div>
                <span className={`shrink-0 text-sm font-bold ${row.isMe ? "text-amber-200" : "text-white/55"}`}>
                  {row.primaryValue.toLocaleString()}
                </span>
              </li>
            );
          })}
          {!data?.rankings.length && <li className="py-8 text-center text-sm text-white/45">Todavía no hay jugadores en este ranking.</li>}
        </ul>
      )}
    </Modal>
  );
}
