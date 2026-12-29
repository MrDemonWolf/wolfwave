import { cva } from "class-variance-authority";

/** Montserrat headline. Dark mode drops a weight: light text on dark looks heavier than it is. */
export const heading = cva("font-display font-semibold tracking-[-0.025em] text-txt-1 dark:font-medium", {
  variants: {
    size: {
      /** Section title (h2). */
      section: "text-[clamp(1.875rem,4vw,var(--ds-font-size-web-section))] leading-[1.1] text-balance",
      /** Title inside a card (h2). */
      card: "text-2xl leading-[1.1] text-balance",
      /** Feature or step title (h3). */
      feature: "text-xl leading-[1.1]",
      /** Page title: the page sets its own size. */
      page: "leading-[1.1]",
    },
  },
  defaultVariants: { size: "section" },
});

/** Brand-colored inline link; `arrow` lays out a label with an icon. */
export const textLink = cva("font-semibold text-brand-600", {
  variants: { arrow: { true: "inline-flex items-center gap-1.5 text-sm" } },
});

/**
 * One gentle entrance on load. Delay it with `[--rise-delay:40ms]`.
 * With reduced motion the content is simply there.
 */
export const reveal =
  "translate-y-1.5 animate-rise opacity-0 motion-reduce:translate-none motion-reduce:animate-none motion-reduce:opacity-100";

/** Code box recessed into its card. */
export const codeBlock =
  "squircle overflow-x-auto rounded-ds-md border border-hairline bg-elev px-5 py-4 font-mono text-[0.82rem] leading-[1.7] text-txt-1 dark:bg-page";

/** Close, minimize, zoom: the same three dots on every demo window. */
export const trafficLights = ["bg-[#ff5f57]", "bg-[#febc2e]", "bg-[#28c840]"] as const;

/** Body text for landing pages and the footer; one weight lighter in dark mode. */
export const siteText = "bg-page font-sans text-web-body leading-[1.6] font-features-['ss01','cv11'] dark:font-[350]";
