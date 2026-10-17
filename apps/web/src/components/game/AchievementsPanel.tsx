"use client";

import { useQuery } from "@tanstack/react-query";
import { Modal } from "@/components/ui/Modal";
import { GameIcon, type GameIconName } from "@/components/ui/GameIcon";
import { useI18n } from "@/i18n";

interface Achievement {
  key: string;
  title: string;
  summary: string;
  icon: string;
  points: number;
  unlocked: boolean;
  unlockedAt: string | null;
}

const ACHIEVEMENT_ICONS: Record<string, GameIconName> = {
  first_building: "hammer",
  first_victory: "combat",
  first_barbarian: "archer",
  join_alliance: "shield",
  level_5_building: "castle",
  level_10_building: "crown",
  top_100: "medal",
  spy_success: "spy",
  rally_join: "flag",
  wonder_control: "castle",
  "100_barbarian_kills": "axe",
  city_conqueror: "combat",
};

export function AchievementsPanel({ onClose }: { onClose: () => void }) {
  const { t } = useI18n();
  const { data, isLoading } = useQuery<{ achievements: Achievement[] }>({
    queryKey: ["achievements"],
    queryFn: async () => {
      const res = await fetch("/api/achievements", { credentials: "include" });
      return res.ok ? res.json() : { achievements: [] };
    },
  });

  const unlocked = (data?.achievements ?? []).filter((a) => a.unlocked);
  const locked = (data?.achievements ?? []).filter((a) => !a.unlocked);
  const totalPoints = unlocked.reduce((s, a) => s + a.points, 0);

  return (
    <Modal
      isOpen
      onClose={onClose}
      title={t("play.achievements.title")}
      subtitle={`${unlocked.length} ${t("play.achievements.unlocked")} · ${totalPoints} ${t("play.achievements.points")}`}
      headerIcon={<GameIcon name="trophy" size={20} className="text-white" />}
      contentClass="p-4 space-y-2"
    >
      {isLoading && <div className="py-8 text-center text-sm text-white/45">{t("play.achievements.loading")}</div>}

      {unlocked.length > 0 && (
        <p className="px-1 text-xs font-semibold uppercase tracking-wider text-amber-200/65">{t("play.achievements.unlockedSection")}</p>
      )}
      {unlocked.map((a) => (
          <div key={a.key} className="flex items-center gap-3 rounded-xl border border-amber-300/15 bg-amber-400/[0.06] p-3">
          <GameIcon name={ACHIEVEMENT_ICONS[a.key] ?? "trophy"} size={25} className="text-amber-500" />
          <div className="flex-1 min-w-0">
            <p className="text-sm font-bold text-amber-50">{a.title}</p>
            <p className="text-xs text-white/55">{a.summary}</p>
          </div>
          <span className="rounded-lg border border-amber-300/15 bg-amber-300/10 px-2 py-1 text-xs font-bold text-amber-200">+{a.points}p</span>
        </div>
      ))}

      {locked.length > 0 && (
        <p className="px-1 pt-2 text-xs font-semibold uppercase tracking-wider text-white/35">{t("play.achievements.lockedSection")}</p>
      )}
      {locked.map((a) => (
          <div key={a.key} className="flex items-center gap-3 rounded-xl border border-white/5 bg-black/15 p-3 opacity-60">
            <GameIcon name={ACHIEVEMENT_ICONS[a.key] ?? "trophy"} size={25} className="text-white/35" />
          <div className="flex-1 min-w-0">
            <p className="text-sm font-semibold text-white/60">{a.title}</p>
            <p className="text-xs text-white/35">{a.summary}</p>
          </div>
          <span className="text-xs font-medium text-white/35">+{a.points}p</span>
        </div>
      ))}
    </Modal>
  );
}
