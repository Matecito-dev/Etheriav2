"use client";

import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import { useGameStore } from "@/stores/gameStore";
import { useToastStore } from "@/stores/toastStore";
import { Modal } from "@/components/ui/Modal";
import { GameIcon } from "@/components/ui/GameIcon";

interface Wonder {
  id: string;
  holderAllianceId: string | null;
  holderAllianceName: string | null;
  holderCityId: string | null;
  holderCityName: string | null;
  daysControlled: number;
  daysToWin: number;
  controlStartedAt: string | null;
}

export function WonderPanel({ onClose }: { onClose: () => void }) {
  const cityId = useGameStore((s) => s.cityId);
  const addToast = useToastStore((s) => s.addToast);
  const qc = useQueryClient();

  const { data, isLoading } = useQuery<{ wonder: Wonder }>({
    queryKey: ["wonder"],
    queryFn: async () => {
      const res = await fetch("/api/wonder", { credentials: "include" });
      return res.ok ? res.json() : { wonder: null };
    },
    refetchInterval: 30000,
  });

  const attack = useMutation({
    mutationFn: () =>
      fetch("/api/wonder/attack", {
        method: "POST",
        credentials: "include",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ cityId, units: [] }),
      }).then((r) => r.json()),
    onSuccess: (d) => {
      if (d.error) { addToast({ title: "Error", message: d.error, type: "error" }); return; }
      addToast({ title: "Wonder", message: d.message ?? "¡Control capturado!", type: "success" });
      qc.invalidateQueries({ queryKey: ["wonder"] });
    },
  });

  const wonder = data?.wonder;
  const pct = wonder ? Math.min(100, (wonder.daysControlled / wonder.daysToWin) * 100) : 0;

  return (
    <Modal
      isOpen
      onClose={onClose}
      title="La Maravilla"
      subtitle={`Controla ${wonder?.daysToWin ?? 7} días para ganar la temporada`}
      headerIcon={<GameIcon name="castle" size={20} className="text-white" />}
    >
      <div className="p-5">
        {isLoading ? (
          <div className="py-8 text-center text-stone-400">Cargando...</div>
        ) : wonder ? (
          <>
            <div className="text-center mb-4">
          <GameIcon name="castle" size={48} className="mb-2 text-amber-300" />
              {wonder.holderAllianceName ? (
                <>
                <p className="text-sm font-bold text-amber-50">{wonder.holderAllianceName}</p>
                <p className="text-xs text-white/55">controla La Maravilla desde {wonder.holderCityName}</p>
                </>
              ) : (
                <p className="text-sm text-white/55">La Maravilla no tiene dueño</p>
              )}
            </div>

            <div className="mb-4 rounded-2xl border border-amber-200/10 bg-amber-300/[0.05] p-3">
              <div className="mb-1 flex justify-between text-xs text-white/65">
                <span>Progreso de conquista</span>
                <span className="font-bold">{wonder.daysControlled}/{wonder.daysToWin} días</span>
              </div>
              <div className="h-3 overflow-hidden rounded-full bg-black/35">
                <div
                  className="h-full rounded-full bg-gradient-to-r from-amber-400 to-yellow-500 transition-all"
                  style={{ width: `${pct}%` }}
                />
              </div>
              {pct >= 100 && (
                <p className="mt-2 flex items-center justify-center gap-1 text-center text-xs font-bold text-amber-700"><GameIcon name="crown" size={14} />¡Esta alianza ganó la temporada!</p>
              )}
            </div>

            <button
              onClick={() => attack.mutate()}
              disabled={attack.isPending}
              className="min-h-11 w-full rounded-xl border border-amber-200/20 bg-amber-500/90 py-3 font-bold text-[#17130a] transition-colors hover:bg-amber-300 disabled:opacity-50"
            >
              <span className="inline-flex items-center justify-center gap-2"><GameIcon name="combat" size={18} />Atacar La Maravilla</span>
            </button>
            <p className="mt-2 text-center text-xs text-white/40">Requiere estar en una alianza</p>
          </>
        ) : (
          <div className="text-center text-stone-400 py-8">No se pudo cargar La Maravilla</div>
        )}
      </div>
    </Modal>
  );
}
