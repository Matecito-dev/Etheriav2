"use client";

import type { ReactNode } from "react";
import { useState } from "react";
import { useGameStore } from "@/stores/gameStore";
import { useTechs, useResearchTech, type TechData } from "@/hooks/useCity";
import { formatTime } from "@/lib/constants";
import { Panel } from "@/components/ui/Panel";
import { PanelHeader } from "@/components/ui/PanelHeader";
import { TabBar } from "@/components/ui/TabBar";
import { Badge } from "@/components/ui/Badge";
import { ProgressBar } from "@/components/ui/ProgressBar";
import { toastError, toastSuccess } from "@/stores/toastStore";
import { useCountdown } from "@/hooks/useCountdown";
import { ResourceIconSVG } from "@/components/village/ResourceIconSVG";
import { SidebarNavIcon } from "@/components/ui/SidebarNavIcon";
import { GameIcon, getTechGameIconName } from "@/components/ui/GameIcon";

type Category = "ECONOMY" | "MILITARY" | "DEFENSE";

const CATEGORY_LABELS: Record<Category, string> = {
  ECONOMY: "Economy",
  MILITARY: "Military",
  DEFENSE: "Defense",
};

const CATEGORY_ICONS: Record<Category, ReactNode> = {
  ECONOMY: <ResourceIconSVG type="gold" size={16} />,
  MILITARY: <SidebarNavIcon id="army" size={18} />,
  DEFENSE: <GameIcon name="shield" size={18} className="text-blue-300" />,
};

const CATEGORY_COLORS: Record<Category, string> = {
  ECONOMY: "text-emerald-400",
  MILITARY: "text-red-400",
  DEFENSE: "text-blue-400",
};

export function ResearchPanel() {
  const [tab, setTab] = useState<Category>("ECONOMY");
  const cityId = useGameStore((s) => s.cityId);
  const setShowResearch = useGameStore((s) => s.setShowResearch);

  if (!cityId) return null;

  return (
    <div className="pointer-events-auto absolute bottom-4 left-[380px] z-20">
      <Panel variant="wood" animation="slide-left" className="w-[380px] max-h-[480px] flex flex-col">
        <PanelHeader
          title="Research Lab"
          icon={<SidebarNavIcon id="research" size={24} />}
          onClose={() => setShowResearch(false)}
        />

        <div aria-hidden="true" className="mx-4 h-px bg-gradient-to-r from-transparent via-amber-200/45 to-transparent" />

        <TabBar
          tabs={(Object.keys(CATEGORY_LABELS) as Category[]).map((cat) => ({
            id: cat,
            label: CATEGORY_LABELS[cat],
            icon: CATEGORY_ICONS[cat],
          }))}
          activeTab={tab}
          onChange={(id) => setTab(id as Category)}
        />

        <div className="p-3 overflow-y-auto flex-1">
          <TechList cityId={cityId} category={tab} />
        </div>
      </Panel>
    </div>
  );
}

function TechList({ cityId, category }: { cityId: string; category: Category }) {
  const { data, isLoading } = useTechs(cityId);
  const researchMutation = useResearchTech();

  if (isLoading) {
    return (
      <div className="flex items-center justify-center py-8">
        <div className="text-center">
          <GameIcon name="research" size={26} className="animate-pulse text-etheria-gold" />
          <p className="text-xs text-etheria-text-dim mt-2">Loading technologies...</p>
        </div>
      </div>
    );
  }

  const techs = data?.techs?.filter((t) => t.category === category) ?? [];
  const activeResearch = data?.activeResearch;

  return (
    <div className="space-y-2">
      {activeResearch && (
        <ActiveResearchCard activeResearch={activeResearch} techs={techs} />
      )}

      {techs.length === 0 && (
        <div className="text-etheria-text-dim text-sm text-center py-6">No technologies available</div>
      )}

      {techs.map((tech) => (
        <TechCard
          key={tech.techId}
          tech={tech}
          isResearching={activeResearch?.techId === tech.techId}
          onResearch={() => {
            researchMutation.mutate(
              { cityId, techId: tech.techId },
              {
                onSuccess: () => {
                  toastSuccess("Research Started", `${tech.name} is now being researched.`);
                },
                onError: (err) => {
                  toastError("Research Failed", err.message);
                },
              }
            );
          }}
          isPending={researchMutation.isPending}
        />
      ))}
    </div>
  );
}

