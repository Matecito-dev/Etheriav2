import { GameIcon } from "@/components/ui/GameIcon";
import { KenneyIcon } from "@/components/ui/KenneyIcon";

export function ChecklistIcon({ className = "w-5 h-5" }: { className?: string }) {
  return <GameIcon name="checklist" size={20} className={className} />;
}

export function WonderIcon({ className = "w-5 h-5" }: { className?: string }) {
  return <GameIcon name="castle" size={20} className={className} />;
}

export function LaurelsIcon({ className = "w-5 h-5" }: { className?: string }) {
  return <GameIcon name="laurel-crown" size={20} className={className} />;
}

export function FeedIcon({ className = "w-5 h-5" }: { className?: string }) {
  return <GameIcon name="scroll-quill" size={20} className={className} />;
}

export function GearIcon({ className = "w-5 h-5" }: { className?: string }) {
  return <KenneyIcon name="gear" size={20} className={className} />;
}

export function SpeechIcon({ className = "w-5 h-5" }: { className?: string }) {
  return <GameIcon name="conversation" size={20} className={className} />;
}
