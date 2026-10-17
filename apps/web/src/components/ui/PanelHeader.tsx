import type { ReactNode } from "react";
import { KenneyIcon } from "@/components/ui/KenneyIcon";

interface PanelHeaderProps {
  title: string;
  icon?: ReactNode;
  onClose?: () => void;
  className?: string;
  children?: ReactNode;
}

export function PanelHeader({ title, icon, onClose, className = "", children }: PanelHeaderProps) {
  return (
    <div className={`flex items-center justify-between px-4 py-3 border-b border-amber-200/15 ${className}`}>
      <div className="flex items-center gap-2">
        {icon && <span className="inline-flex shrink-0 items-center justify-center leading-none">{icon}</span>}
        <h3 className="text-sm font-semibold text-amber-100">{title}</h3>
      </div>
      <div className="flex items-center gap-2">
        {children}
        {onClose && (
          <button
            onClick={onClose}
            className="flex h-8 w-8 items-center justify-center rounded-full text-stone-300 hover:bg-white/10 transition-colors"
            aria-label="Cerrar"
          >
            <KenneyIcon name="close" size={13} />
          </button>
        )}
      </div>
    </div>
  );
}