function ActiveResearchCard({ activeResearch, techs }: { activeResearch: { techId: string; targetLevel: number; completesAt: string }; techs: TechData[] }) {
  const { remaining, progress } = useCountdown(activeResearch.completesAt);
  const seconds = remaining() ?? 0;
  const tech = techs.find((t) => t.techId === activeResearch.techId);

  return (
    <div className="bg-amber-900/20 border border-amber-700/40 rounded-lg p-3 mb-3">
      <div className="flex items-center justify-between mb-2">
        <span className="text-[10px] text-amber-400 font-bold uppercase tracking-wider">Researching</span>
        <span className="text-[10px] font-mono text-amber-400">{formatTime(seconds)}</span>
      </div>
      <div className="text-sm text-etheria-text mb-1">
        {tech?.name ?? activeResearch.techId} → Level {activeResearch.targetLevel}
      </div>
      <ProgressBar value={progress(new Date())} max={100} size="sm" color="gold" />
    </div>
  );
}

function TechCard({
  tech,
  isResearching,
  onResearch,
  isPending,
}: {
  tech: TechData;
  isResearching: boolean;
  onResearch: () => void;
  isPending: boolean;
}) {
  const isMaxed = tech.currentLevel >= tech.maxLevel;
  const canResearch = tech.canResearch && !isResearching && !isPending;
  const techIcon = getTechGameIconName(tech.techId);

  return (
    <div className={`rounded-lg border p-3 transition-all ${
      isResearching
        ? "bg-amber-900/20 border-amber-700/40 shadow-[0_0_12px_rgba(251,191,36,0.1)]"
        : isMaxed
        ? "bg-emerald-900/10 border-emerald-700/30"
        : "bg-etheria-bg-light/30 border-etheria-border/50 hover:border-etheria-border-light"
    }`}>
      <div className="flex items-start justify-between gap-2">
        <div className="relative grid h-11 w-11 shrink-0 place-items-center">
          <span aria-hidden="true" className="absolute inset-0 rounded-full border border-amber-200/25 bg-[radial-gradient(circle_at_35%_30%,rgba(226,190,115,.18),rgba(7,16,14,.94)_72%)] shadow-[inset_0_0_0_2px_rgba(209,166,83,.07)]" />
          <GameIcon name={techIcon} size={22} className="relative z-10 text-amber-200" />
        </div>
        <div className="flex-1 min-w-0">
          <div className="flex items-center gap-2 mb-0.5">
            <span className={`text-[9px] font-bold uppercase ${CATEGORY_COLORS[tech.category as Category]}`}>
              {tech.category}
            </span>
            <Badge variant={isMaxed ? "green" : "gray"} size="sm">
              L{tech.currentLevel}/{tech.maxLevel}
            </Badge>
          </div>
          <h4 className="text-sm font-bold text-etheria-text">{tech.name}</h4>
          <p className="text-[11px] text-etheria-text-dim mt-0.5 leading-relaxed">{tech.description}</p>
        </div>

        {!isMaxed && (
          <button
            onClick={onResearch}
            disabled={!canResearch}
            className={`etheria-action-button shrink-0 px-4 py-2 text-[10px] font-bold uppercase tracking-wider transition-all disabled:cursor-not-allowed ${
              canResearch
                ? ""
                : "opacity-55"
            }`}
          >
            {isResearching ? "..." : "Research"}
          </button>
        )}
      </div>

      {!isMaxed && tech.nextLevelCost && (
        <div className="mt-2 flex flex-wrap gap-x-3 gap-y-1 text-[10px]">
          <span className="text-etheria-text-dim">Cost:</span>
          {tech.nextLevelCost.gold > 0 && (
            <span className="inline-flex items-center gap-1 text-amber-400"><ResourceIconSVG type="gold" size={12} /> {tech.nextLevelCost.gold.toLocaleString()}</span>
          )}
          {tech.nextLevelCost.wood > 0 && (
            <span className="inline-flex items-center gap-1 text-emerald-400"><ResourceIconSVG type="wood" size={12} /> {tech.nextLevelCost.wood.toLocaleString()}</span>
          )}
          {tech.nextLevelCost.stone > 0 && (
            <span className="inline-flex items-center gap-1 text-etheria-stone"><ResourceIconSVG type="stone" size={12} /> {tech.nextLevelCost.stone.toLocaleString()}</span>
          )}
          {tech.nextLevelCost.food > 0 && (
            <span className="inline-flex items-center gap-1 text-etheria-food"><ResourceIconSVG type="food" size={12} /> {tech.nextLevelCost.food.toLocaleString()}</span>
          )}
          {tech.nextLevelTime && (
            <span className="text-etheria-text-dim ml-auto">
              <span className="inline-flex items-center gap-1"><GameIcon name="hourglass" size={12} />{formatTime(tech.nextLevelTime)}</span>
            </span>
          )}
        </div>
      )}

      {!canResearch && !isMaxed && tech.researchBlockedReason && (
        <div className="mt-1.5 text-[10px] text-red-400">{tech.researchBlockedReason}</div>
      )}
    </div>
  );
}
