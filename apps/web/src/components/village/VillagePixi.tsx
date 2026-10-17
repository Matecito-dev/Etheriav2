"use client";

import { useEffect, useRef, useMemo, memo } from "react";
import { Application, Assets, Container, Graphics, Sprite, Text, Texture } from "pixi.js";
import { Viewport } from "pixi-viewport";
import { hapticLight } from "@/lib/native";
import type { BuildingType } from "@etheria/shared";
import {
  getVillageBuildingFrame,
  normalizeVillageLayout,
  resolveVillageRenderableBuildings,
  resolveVillageAnchor,
  getVillageTileKey,
  type VillageLayoutData,
  type VillageLayoutAnchor,
} from "@/lib/villageLayout";
import { getBuildingImagePath, BUILDING_INFO } from "@/lib/constants";
import { useI18n } from "@/i18n";
import { useGameStore } from "@/stores/gameStore";

interface Building {
  id: string;
  type: BuildingType;
  level: number;
  positionX: number;
  positionY: number;
  displayName?: string;
  createdAt?: string;
  upgradedAt?: string;
}

export interface VillageHTMLCanvasProps {
  layout: VillageLayoutData;
  buildings: Building[];
  selectedBuildingId: string | null;
  onSelectBuilding: (id: string) => void;
  queues?: { buildingId: string }[];
  interactionsDisabled?: boolean;
  editorMode?: boolean;
  onAnchorChange?: (payload: { tileKey: string; anchor: VillageLayoutAnchor }) => void;
}

type BuildingNode = {
  c: Container;
  sprite: Sprite;
  baseScale: number; // escala base (object-contain), para aplicar el 1.08x de selección encima
  ring: Graphics;
  nameLabel: Text;
  timerLabel: Text;
  completesAt: string | null;
  completesAtMs: number | null;
  lastTimerSecond: number | null;
};

/** Escala un sprite respetando aspect ratio (equivalente a object-contain). */
function fitSprite(sprite: Sprite, maxW: number, maxH: number) {
  const tex = sprite.texture;
  if (!tex.width || !tex.height) { sprite.width = maxW; sprite.height = maxH; return; }
  const s = Math.min(maxW / tex.width, maxH / tex.height);
  sprite.scale.set(s);
}

/** Fills the scene without distorting the illustrated village background. */
function fitBackground(sprite: Sprite, width: number, height: number) {
  const texture = sprite.texture;
  if (!texture.width || !texture.height) return;
  const scale = Math.max(width / texture.width, height / texture.height);
  sprite.scale.set(scale);
  sprite.position.set(
    (width - texture.width * scale) / 2,
    (height - texture.height * scale) / 2,
  );
}

function formatCountdown(secs: number): string {
  if (secs < 60) return `${secs}s`;
  if (secs < 3600) return `${Math.floor(secs / 60)}m ${secs % 60}s`;
  return `${Math.floor(secs / 3600)}h ${Math.floor((secs % 3600) / 60)}m`;
}

