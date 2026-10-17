import { useId } from "react";
import { createHeraldrySvg, normalizeHeraldry, type HeraldryDisplay } from "@etheria/shared";

export function HeraldicEmblem({
  config,
  seed = "etheria",
  display = "shield",
  size = 56,
  className = "",
}: {
  config?: unknown;
  seed?: string;
  display?: HeraldryDisplay;
  size?: number;
  className?: string;
}) {
  const instanceId = useId();
  const svg = createHeraldrySvg(normalizeHeraldry(config, seed), display, size, instanceId);
  return <span className={`inline-flex shrink-0 items-center justify-center ${className}`} dangerouslySetInnerHTML={{ __html: svg }} />;
}
