"use client";

import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import { useGameStore } from "@/stores/gameStore";
import { useState, useEffect } from "react";
import { useToastStore } from "@/stores/toastStore";
import { useI18n } from "@/i18n";
import { GameIcon } from "@/components/ui/GameIcon";
import { ModalBase } from "@/components/ui/ModalBase";

interface Rally {
  id: string;
  createdByCityId: string;
  targetCityId?: string;
  targetCampId?: string;
  launchAt: string;
  status: string;
  participants: { cityId: string; units: { type: string; count: number }[] }[];
}

function useCountdown(target: string, launchingText: string) {
  const [diff, setDiff] = useState(new Date(target).getTime() - Date.now());
  useEffect(() => {
    const id = setInterval(() => setDiff(new Date(target).getTime() - Date.now()), 1000);
    return () => clearInterval(id);
  }, [target]);
  if (diff <= 0) return launchingText;
  const m = Math.floor(diff / 60000);
  const s = Math.floor((diff % 60000) / 1000);
  return `${m}:${s.toString().padStart(2, "0")}`;
}

function RallyCountdown({ rally, cityId, onJoin }: { rally: Rally; cityId: string; onJoin: (r: Rally) => void }) {
  const { t } = useI18n();
  const timer = useCountdown(rally.launchAt, t("play.rallyBanner.launching"));
  const alreadyJoined = rally.participants.some((p) => p.cityId === cityId);

  return (
    <div className="flex items-center gap-3 px-4 py-2 bg-red-600 text-white rounded-xl">
      <GameIcon name="flag" size={19} className="text-white" />
      <div className="flex-1 min-w-0">
        <p className="text-xs font-bold">{t("play.rallyBanner.title")}</p>
        <p className="text-[10px] opacity-80">{rally.participants.length} {t("play.rallyBanner.participants")}</p>
      </div>
      <span className="font-mono font-bold text-sm tabular-nums">{timer}</span>
      {!alreadyJoined && (
        <button
          onClick={() => onJoin(rally)}
          className="px-3 py-1 bg-white text-red-600 text-xs font-bold rounded-lg hover:bg-red-50 transition-colors"
        >
          {t("play.rallyBanner.join")}
        </button>
      )}
      {alreadyJoined && (
        <span className="px-3 py-1 bg-white/20 text-white text-xs font-bold rounded-lg">✓ {t("play.rallyBanner.joined")}</span>
      )}
    </div>
  );
}

export function RallyBanner() {
  const { t } = useI18n();
  const cityId = useGameStore((s) => s.cityId);
  const addToast = useToastStore((s) => s.addToast);
  const qc = useQueryClient();
  const [joiningRally, setJoiningRally] = useState<Rally | null>(null);

  const { data } = useQuery<{ rallies: Rally[] }>({
    queryKey: ["active-rallies", cityId],
    queryFn: async () => {
      if (!cityId) return { rallies: [] };
      const res = await fetch(`/api/rally/active?cityId=${cityId}`, { credentials: "include" });
      return res.ok ? res.json() : { rallies: [] };
    },
    enabled: !!cityId,
    refetchInterval: 15000,
  });

  const openRallies = (data?.rallies ?? []).filter((r) => r.status === "OPEN");

  if (openRallies.length === 0) return null;

  return (
    <div className="flex flex-col gap-2">
      {openRallies.map((r) => (
        <RallyCountdown
          key={r.id}
          rally={r}
          cityId={cityId ?? ""}
          onJoin={setJoiningRally}
        />
      ))}
      {joiningRally && (
        <JoinRallyModal
          rally={joiningRally}
          cityId={cityId ?? ""}
          onClose={() => setJoiningRally(null)}
          onSuccess={() => {
            setJoiningRally(null);
            qc.invalidateQueries({ queryKey: ["active-rallies", cityId] });
            addToast({ title: "Rally", message: t("play.rallyBanner.joined"), type: "success" });
          }}
        />
      )}
    </div>
  );
}

function JoinRallyModal({ rally, cityId, onClose, onSuccess }: {
  rally: Rally;
  cityId: string;
  onClose: () => void;
  onSuccess: () => void;
}) {
  const { t } = useI18n();
  const [units, setUnits] = useState<{ type: string; count: number }[]>([]);
  const { mutate, isPending } = useMutation({
    mutationFn: () =>
      fetch(`/api/rally/${rally.id}/join`, {
        method: "POST",
        credentials: "include",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ cityId, units: units.filter((u) => u.count > 0) }),
      }).then((r) => r.json()),
    onSuccess: (d) => {
      if (d.error) return;
      onSuccess();
    },
  });

  const UNIT_TYPES = ["WARRIOR", "ARCHER", "CAVALRY", "SIEGE"];

  return (
    <ModalBase
      isOpen
      onClose={onClose}
      title={t("play.rallyBanner.joinTitle")}
      size="xs"
      headerIcon={<GameIcon name="flag" size={20} className="text-amber-300" />}
    >
        <div className="space-y-3">
          <p className="text-sm text-white/60">{t("play.rallyBanner.troopsPrompt")}</p>
          {UNIT_TYPES.map((type) => {
            const u = units.find((x) => x.type === type);
            return (
              <div key={type} className="flex items-center gap-2">
                  <span className="w-20 text-xs text-white/60">{type}</span>
                <input
                  type="number"
                  min={0}
                  value={u?.count ?? 0}
                  onChange={(e) => {
                    const count = parseInt(e.target.value) || 0;
                    setUnits((prev) => {
                      const filtered = prev.filter((x) => x.type !== type);
                      return count > 0 ? [...filtered, { type, count }] : filtered;
                    });
                  }}
                  className="min-h-10 flex-1 rounded-lg border border-white/10 bg-black/30 px-3 py-1.5 text-sm text-white outline-none focus:border-amber-300/50"
                />
              </div>
            );
          })}
          <button
            onClick={() => mutate()}
            disabled={isPending || units.length === 0}
            className="min-h-11 w-full rounded-xl border border-rose-300/20 bg-rose-900/45 py-2.5 text-sm font-bold text-rose-100 hover:bg-rose-900/65 disabled:opacity-50"
          >
            {t("play.rallyBanner.confirmJoin")}
          </button>
        </div>
    </ModalBase>
  );
}
