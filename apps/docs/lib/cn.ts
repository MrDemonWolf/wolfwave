import { cx, type CxOptions } from "class-variance-authority";
import { extendTailwindMerge } from "tailwind-merge";

/** The theme names from `app/global.css`, so a later utility replaces an earlier one. */
const twMerge = extendTailwindMerge({
  override: {
    // `text-xl` leaves a `leading-*` class in charge in Tailwind 4, so keep both.
    conflictingClassGroups: { "font-size": [] },
  },
  extend: {
    theme: {
      font: ["display", "kicker"],
      text: ["web-small", "web-body", "web-section", "web-hero"],
      radius: ["ds-xs", "ds-sm", "ds-md", "ds-lg", "ds-lg2", "ds-xl", "ds-2xl"],
      shadow: ["ds-xs", "ds-sm", "ds-md", "ds-lg", "ds-glow", "edge"],
      ease: ["standard", "emphasized"],
      animate: ["rise", "arrive", "vinyl", "panel-in", "chat-line", "presence-pulse"],
    },
    classGroups: {
      duration: [{ duration: ["instant", "fast", "base", "slow", "long"] }],
    },
  },
});

/** Joins class names; when two utilities set the same property, the last one wins. */
export function cn(...inputs: CxOptions): string {
  return twMerge(cx(...inputs));
}