export const VillageHTMLCanvas = memo(function VillagePixi({
  layout,
  buildings,
  selectedBuildingId,
  onSelectBuilding,
  queues = [],
  interactionsDisabled = false,
  editorMode = false,
  onAnchorChange,
}: VillageHTMLCanvasProps) {
  const { t } = useI18n();
  const buildQueues = useGameStore((s) => s.buildQueues);

  const containerRef = useRef<HTMLDivElement>(null);
  const appRef = useRef<Application | null>(null);
  const vpRef = useRef<Viewport | null>(null);
  const bgRef = useRef<Sprite | Graphics | null>(null);
  const buildingsCRef = useRef<Container | null>(null);
  const nodeMapRef = useRef<Map<string, BuildingNode>>(new Map());
  const buildGenerationRef = useRef(0);
  const sizeRef = useRef({ w: 1280, h: 720 });
  const readyRef = useRef(false);
  const fogRef = useRef<HTMLDivElement>(null);

  // Stable refs so Pixi callbacks always see the latest React state
  const selectedIdRef = useRef(selectedBuildingId);
  selectedIdRef.current = selectedBuildingId;
  const editorModeRef = useRef(editorMode);
  editorModeRef.current = editorMode;
  const onSelectRef = useRef(onSelectBuilding);
  onSelectRef.current = onSelectBuilding;
  const onAnchorRef = useRef(onAnchorChange);
  onAnchorRef.current = onAnchorChange;
  const interactionsRef = useRef(interactionsDisabled);
  interactionsRef.current = interactionsDisabled;
  const tRef = useRef(t);
  tRef.current = t;

  const normalizedLayout = useMemo(() => normalizeVillageLayout(layout), [layout]);
  const normLayoutRef = useRef(normalizedLayout);
  normLayoutRef.current = normalizedLayout;

  const layoutRef = useRef(layout);
  layoutRef.current = layout;

  const renderableBuildings = useMemo(() => resolveVillageRenderableBuildings(buildings), [buildings]);
  const renderableBuildingsRef = useRef(renderableBuildings);
  renderableBuildingsRef.current = renderableBuildings;

  const queueMap = useMemo(
    () => new Map(buildQueues.map((q) => [q.buildingId, q])),
    [buildQueues],
  );
  const queueMapRef = useRef(queueMap);
  queueMapRef.current = queueMap;

  // ── Build / rebuild Pixi building nodes ────────────────────────────────────

  const buildNodes = useRef(async (bldgs: typeof renderableBuildings, w: number, h: number) => {
    const vp = vpRef.current;
    const buildingsC = buildingsCRef.current;
    if (!vp || !buildingsC) return;
    const generation = ++buildGenerationRef.current;
    const layoutAtStart = layoutRef.current;
    const editorModeAtStart = editorModeRef.current;
    const visibleBuildings = bldgs.filter((b) => {
      const tileKey = getVillageTileKey(b.positionX, b.positionY);
      return !layoutRef.current.editor?.buildings?.[tileKey]?.hidden || editorModeRef.current;
    });

    // Load each required texture once, then replace the scene in one synchronous
    // commit. This avoids a blank village and prevents overlapping rebuilds.
    const texturePaths = [...new Set(visibleBuildings.map((b) => getBuildingImagePath(b.type, b.level)))];
    const textureEntries = await Promise.all(texturePaths.map(async (path) => {
      try {
        return [path, await Assets.load<Texture>(path)] as const;
      } catch {
        return [path, Texture.WHITE] as const;
      }
    }));
    const textures = new Map(textureEntries);
    const loaded = visibleBuildings.map((building) => ({
      building,
      texture: textures.get(getBuildingImagePath(building.type, building.level)) ?? Texture.WHITE,
    }));
    if (generation !== buildGenerationRef.current || vp !== vpRef.current || buildingsC !== buildingsCRef.current) return;
    if (bldgs !== renderableBuildingsRef.current || layoutAtStart !== layoutRef.current || editorModeAtStart !== editorModeRef.current) {
      await buildNodes.current(renderableBuildingsRef.current, w, h);
      return;
    }

    const nextNodes: Array<[string, BuildingNode]> = [];
    for (const { building: b, texture } of loaded) {
      const tileKey = getVillageTileKey(b.positionX, b.positionY);
      const frame = getVillageBuildingFrame(normLayoutRef.current, w, h, b.positionX, b.positionY, b.type);

      const c = new Container();
      c.x = frame.left + frame.width / 2;
      c.y = frame.top + frame.height / 2;
      c.zIndex = frame.zIndex;
      c.eventMode = "static";
      c.cursor = editorModeRef.current ? "grab" : "pointer";

      const sprite = new Sprite(texture);
      if (texture === Texture.WHITE) sprite.tint = 0x556655;
      sprite.anchor.set(0.5);
      fitSprite(sprite, frame.width, frame.height);
      const baseScale = sprite.scale.x;
      if (b.id === selectedIdRef.current) sprite.scale.set(baseScale * 1.08);
      c.addChild(sprite);

      // Selection ring
      const ring = new Graphics();
      const ringR = Math.max(frame.width, frame.height) / 2 + 6;
      ring.circle(0, 0, ringR).stroke({ color: 0xf59e0b, width: 2, alpha: 0.9 });
      ring.visible = b.id === selectedIdRef.current;
      c.addChild(ring);

      // Name label
      const displayName = b.displayName ?? tRef.current(BUILDING_INFO[b.type]?.nameKey ?? b.type);
      const nameLabel = new Text({
        text: `${displayName} Nv ${b.level}`,
        style: {
          fontSize: 10, fill: 0xffffff, fontWeight: "600",
          dropShadow: { color: 0x000000, alpha: 1, blur: 4, distance: 0 },
        },
      });
      nameLabel.anchor.set(0.5, 1);
      nameLabel.y = -(frame.height / 2) - 4;
      c.addChild(nameLabel);

      // Upgrade countdown label (updated by ticker)
      const timerLabel = new Text({
        text: "",
        style: {
          fontSize: 9, fill: 0xfbbf24, fontWeight: "700",
          dropShadow: { color: 0x000000, alpha: 1, blur: 3, distance: 0 },
        },
      });
      timerLabel.anchor.set(0.5, 1);
      timerLabel.y = nameLabel.y - 13;
      timerLabel.visible = false;
      c.addChild(timerLabel);

      const queue = queueMapRef.current.get(b.id);
      nextNodes.push([b.id, {
        c, sprite, baseScale, ring, nameLabel, timerLabel,
        completesAt: queue?.completesAt ?? null,
        completesAtMs: queue?.completesAt ? Date.parse(queue.completesAt) : null,
        lastTimerSecond: null,
      }]);

      // Click → select
      c.on("pointertap", (e) => {
        e.stopPropagation();
        if (interactionsRef.current && !editorModeRef.current) return;
        hapticLight();
        onSelectRef.current(b.id);
      });

      // Editor drag
      if (editorModeRef.current) {
        let dragStart = { cx: 0, cy: 0 };
        let anchorStart = { x: 0.5, y: 0.5 };
        let dragging = false;

        c.on("pointerdown", (e) => {
          e.stopPropagation();
          vp.plugins.pause("drag");
          c.cursor = "grabbing";
          dragging = true;
          dragStart = { cx: e.clientX, cy: e.clientY };
          const a = resolveVillageAnchor(normLayoutRef.current, b.positionX, b.positionY, b.type);
          anchorStart = { x: a.x, y: a.y };
        });

        // Bug 3 fix: globalpointermove dispara en todo el stage aunque el cursor
        // salga del sprite durante un arrastre rápido (reemplaza pointermove local).
        c.on("globalpointermove", (e) => {
          if (!dragging) return;
          const dx = e.clientX - dragStart.cx;
          const dy = e.clientY - dragStart.cy;
          if (Math.hypot(dx, dy) < 8) return;
          const { w: sw, h: sh } = sizeRef.current;
          const sc = vp.scale.x;
          const nx = +Math.min(1, Math.max(0, anchorStart.x + dx / (sw * sc))).toFixed(4);
          const ny = +Math.min(1, Math.max(0, anchorStart.y + dy / (sh * sc))).toFixed(4);
          onAnchorRef.current?.({ tileKey, anchor: { x: nx, y: ny } });
        });

        const endDrag = () => {
          if (!dragging) return;
          dragging = false;
          c.cursor = "grab";
          vp.plugins.resume("drag");
        };
        c.on("pointerup", endDrag);
        c.on("pointerupoutside", endDrag);
      }
    }

    for (const child of buildingsC.removeChildren()) {
      if (!child.destroyed) child.destroy({ children: true });
    }
    nodeMapRef.current.clear();
    for (const [id, node] of nextNodes) {
      nodeMapRef.current.set(id, node);
      buildingsC.addChild(node.c);
    }
    buildingsC.sortableChildren = true;
  });

  // ── Init Pixi (mount only) ─────────────────────────────────────────────────

  useEffect(() => {
    const el = containerRef.current;
    if (!el) return;

    let destroyed = false;
    const app = new Application();
    let ro: ResizeObserver | null = null;
    let dblclickCleanup: (() => void) | null = null;

    (async () => {
      const w = el.clientWidth || 1280;
      const h = el.clientHeight || 720;
      sizeRef.current = { w, h };

      await app.init({
        preference: "webgl",
        backgroundColor: 0x0a110e,
        resizeTo: el,
        antialias: true,
        resolution: Math.min(window.devicePixelRatio || 1, 1.5),
        autoDensity: true,
      });
      if (destroyed) { app.destroy(); return; }
      app.ticker.maxFPS = 45;

      el.appendChild(app.canvas as HTMLCanvasElement);
      appRef.current = app;

      const zMin = editorModeRef.current ? 0.3 : (w < 768 ? 0.8 : 1.0);
      const zMax = editorModeRef.current ? 3.0 : 2.4;

      const vp = new Viewport({
        screenWidth: w, screenHeight: h,
        worldWidth: w, worldHeight: h,
        events: app.renderer.events,
        ticker: app.ticker,
      });
      vpRef.current = vp;
      app.stage.addChild(vp);

      vp.drag({ mouseButtons: "left" })
        .pinch()
        .wheel({ smooth: 5 })
        .decelerate({ friction: 0.88 })
        .clampZoom({ minScale: zMin, maxScale: zMax })
        .clamp({ direction: "all" });

      // Bug 6 fix: doble-click en suelo vacío recentra la cámara (mismo comportamiento
      // que tenía VillageHTMLCanvas con handleDoubleClick).
      const initialZoom = w < 768 ? Math.max(1.2, Math.min(900 / Math.min(w, h || w), 2.4)) : 1;
      const recenter = () => vp.animate({ position: { x: w / 2, y: h / 2 }, scale: initialZoom, time: 400 });
      el.addEventListener("dblclick", recenter);
      dblclickCleanup = () => el.removeEventListener("dblclick", recenter);

      // Background
      try {
        const bgTex: Texture = await Assets.load(normLayoutRef.current.backgroundAssetPath);
        if (destroyed) return;
        const bg = new Sprite(bgTex);
        fitBackground(bg, w, h);
        bgRef.current = bg;
        vp.addChild(bg);
      } catch {
        if (destroyed) return;
        const bg = new Graphics();
        bg.rect(0, 0, w, h).fill({ color: 0x0a110e });
        bgRef.current = bg as unknown as Sprite;
        vp.addChild(bg);
      }

      const buildingsC = new Container();
      buildingsCRef.current = buildingsC;
      vp.addChild(buildingsC);

      await buildNodes.current(renderableBuildingsRef.current, w, h);
      if (destroyed) return;
      readyRef.current = true;

      // Nonvisual UI work is capped at 10fps; Pixi still renders and moves the
      // viewport at the renderer rate. Countdown text is regenerated only when
      // its displayed second changes.
      let lastUiTick = 0;
      let lastLabelScale = -1;
      let lastFogOpacity = -1;
      app.ticker.add(() => {
        const now = performance.now();
        if (now - lastUiTick < 100) return;
        lastUiTick = now;

        const sc = vp.scale.x;
        const lscale = Math.max(0.6, Math.min(2.0, 1 / sc));

        if (Math.abs(lscale - lastLabelScale) > 0.015) {
          lastLabelScale = lscale;
          for (const node of nodeMapRef.current.values()) {
            node.nameLabel.scale.set(lscale);
            node.timerLabel.scale.set(lscale);
          }
        }

        const fogOpacity = Math.max(0, Math.min(0.85, (0.95 - sc) * 2.2));
        if (fogRef.current && Math.abs(fogOpacity - lastFogOpacity) > 0.015) {
          lastFogOpacity = fogOpacity;
          fogRef.current.style.opacity = String(fogOpacity);
        }

        const nowMs = Date.now();
        for (const node of nodeMapRef.current.values()) {
          if (node.completesAtMs !== null) {
            const secsLeft = Math.max(0, Math.floor((node.completesAtMs - nowMs) / 1000));
            if (secsLeft === node.lastTimerSecond) continue;
            node.lastTimerSecond = secsLeft;
            if (secsLeft > 0) {
              const nextText = formatCountdown(secsLeft);
              if (node.timerLabel.text !== nextText) node.timerLabel.text = nextText;
              node.timerLabel.visible = true;
            } else {
              node.timerLabel.visible = false;
              node.completesAt = null;
              node.completesAtMs = null;
            }
          }
        }
      });

      // ResizeObserver
      ro = new ResizeObserver(([entry]) => {
        const { width, height } = entry.contentRect;
        if (!width || !height) return;
        sizeRef.current = { w: width, h: height };
        vp.resize(width, height, width, height);
        for (const b of renderableBuildingsRef.current) {
          const node = nodeMapRef.current.get(b.id);
          if (!node) continue;
          const frame = getVillageBuildingFrame(normLayoutRef.current, width, height, b.positionX, b.positionY, b.type);
          node.c.x = frame.left + frame.width / 2;
          node.c.y = frame.top + frame.height / 2;
          node.c.zIndex = frame.zIndex;
          fitSprite(node.sprite, frame.width, frame.height);
          node.baseScale = node.sprite.scale.x;
          node.sprite.scale.set(node.baseScale * (b.id === selectedIdRef.current ? 1.08 : 1));
          node.ring.clear().circle(0, 0, Math.max(frame.width, frame.height) / 2 + 6)
            .stroke({ color: 0xf59e0b, width: 2, alpha: 0.9 });
          node.nameLabel.y = -(frame.height / 2) - 4;
          node.timerLabel.y = node.nameLabel.y - 13;
        }
        if (bgRef.current instanceof Sprite) {
          fitBackground(bgRef.current, width, height);
        } else if (bgRef.current) {
          bgRef.current.position.set(0, 0);
          bgRef.current.width = width;
          bgRef.current.height = height;
        }
      });
      ro.observe(el);
    })().catch((error) => {
      if (destroyed) return;
      console.error("[VillagePixi] No se pudo preparar la aldea", error);
      readyRef.current = false;
      try { app.destroy({ removeView: true }, { children: true }); } catch {}
      if (appRef.current === app) appRef.current = null;
      vpRef.current = null;
      buildingsCRef.current = null;
      nodeMapRef.current.clear();
    });

    return () => {
      destroyed = true;
      buildGenerationRef.current++;
      readyRef.current = false;
      ro?.disconnect();
      dblclickCleanup?.();
      try { app.destroy({ removeView: true }, { children: true }); } catch {}
      appRef.current = null;
      vpRef.current = null;
      buildingsCRef.current = null;
      nodeMapRef.current.clear();
    };
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  // ── Sync selection rings ───────────────────────────────────────────────────

  useEffect(() => {
    for (const [id, node] of nodeMapRef.current) {
      const sel = id === selectedBuildingId;
      node.ring.visible = sel;
      node.sprite.scale.set(sel ? node.baseScale * 1.08 : node.baseScale);
    }
  }, [selectedBuildingId]);

  // ── Sync upgrade timers ────────────────────────────────────────────────────

  useEffect(() => {
    for (const [id, node] of nodeMapRef.current) {
      const q = queueMap.get(id);
      node.completesAt = q?.completesAt ?? null;
      node.completesAtMs = q?.completesAt ? Date.parse(q.completesAt) : null;
      node.lastTimerSecond = null;
      if (!node.completesAt) node.timerLabel.visible = false;
    }
  }, [queueMap]);

  // ── Rebuild nodes when buildings or layout change ─────────────────────────

  useEffect(() => {
    if (!readyRef.current) return;
    const { w, h } = sizeRef.current;
    buildNodes.current(renderableBuildings, w, h);
  }, [renderableBuildings, layout, editorMode]); // eslint-disable-line react-hooks/exhaustive-deps

  return (
    <div
      ref={containerRef}
      className="relative h-full w-full overflow-hidden select-none"
      style={{ background: "#0a110e", touchAction: "none", contain: "layout style" }}
    >
      {/* Parallax clouds — decorative CSS, no interaction */}
      <div className="pointer-events-none absolute inset-0">
        {[
          { x: 8, y: 6, w: 120, h: 40, opacity: 0.06, blur: 18, delay: 0, dur: 22 },
          { x: 35, y: 12, w: 180, h: 55, opacity: 0.05, blur: 22, delay: 7, dur: 28 },
          { x: 62, y: 4, w: 140, h: 45, opacity: 0.07, blur: 16, delay: 3, dur: 19 },
          { x: 78, y: 18, w: 100, h: 35, opacity: 0.04, blur: 20, delay: 11, dur: 25 },
        ].map((c, i) => (
          <div
            key={i}
            className="absolute rounded-full"
            style={{
              left: `${c.x}%`, top: `${c.y}%`,
              width: c.w, height: c.h,
              background: "rgba(200,220,255,1)",
              opacity: c.opacity,
              filter: `blur(${c.blur}px)`,
              animation: `cloud-drift ${c.dur}s ${c.delay}s ease-in-out infinite`,
            }}
          />
        ))}
      </div>

      {/* Fog vignette — opacity driven by ticker via fogRef */}
      <div
        ref={fogRef}
        className="pointer-events-none absolute inset-0"
        style={{
          background: "radial-gradient(ellipse 80% 75% at 50% 50%, transparent 30%, rgba(8,14,10,1) 100%)",
          opacity: 0,
        }}
      />
    </div>
  );
});
