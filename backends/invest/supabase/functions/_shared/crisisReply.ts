/**
 * Tally's crisis turn (dutiva-platform docs/archive/plans/invest-native.md,
 * phase 4): when a holder's message carries a crisis signal, Tally
 * answers with these fixed words and the 9-8-8 / 911 route, in both
 * languages, and the turn never reaches a model or a provider. Tally is
 * a portfolio tool, not support: the words say so warmly and point to
 * people who can help right now. The route lines are Wellness's approved
 * ones (mira-chat/safety.ts), in Invest's "vous".
 */
import type { CrisisSignal } from "./crisis.ts";

export interface CrisisReply {
  en: string;
  fr: string;
}

/** The fixed reply for a crisis turn. */
export function crisisReply(signal: CrisisSignal): CrisisReply {
  const others = signal.others && !signal.self;
  const lead = {
    en: "Thank you for telling me. I'm a tool for your portfolio, so I'm not the right help for this, and you deserve to talk with a person right now.",
    fr: "Merci de me l'avoir dit. Je suis un outil pour votre portefeuille : je ne suis pas la bonne aide pour ceci, et vous méritez de parler à une personne tout de suite.",
  };
  const route = others
    ? {
        en: "If someone could be hurt right now, call 911. To talk to someone right away, 9-8-8 answers any time (call or text).",
        fr: "Si quelqu'un risque d'être blessé maintenant, appelez le 911. Pour parler à quelqu'un tout de suite, le 9-8-8 répond à toute heure (appel ou texto).",
      }
    : {
        en: "If you're thinking about hurting yourself, please call or text 9-8-8. Someone answers, it's free, any time. If you're in immediate danger, call 911.",
        fr: "Si vous pensez à vous faire du mal, appelez ou textez le 9-8-8. Quelqu'un répond, c'est gratuit, à toute heure. En danger immédiat, appelez le 911.",
      };
  const after = {
    en: "Your portfolio will be here whenever you want to come back to it.",
    fr: "Votre portefeuille sera là quand vous voudrez y revenir.",
  };
  return {
    en: `${lead.en}\n\n${route.en}\n\n${after.en}`,
    fr: `${lead.fr}\n\n${route.fr}\n\n${after.fr}`,
  };
}
