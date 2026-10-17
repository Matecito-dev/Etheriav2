"use client";

import { useEffect, memo, useState, type ReactNode } from "react";
import { useI18n } from "@/i18n";
import { ResourceBar } from "@/components/ui/ResourceBar";
import { SeasonHUD } from "@/components/game/SeasonHUD";
import { ActiveBuffsPanel } from "@/components/game/ActiveBuffsPanel";
import { DailyEventBanner } from "@/components/game/DailyEventBanner";
import { NotificationBell } from "@/components/game/NotificationBell";
import { SidebarNavIcon } from "@/components/ui/SidebarNavIcon";
import { GameIcon } from "@/components/ui/GameIcon";
import { KenneyIcon } from "@/components/ui/KenneyIcon";
import { ChecklistIcon, WonderIcon, LaurelsIcon, FeedIcon, GearIcon, SpeechIcon } from "./HudIcons";
import { MarchSidebar } from "./MarchSidebar";
import { TerrainProductionBadge } from "./TerrainProductionBadge";
import type { HudActions } from "./hudTypes";
import { HeraldicEmblem } from "@/components/HeraldicEmblem";

type Destination = {
  key: string;
  icon: ReactNode;
  label: string;
  onClick: () => void;
  active?: boolean;
  badge?: number;
  title?: string;
};

