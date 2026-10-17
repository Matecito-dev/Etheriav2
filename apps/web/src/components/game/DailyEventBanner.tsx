"use client";

import { useQuery } from "@tanstack/react-query";
import { useState, useEffect } from "react";
import { useI18n } from "@/i18n";
import { GameIcon, getDailyEventGameIconName } from "@/components/ui/GameIcon";

interface EventInfo {
  id: string;
  name: string;
  summary: string;
  icon: string;
  color: string;
  endsAt?: string;
  startsAt?: string;
}

interface EventsResponse {
  current: (EventInfo & { endsAt: string }) | null;
  today: (EventInfo & { startsAt: string; endsAt: string }) | null;
  next: (EventInfo & { startsAt: string }) | null;
}

function useCountdownStr(target: string | undefined) {
  const [str, setStr] = useState("");
  useEffect(() => {
    if (!target) return;
    const update = () => {
      const diff = new Date(target).getTime() - Date.now();
      if (diff <= 0) { setStr(""); return; }
      const h = Math.floor(diff / 3600000);
      const m = Math.floor((diff % 3600000) / 60000);
      const s = Math.floor((diff % 60000) / 1000);
      setStr(h > 0 ? `${h}h ${m}m` : `${m}m ${s}s`);
    };
    update();
    const id = setInterval(update, 1000);
    return () => clearInterval(id);
  }, [target]);
  return str;
}

export function DailyEventBanner({ compact, onOpenSchedule }: { compact?: boolean; onOpenSchedule?: () => void } = {}) {
  const { locale } = useI18n();
  const { data } = useQuery<EventsResponse>({
    queryKey: ["daily-events"],
    queryFn: async () => {
      const res = await fetch("/api/events/current");
      return res.ok ? res.json() : { current: null, today: null, next: null };
    },
    refetchInterval: 60000,
    staleTime: 30000,
  });

  const activeEvent = data?.current;
  const todayEvent = data?.today;
  const nextEvent = data?.next;
  const countdownEnds = useCountdownStr(activeEvent?.endsAt);
  const countdownStarts = useCountdownStr(todayEvent?.startsAt);

  if (!data) return null;

  if (activeEvent) {
    return (
      <button
        onClick={onOpenSchedule}
        className="flex items-center gap-2 px-3 py-1.5 rounded-xl text-white text-xs font-semibold animate-pulse-slow cursor-pointer"
        style={{ background: activeEvent.color }}
      >
        <GameIcon name={getDailyEventGameIconName(activeEvent.id)} size={17} className="text-white" />
        {!compact && <span>{activeEvent.name}</span>}
        {!compact && <span className="opacity-80">— {countdownEnds}</span>}
        {compact && <span className="font-bold">{activeEvent.name}</span>}
      </button>
    );
  }

  if (todayEvent && countdownStarts) {
    return (
      <button
        onClick={onOpenSchedule}
        className="flex items-center gap-2 px-3 py-1.5 rounded-xl bg-white/10 text-white/70 text-xs font-medium cursor-pointer"
      >
        <GameIcon name={getDailyEventGameIconName(todayEvent.id)} size={17} className="text-white/75" />
        {!compact && <><span className="hidden sm:inline">{todayEvent.name} en</span><span className="font-bold text-white/85">{countdownStarts}</span></>}
        {compact && <span className="font-bold text-white/85">{countdownStarts}</span>}
      </button>
    );
  }

  if (nextEvent) {
    const tomorrow = new Date(nextEvent.startsAt).toLocaleDateString(locale, { weekday: "short" });
    return (
      <button
        onClick={onOpenSchedule}
        className="flex items-center gap-2 px-3 py-1.5 rounded-xl bg-white/10 text-white/60 text-xs cursor-pointer"
      >
        <GameIcon name={getDailyEventGameIconName(nextEvent.id)} size={17} className="text-white/60" />
        {!compact && <span className="hidden sm:inline">{nextEvent.name} — {tomorrow} 20:00</span>}
      </button>
    );
  }

  return null;
}
