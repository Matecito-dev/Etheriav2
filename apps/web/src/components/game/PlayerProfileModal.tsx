"use client";

import { usePublicCityProfile } from "@/hooks/useCity";
import { HeraldicEmblem } from "@/components/HeraldicEmblem";
import { useI18n } from "@/i18n";
import { ModalBase } from "@/components/ui/ModalBase";

interface Props {
  cityId: string;
  onClose: () => void;
  onAttack?: (cityId: string, cityName: string) => void;
  onOpenMail?: () => void;
}

export function PlayerProfileModal({ cityId, onClose, onAttack, onOpenMail }: Props) {
  const { t } = useI18n();
  const { data, isLoading } = usePublicCityProfile(cityId);

  return (
    <ModalBase isOpen onClose={onClose} size="sm" title={t("play.profile.title")} zIndex="z-[90]">
        {isLoading && (
          <div className="flex items-center justify-center p-8 text-white/50 text-sm">
            ...
          </div>
        )}

        {data && (
          <div className="space-y-4">
            {/* Race + name */}
            <div className="flex items-center gap-4">
              <HeraldicEmblem config={data.heraldry} seed={data.playerId} display="shield" size={68} />
              <div>
                <p className="text-lg font-bold text-white">{data.playerName}</p>
                <p className="text-sm text-white/65">{data.cityName}</p>
                <p className="text-xs text-white/40">{t(`play.races.${data.race?.toLowerCase?.() ?? "human"}.name`)}</p>
                {data.allianceName && (
                  <p className="mt-1 text-xs text-etheria-gold/70">
                    [{data.allianceTag ?? "?"}] {data.allianceName}
                  </p>
                )}
              </div>
            </div>

            {/* Stats */}
            <div className="grid grid-cols-2 gap-2">
              <div className="rounded-lg border border-amber-200/10 bg-black/20 p-3 text-center">
                <p className="text-xs text-white/40">{t("play.profile.power")}</p>
                <p className="text-base font-bold text-white">{data.power.toLocaleString()}</p>
              </div>
              <div className="rounded-lg border border-amber-200/10 bg-black/20 p-3 text-center">
                <p className="text-xs text-white/40">{t("play.profile.rank")}</p>
                <p className="text-base font-bold text-white">#{data.rank}</p>
              </div>
            </div>

            {/* Actions */}
            <div className="flex gap-2 pt-1">
              {onAttack && (
                <button
                  onClick={() => { onAttack(data.id, data.name); onClose(); }}
                  className="flex-1 rounded-xl bg-red-900/60 py-3 text-sm font-semibold text-red-200 hover:bg-red-900/80 min-h-[44px]"
                >
                  {t("play.map.attack")}
                </button>
              )}
              {onOpenMail && (
                <button
                  onClick={() => { onOpenMail(); onClose(); }}
                  className="flex-1 rounded-xl border border-white/10 py-3 text-sm font-semibold text-white/70 hover:bg-white/10 min-h-[44px]"
                >
                  {t("play.mail.compose")}
                </button>
              )}
            </div>
          </div>
        )}
    </ModalBase>
  );
}
