"use client";

import { useState, memo } from "react";
import { useI18n } from "@/i18n";
import { MobileResourcePills } from "./MobileResourcePills";
import { SeasonHUD } from "@/components/game/SeasonHUD";
import { SidebarNavIcon } from "@/components/ui/SidebarNavIcon";
import { ChecklistIcon, WonderIcon, LaurelsIcon, FeedIcon, GearIcon, SpeechIcon } from "./HudIcons";
import { DailyEventBanner } from "@/components/game/DailyEventBanner";
import { useViewportTier } from "@/hooks/useViewportTier";
import { TerrainProductionBadge } from "./TerrainProductionBadge";
import { GameIcon } from "@/components/ui/GameIcon";
import { KenneyIcon } from "@/components/ui/KenneyIcon";
import type { HudActions } from "./hudTypes";
import { HeraldicEmblem } from "@/components/HeraldicEmblem";
import { MarchSidebar } from "./MarchSidebar";

// Keep the status readable in landscape without taking over the play area.
// City plaque sits immediately below the strip.
const STRIP_H: Record<string, number> = { xs: 42, sm: 46, md: 50 };
// Dock height per tier
const DOCK_H: Record<string, number> = { xs: 56, sm: 60, md: 64 };

export const MobileHUD = memo(function MobileHUD({
  activeView,
  onViewChange,
  cityName,
  playerName,
  playerHandle,
  playerHeraldry,
  onRename,
  unreadCount,
  onOpenMail,
  onOpenAlliance,
  onOpenQuests,
  onOpenDailyQuests,
  onOpenRankings,
  onOpenWonder,
  onOpenAchievements,
  onOpenActivityFeed,
  onOpenSettings,
  onOpenChat,
  onOpenMarket,
  onOpenWeeklyEvents,
}: HudActions) {
  const { t } = useI18n();
  const [isMoreOpen, setIsMoreOpen] = useState(false);
  const tier = useViewportTier();
  const stripH = STRIP_H[tier] ?? 46;
  const dockH  = DOCK_H[tier]  ?? 60;
  const showLabels = true;

  const openFromSheet = (open: () => void) => {
    setIsMoreOpen(false);
    open();
  };

  // Less frequent destinations stay in the More sheet to keep the dock usable.
  const moreItems = [
    { icon: <SpeechIcon className="h-5 w-5" />,      label: t("play.chat.title"),             onClick: onOpenChat },
    { icon: <SidebarNavIcon id="alliance" size={20} />, label: t("play.sidebar.alliances"), onClick: onOpenAlliance },
    { icon: <SidebarNavIcon id="summary" size={20} />, label: t("play.sidebar.ranking"),        onClick: onOpenRankings },
    { icon: <ChecklistIcon className="h-5 w-5" />,      label: t("play.sidebar.dailyQuests"),   onClick: onOpenDailyQuests },
    { icon: <WonderIcon className="h-5 w-5" />,         label: t("play.sidebar.wonder"),        onClick: onOpenWonder },
    { icon: <LaurelsIcon className="h-5 w-5" />,        label: t("play.sidebar.achievements"),  onClick: onOpenAchievements },
    { icon: <FeedIcon className="h-5 w-5" />,           label: t("play.sidebar.feed"),          onClick: onOpenActivityFeed },
    ...(onOpenMarket ? [{ icon: <SidebarNavIcon id="market" size={20} />, label: t("play.sidebar.market"), onClick: onOpenMarket }] : []),
    ...(onOpenWeeklyEvents ? [{ icon: <GameIcon name="calendar" size={20} className="text-amber-200" />, label: t("play.weeklyEvents.title"), onClick: onOpenWeeklyEvents }] : []),
    { icon: <GearIcon className="h-5 w-5" />,           label: t("play.settings.title"),        onClick: onOpenSettings },
  ];

  // Keep the five most-used destinations visible at every phone width.
  const iconSz = tier === "xs" ? 20 : tier === "sm" ? 21 : 22;

  const dockItems = [
    {
      id: "pueblo",
      label: t("play.sidebar.village"),
      icon: <SidebarNavIcon id="village" size={iconSz} />,
      active: activeView === "pueblo",
      onClick: () => onViewChange("pueblo"),
    },
    {
      id: "mapa",
      label: t("play.sidebar.map"),
      icon: <SidebarNavIcon id="map" size={iconSz} />,
      active: activeView === "mapa",
      onClick: () => onViewChange("mapa"),
    },
    {
      id: "mail",
      label: t("play.sidebar.mail"),
      icon: <SidebarNavIcon id="mail" size={iconSz} />,
      badge: unreadCount,
      active: false,
      onClick: onOpenMail,
    },
    {
      id: "quests",
      label: t("play.quests.title"),
      icon: <SidebarNavIcon id="quests" size={iconSz} />,
      active: false,
      onClick: onOpenQuests,
    },
    {
      id: "more",
      label: t("play.mobile.more"),
      icon: <KenneyIcon name="menu" size={21} className="text-amber-200" />,
      active: isMoreOpen,
      onClick: () => setIsMoreOpen((v) => !v),
    },
  ];

  return (
    <>
      {/* ── Horizontal resource strip + notification entry ──────────────── */}
      <MobileResourcePills />
      <MarchSidebar compact />

          {/* ── City identity and quick status share one swipeable row ───────── */}
      <div
        className="mobile-hud-info pointer-events-none fixed inset-x-2 z-[44]"
        style={{ top: `calc(env(safe-area-inset-top, 0px) + ${stripH + 6}px)` }}
      >
        <div className="mobile-hud-info-track pointer-events-auto">
          <button
            type="button"
            className="mobile-hud-city-chip"
            title={t("play.sidebar.renameMobile")}
            aria-label={`${cityName || t("play.sidebar.village")}, ${playerName} (@${playerHandle}). ${t("play.sidebar.renameMobile")}`}
            onClick={onRename}
          >
            <span className="mobile-city-copy">
              <span className="mobile-city-name truncate">{cityName || t("play.sidebar.village")}</span>
              <span className="mobile-player-name truncate">{playerName} <span>@{playerHandle}</span></span>
            </span>
            <span className="mobile-city-flag" aria-hidden="true">
              {playerHeraldry ? <HeraldicEmblem config={playerHeraldry} display="city-banner" size={34} /> : <SidebarNavIcon id="village" size={22} />}
            </span>
          </button>
          <span className="shrink-0"><SeasonHUD compact /></span>
          <span className="shrink-0"><TerrainProductionBadge compact /></span>
          <span className="mobile-hud-event shrink-0"><DailyEventBanner compact onOpenSchedule={onOpenWeeklyEvents} /></span>
        </div>
      </div>

      {/* ── Bottom navigation dock ────────────────────────────────────────── */}
      <nav
        className="mobile-hud-bottom-nav pointer-events-auto fixed inset-x-2 z-[60] flex items-center rounded-2xl"
        aria-label={t("play.hud.navigation")}
        style={{
          bottom: "calc(env(safe-area-inset-bottom, 0px) + 8px)",
          height: `${dockH}px`,
        }}
      >
        {dockItems.map((item) => (
          <button
            key={item.id}
            type="button"
            onClick={item.onClick}
            aria-label={item.label}
            aria-current={item.active && item.id !== "more" ? "page" : undefined}
            aria-expanded={item.id === "more" ? isMoreOpen : undefined}
            className={`mobile-hud-nav-item relative flex min-w-0 flex-1 flex-col items-center justify-center gap-[2px] transition-colors duration-150 ${
              item.active ? "is-active text-amber-300" : "text-white/70 active:text-white/90"
            }`}
            style={{
              height: "100%",
              WebkitTapHighlightColor: "transparent",
            }}
          >
            {item.active && (
              <span className="absolute inset-x-1 inset-y-1 rounded-xl bg-amber-400/15" />
            )}
            {item.badge !== undefined && item.badge > 0 && (
              <span className="absolute top-1 right-[16%] z-10 flex h-[14px] min-w-[14px] items-center justify-center rounded-full bg-rose-500 px-1 text-[8px] font-bold text-white leading-none">
                {item.badge > 99 ? "99+" : item.badge}
              </span>
            )}
            <span className="relative">{item.icon}</span>
            {showLabels && (
              <span
                className="relative truncate px-0.5 font-semibold leading-none tracking-wide"
                style={{ fontSize: `clamp(9px, 2.1vw, 11px)` }}
              >
                {item.label}
              </span>
            )}
          </button>
        ))}
      </nav>

      {/* ── "Más" sheet for infrequent destinations ──────────────────────── */}
      {isMoreOpen && (
        <div className="fixed inset-0 z-[59]" onClick={() => setIsMoreOpen(false)}>
          <div className="absolute inset-0 bg-black/50 backdrop-blur-[2px]" />
          <div
            className="absolute inset-x-0 rounded-t-2xl border-t border-white/10 bg-[#0b0f0f]/95 backdrop-blur-xl px-3 pt-2 pb-3 shadow-[0_-18px_50px_rgba(0,0,0,0.6)]"
            style={{ bottom: `calc(${dockH + 12}px + env(safe-area-inset-bottom, 0px))`, maxHeight: "min(58dvh, 440px)", overflowY: "auto" }}
            onClick={(e) => e.stopPropagation()}
          >
            <div className="mx-auto mb-3 h-1 w-10 rounded-full bg-white/20" />
            <div className="mobile-hud-more-grid grid gap-2">
              {moreItems.slice(0, -1).map((item) => (
                <button
                  key={item.label}
                  type="button"
                  onClick={() => openFromSheet(item.onClick)}
                  className="flex min-h-[58px] flex-col items-center justify-center gap-1 rounded-xl border border-white/8 bg-white/[0.04] px-1 py-2 text-white/80 active:bg-white/10"
                >
                  <span style={{ fontSize: 19 }}>{item.icon}</span>
                  <span className="text-[10px] font-medium leading-tight text-center">{item.label}</span>
                </button>
              ))}
            </div>
            {/* Settings — separated at the bottom */}
            {moreItems.length > 0 && (() => {
              const settings = moreItems[moreItems.length - 1];
              return (
                <div className="mt-2 border-t border-white/8 pt-2">
                  <button
                    type="button"
                    onClick={() => openFromSheet(settings.onClick)}
                    className="flex w-full items-center gap-3 rounded-xl border border-white/8 bg-white/[0.04] px-3 py-2 text-white/70 active:bg-white/10"
                  >
                    <span style={{ fontSize: 18 }}>{settings.icon}</span>
                    <span className="text-[11px] font-medium">{settings.label}</span>
                  </button>
                </div>
              );
            })()}
          </div>
        </div>
      )}
    </>
  );
});