export const DesktopHUD = memo(function DesktopHUD({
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

  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      const target = e.target as HTMLElement | null;
      if (target && (target.tagName === "INPUT" || target.tagName === "TEXTAREA" || target.isContentEditable)) return;
      if (e.metaKey || e.ctrlKey || e.altKey) return;
      const key = e.key.toLowerCase();
      if (key === "m") onViewChange("mapa");
      else if (key === "v") onViewChange("pueblo");
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [onViewChange]);

  const primaryItems: Destination[] = [
    { key: "pueblo", icon: <SidebarNavIcon id="village" size={21} />, label: t("play.sidebar.village"), onClick: () => onViewChange("pueblo"), active: activeView === "pueblo", title: `${t("play.sidebar.village")} (V)` },
    { key: "mapa", icon: <SidebarNavIcon id="map" size={21} />, label: t("play.sidebar.map"), onClick: () => onViewChange("mapa"), active: activeView === "mapa", title: `${t("play.sidebar.map")} (M)` },
    { key: "mail", icon: <SidebarNavIcon id="mail" size={21} />, label: t("play.sidebar.mail"), onClick: onOpenMail, badge: unreadCount },
    { key: "alliance", icon: <SidebarNavIcon id="alliance" size={21} />, label: t("play.sidebar.alliances"), onClick: onOpenAlliance },
    { key: "quests", icon: <SidebarNavIcon id="quests" size={21} />, label: t("play.quests.title"), onClick: onOpenQuests },
  ];

  const moreItems: Destination[] = [
    { key: "chat", icon: <SpeechIcon className="h-5 w-5" />, label: t("play.chat.title"), onClick: onOpenChat },
    ...(onOpenMarket ? [{ key: "market", icon: <SidebarNavIcon id="market" size={21} />, label: t("play.sidebar.market"), onClick: onOpenMarket }] : []),
    { key: "daily", icon: <ChecklistIcon className="h-5 w-5" />, label: t("play.sidebar.dailyQuests"), onClick: onOpenDailyQuests },
    { key: "achievements", icon: <LaurelsIcon className="h-5 w-5" />, label: t("play.sidebar.achievements"), onClick: onOpenAchievements },
    { key: "wonder", icon: <WonderIcon className="h-5 w-5" />, label: t("play.sidebar.wonder"), onClick: onOpenWonder },
    { key: "ranking", icon: <SidebarNavIcon id="summary" size={21} />, label: t("play.sidebar.ranking"), onClick: onOpenRankings },
    { key: "feed", icon: <FeedIcon className="h-5 w-5" />, label: t("play.sidebar.feed"), onClick: onOpenActivityFeed },
    ...(onOpenWeeklyEvents ? [{ key: "events", icon: <ChecklistIcon className="h-5 w-5" />, label: t("play.weeklyEvents.title"), onClick: onOpenWeeklyEvents }] : []),
    { key: "settings", icon: <GearIcon className="h-5 w-5" />, label: t("play.settings.title"), onClick: onOpenSettings },
  ];

  const openDestination = (item: Destination) => {
    setIsMoreOpen(false);
    item.onClick();
  };

  return (
    <>
      <div className="desktop-hud-shell pointer-events-none">
        <div className="desktop-hud-grid">
          <button
            type="button"
            onDoubleClick={onRename}
            title={t("play.sidebar.renameHint")}
            className="desktop-player-plaque pointer-events-auto"
          >
            <span className="desktop-player-avatar" aria-hidden="true">
              {playerHeraldry ? <HeraldicEmblem config={playerHeraldry} display="shield" size={31} /> : <SidebarNavIcon id="village" size={23} />}
            </span>
            <span className="desktop-player-copy">
              <span className="desktop-player-city">{cityName || t("play.sidebar.village")}</span>
              <span className="desktop-player-name">{playerName || t("play.sidebar.village")}</span>
              <span className="desktop-player-handle">@{playerHandle || "commander"}</span>
            </span>
            <span className="desktop-player-flag" role="img" aria-label="Bandera de la ciudad">
              {playerHeraldry ? <HeraldicEmblem config={playerHeraldry} display="city-banner" size={43} /> : <SidebarNavIcon id="village" size={27} />}
            </span>
          </button>

          <div className="desktop-resource-wide pointer-events-auto">
            <ResourceBar />
          </div>

          <div className="desktop-hud-actions pointer-events-auto">
            <div className="desktop-status-chip"><SeasonHUD compact /></div>
            <div className="desktop-status-chip desktop-status-production"><TerrainProductionBadge compact /></div>
            <div className="desktop-status-chip desktop-status-buffs"><ActiveBuffsPanel /></div>
            <div className="desktop-status-chip desktop-status-event"><DailyEventBanner compact onOpenSchedule={onOpenWeeklyEvents} /></div>
            <NotificationBell />
            <button
              type="button"
              onClick={onOpenSettings}
              title={t("play.settings.title")}
              aria-label={t("play.settings.title")}
              className="desktop-settings-button"
            >
              <GearIcon className="h-5 w-5" />
            </button>
          </div>
        </div>

        {isMoreOpen && <button type="button" className="desktop-hud-more-backdrop" aria-label={t("play.mobile.more")} onClick={() => setIsMoreOpen(false)} />}
        <div className="desktop-hud-nav-shell">
          {isMoreOpen && (
            <div className="desktop-hud-more-panel" role="dialog" aria-label={t("play.mobile.more")}>
              <div className="desktop-hud-more-heading">
                <span className="desktop-more-title"><GameIcon name="laurel-crown" size={20} className="text-amber-200" />{t("play.mobile.more")}</span>
                <button type="button" onClick={() => setIsMoreOpen(false)} aria-label="Cerrar"><KenneyIcon name="close" size={13} /></button>
              </div>
              <div className="desktop-hud-more-grid">
                {moreItems.map((item) => (
                  <button key={item.key} type="button" onClick={() => openDestination(item)}>
                    <span className="desktop-hud-more-icon">{item.icon}</span>
                    <span>{item.label}</span>
                  </button>
                ))}
              </div>
            </div>
          )}
          <nav className="desktop-hud-nav" aria-label={t("play.hud.navigation")}>
            {primaryItems.map((item) => (
              <button
                key={item.key}
                type="button"
                onClick={item.onClick}
                title={item.title ?? item.label}
                aria-label={item.label}
                aria-current={item.active ? "page" : undefined}
                className={`desktop-hud-nav-item ${item.active ? "is-active" : ""}`}
              >
                <span className="desktop-hud-nav-icon relative">{item.icon}</span>
                <span className="desktop-hud-nav-label">{item.label}</span>
                {item.badge !== undefined && item.badge > 0 && <span className="desktop-hud-nav-badge">{item.badge > 99 ? "99+" : item.badge}</span>}
              </button>
            ))}
            <button type="button" onClick={() => setIsMoreOpen((value) => !value)} aria-label={t("play.mobile.more")} aria-expanded={isMoreOpen} className={`desktop-hud-nav-item ${isMoreOpen ? "is-active" : ""}`}>
              <span className="desktop-hud-nav-icon"><KenneyIcon name="menu" size={21} className="text-amber-200" /></span>
              <span className="desktop-hud-nav-label">{t("play.mobile.more")}</span>
            </button>
          </nav>
        </div>
      </div>

      <MarchSidebar />
    </>
  );
});
