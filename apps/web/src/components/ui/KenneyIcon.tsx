"use client";

const KENNEY_ICONS = {
  arrowDown: "arrowDown.png",
  arrowLeft: "arrowLeft.png",
  arrowRight: "arrowRight.png",
  arrowUp: "arrowUp.png",
  audioOff: "audioOff.png",
  audioOn: "audioOn.png",
  check: "checkmark.png",
  close: "cross.png",
  export: "export.png",
  gear: "gear.png",
  home: "home.png",
  import: "import.png",
  info: "information.png",
  menu: "menuGrid.png",
  minus: "minus.png",
  plus: "plus.png",
  question: "question.png",
  save: "save.png",
  shop: "shoppingCart.png",
  target: "target.png",
  trash: "trashcan.png",
  warning: "warning.png",
  zoom: "zoom.png",
  zoomIn: "zoomIn.png",
  zoomOut: "zoomOut.png",
  zoomReset: "zoomDefault.png",
} as const;

export type KenneyIconName = keyof typeof KENNEY_ICONS;

export function KenneyIcon({
  name,
  size = 20,
  className = "",
}: {
  name: KenneyIconName;
  size?: number;
  className?: string;
}) {
  const path = `/assets/ui/etheria/icons/kenney/${KENNEY_ICONS[name]}`;
  const mask = `url("${path}")`;

  return (
    <span
      aria-hidden="true"
      className={`inline-block shrink-0 bg-current ${className}`}
      style={{
        width: size,
        height: size,
        maskImage: mask,
        WebkitMaskImage: mask,
        maskPosition: "center",
        WebkitMaskPosition: "center",
        maskRepeat: "no-repeat",
        WebkitMaskRepeat: "no-repeat",
        maskSize: "contain",
        WebkitMaskSize: "contain",
      }}
    />
  );
}
