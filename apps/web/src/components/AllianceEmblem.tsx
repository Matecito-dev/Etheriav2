import type { HeraldryConfig } from "@etheria/shared";
import { HeraldicEmblem } from "@/components/HeraldicEmblem";

export function AllianceEmblem({
  allianceId,
  heraldry,
  size = 40,
  className = "",
}: {
  allianceId: string;
  heraldry?: HeraldryConfig | null;
  size?: number;
  className?: string;
}) {
  return <HeraldicEmblem config={heraldry} seed={allianceId} display="alliance-standard" size={size} className={`drop-shadow-md ${className}`} />;
}
