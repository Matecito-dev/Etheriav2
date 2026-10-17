"use client";

import { useEffect, useId, useRef, type ReactNode } from "react";
import { useI18n } from "@/i18n";
import { useIsMobile } from "@/hooks/useIsMobile";
import { KenneyIcon } from "@/components/ui/KenneyIcon";
import { GameIcon } from "@/components/ui/GameIcon";

type ModalSize = "xs" | "sm" | "md" | "lg" | "xl" | "3xl" | "5xl" | "full";
type ModalVariant = "desktop" | "mobile";

interface ModalBaseProps {
  isOpen: boolean;
  onClose: () => void;
  children: ReactNode;
  /** Bottom sheet on mobile and centered dialog on desktop by default. */
  variant?: ModalVariant;
  /** Max-width on desktop. */
  size?: ModalSize;
  /** Shared dialog title and subtitle. */
  title?: string;
  subtitle?: string;
  /** @deprecated Kept for call-site compatibility; all dialogs use the shared jade and gold frame. */
  headerGradient?: string;
  headerIcon?: ReactNode;
  /** Extra classes for the scrollable content area. */
  contentClass?: string;
  /** Sticky actions rendered in the shared footer. */
  footer?: ReactNode;
  closeOnBackdrop?: boolean;
  zIndex?: string;
}

const SIZE_CLASSES: Record<ModalSize, string> = {
  xs: "max-w-xs",
  sm: "max-w-sm",
  md: "max-w-md",
  lg: "max-w-lg",
  xl: "max-w-xl",
  "3xl": "max-w-3xl",
  "5xl": "max-w-5xl",
  full: "max-w-[calc(100vw-32px)]",
};

const MAX_HEIGHTS: Record<ModalSize, string> = {
  xs: "75dvh",
  sm: "82dvh",
  md: "85dvh",
  lg: "88dvh",
  xl: "90dvh",
  "3xl": "90dvh",
  "5xl": "90dvh",
  full: "94dvh",
};

const MOBILE_MAX_HEIGHTS: Record<ModalSize, string> = {
  xs: "60dvh",
  sm: "60dvh",
  md: "68dvh",
  lg: "75dvh",
  xl: "75dvh",
  "3xl": "82dvh",
  "5xl": "82dvh",
  full: "90dvh",
};

export function ModalBase({
  isOpen,
  onClose,
  children,
  variant,
  size = "sm",
  title,
  subtitle,
  headerIcon,
  contentClass = "px-5 py-4",
  footer,
  closeOnBackdrop = true,
  zIndex = "z-50",
}: ModalBaseProps) {
  const { t } = useI18n();
  const dialogRef = useRef<HTMLDivElement>(null);
  const titleId = useId();
  const isMobile = useIsMobile();
  const isBottomSheet = (variant ?? (isMobile ? "mobile" : "desktop")) === "mobile";

  useEffect(() => {
    if (!isOpen) return;
    const handler = (event: KeyboardEvent) => {
      if (event.key === "Escape") onClose();
    };
    document.addEventListener("keydown", handler);
    return () => document.removeEventListener("keydown", handler);
  }, [isOpen, onClose]);

  useEffect(() => {
    if (!isOpen) return;
    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => {
      document.body.style.overflow = previousOverflow;
    };
  }, [isOpen]);

  if (!isOpen) return null;

  const hasHeader = Boolean(title || subtitle || headerIcon);
  const closeLabel = t("gallery.close");

  return (
    <div
      className={`fixed inset-0 ${zIndex} flex ${isBottomSheet ? "items-end p-0" : "items-center justify-center p-3 sm:p-4"}`}
    >
      <button
        type="button"
        aria-label={closeOnBackdrop ? closeLabel : undefined}
        tabIndex={closeOnBackdrop ? 0 : -1}
        className={`absolute inset-0 h-full w-full cursor-default appearance-none border-0 bg-black/70 p-0 ${isBottomSheet ? "" : "backdrop-blur-[3px]"}`}
        onClick={closeOnBackdrop ? onClose : undefined}
      />

      <div
        ref={dialogRef}
        role="dialog"
        aria-modal="true"
        aria-labelledby={title ? titleId : undefined}
        aria-label={title ? undefined : "Etheria"}
        tabIndex={-1}
        className={`etheria-modal-panel relative flex w-full ${SIZE_CLASSES[size]} flex-col overflow-hidden ${isBottomSheet ? "etheria-modal-panel-sheet mx-auto max-w-none" : "etheria-modal-panel-centered animate-modal-in"}`}
        style={{
          maxHeight: isBottomSheet ? MOBILE_MAX_HEIGHTS[size] : MAX_HEIGHTS[size],
          paddingBottom: isBottomSheet ? "env(safe-area-inset-bottom, 0px)" : undefined,
        }}
        onClick={(event) => event.stopPropagation()}
      >
        {isBottomSheet && (
          <div className="flex shrink-0 justify-center pt-3 pb-1" aria-hidden="true">
            <div className="h-1 w-10 rounded-full bg-amber-200/30" />
          </div>
        )}

        {hasHeader ? (
          <header className="etheria-modal-header relative flex shrink-0 items-center gap-3 px-5 py-4">
            <GameIcon name="laurel-crown" size={88} className="pointer-events-none absolute right-12 top-1/2 -translate-y-1/2 text-amber-100 opacity-[0.07]" />
            {headerIcon && <span className="relative z-10 grid h-9 w-9 shrink-0 place-items-center text-etheria-gold-soft">{headerIcon}</span>}
            <div className="relative z-10 min-w-0 flex-1">
              {title && <h2 id={titleId} className="font-serif text-base font-semibold leading-snug text-etheria-gold-soft sm:text-lg">{title}</h2>}
              {subtitle && <p className="mt-1 text-xs leading-relaxed text-white/55">{subtitle}</p>}
            </div>
            <button
              type="button"
              onClick={onClose}
              aria-label={closeLabel}
              className="etheria-modal-close relative z-10 grid h-10 w-10 shrink-0 place-items-center text-lg font-semibold text-amber-100/80 transition hover:text-white focus-visible:outline focus-visible:outline-2 focus-visible:outline-amber-300"
            >
              <KenneyIcon name="close" size={14} className="relative z-10" />
            </button>
          </header>
        ) : (
          <div className="flex shrink-0 justify-end px-3 py-2">
            <button type="button" onClick={onClose} aria-label={closeLabel} className="etheria-modal-close relative grid h-10 w-10 place-items-center text-amber-100/80 hover:text-white">
              <KenneyIcon name="close" size={14} className="relative z-10" />
            </button>
          </div>
        )}

        <div className={`etheria-modal-content min-h-0 flex-1 overflow-y-auto overscroll-contain ${contentClass}`}>
          {children}
        </div>

        {footer && <footer className="etheria-modal-footer shrink-0">{footer}</footer>}
      </div>
    </div>
  );
}
