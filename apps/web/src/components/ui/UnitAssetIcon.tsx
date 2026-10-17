"use client";

import type { UnitType } from "@etheria/shared";
import { UNIT_IMAGE_PATHS } from "@/lib/constants";
import { GameIcon, getUnitGameIconName } from "@/components/ui/GameIcon";

export function UnitAssetIcon({
  type,
  size = 24,
  className = "",
}: {
  type: UnitType;
  size?: number;
  className?: string;
}) {
  const src = UNIT_IMAGE_PATHS[type];
  if (!src) {
    return <GameIcon name={getUnitGameIconName(type)} size={size} className={`text-etheria-gold-soft ${className}`} />;
  }

  if (size >= 36) {
    return (
      <span className={`relative inline-grid shrink-0 place-items-center ${className}`} style={{ width: size, height: size }}>
        <span aria-hidden="true" className="absolute inset-1 rounded-full border border-amber-200/30 bg-[radial-gradient(circle_at_35%_30%,rgba(226,190,115,.2),rgba(7,16,14,.95)_72%)] shadow-[inset_0_0_0_3px_rgba(209,166,83,.07),0_3px_10px_rgba(0,0,0,.35)]" />
        <img
          src={src}
          alt=""
          aria-hidden="true"
          draggable={false}
          className="relative z-10 object-contain"
          style={{ width: size * 0.7, height: size * 0.7 }}
        />
      </span>
    );
  }

  return (
    <img
      src={src}
      alt=""
      aria-hidden="true"
      draggable={false}
      className={`inline-block shrink-0 object-contain ${className}`}
      style={{ width: size, height: size }}
    />
  );
}
