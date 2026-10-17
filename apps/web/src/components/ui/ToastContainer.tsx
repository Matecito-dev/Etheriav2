"use client";

import { useToastStore, type ToastIcon, type ToastType } from "@/stores/toastStore";
import { GameIcon, type GameIconName } from "@/components/ui/GameIcon";
import { KenneyIcon } from "@/components/ui/KenneyIcon";

const accentColors: Record<ToastType, string> = {
  success: "#10b981",
  error:   "#ef4444",
  info:    "#0ea5e9",
  warning: "#f59e0b",
};

const bgColors: Record<ToastType, string> = {
  success: "border-emerald-300/25",
  error:   "border-red-300/25",
  info:    "border-sky-300/25",
  warning: "border-amber-300/25",
};

const titleColors: Record<ToastType, string> = {
  success: "text-emerald-200",
  error:   "text-red-200",
  info:    "text-sky-200",
  warning: "text-amber-200",
};

const messageColors: Record<ToastType, string> = {
  success: "text-emerald-100/75",
  error:   "text-red-100/75",
  info:    "text-sky-100/75",
  warning: "text-amber-100/75",
};

const fallbackIcons: Record<ToastType, ToastIcon> = {
  success: "quest",
  error:   "battle",
  info:    "report",
  warning: "barbarian",
};

const iconNames: Record<ToastIcon, GameIconName> = {
  mail: "mail",
  report: "scroll-quill",
  battle: "combat",
  barbarian: "barbarian",
  alliance: "alliance",
  market: "market",
  quest: "achievement",
  spy: "spy",
  season: "snowflake-1",
};

export function ToastContainer() {
  const toasts = useToastStore((s) => s.toasts);
  const removeToast = useToastStore((s) => s.removeToast);

  if (toasts.length === 0) return null;

  return (
    <div className="fixed bottom-20 md:bottom-20 max-md:bottom-[6.5rem] right-4 z-[80] flex w-[min(92vw,22rem)] flex-col gap-2.5 pointer-events-none">
      {toasts.map((toast) => {
        const icon = iconNames[toast.icon ?? fallbackIcons[toast.type]];
        const accent = accentColors[toast.type];

        return (
          <div
            key={toast.id}
            className={`etheria-toast pointer-events-auto animate-toast-in overflow-hidden border shadow-lg backdrop-blur-xl ${bgColors[toast.type]}`}
          >
            {/* Colored top accent bar */}
            <div className="h-0.5" style={{ background: accent }} />

            <div className="flex items-start gap-3 p-3.5">
              {/* Icon */}
              <div
                className="grid h-11 w-11 shrink-0 place-items-center rounded-xl"
                style={{ background: accent + "1a", color: accent }}
              >
                <GameIcon name={icon} size={26} />
              </div>

              {/* Text */}
              <div className="min-w-0 flex-1">
                <p className={`text-[13px] font-semibold leading-snug ${titleColors[toast.type]}`}>
                  {toast.title}
                </p>
                {toast.message && (
                  <p className={`mt-0.5 line-clamp-3 text-[12px] leading-relaxed ${messageColors[toast.type]}`}>
                    {toast.message}
                  </p>
                )}
              </div>

              {/* Close */}
              <button
                type="button"
                onClick={() => removeToast(toast.id)}
                className="shrink-0 rounded-md p-1 text-amber-100/50 transition-colors hover:bg-amber-200/10 hover:text-amber-100"
                aria-label="Cerrar"
              >
                <KenneyIcon name="close" size={13} />
              </button>
            </div>
          </div>
        );
      })}
    </div>
  );
}
