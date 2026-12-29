"use client";

import { useEffect, useState } from "react";
import { ArrowUp } from "lucide-react";
import { cn } from "@/lib/cn";

/**
 * Hidden on phones, where it would cover right-aligned content and iOS
 * already scrolls to the top on a status-bar tap.
 *
 * Floating "back to top" control for the landing page only (rendered from
 * the home page, not the shared layout). Fades in after the visitor scrolls
 * past the hero and scrolls smoothly to the top, honoring reduced-motion.
 */
export function BackToTop() {
  const [show, setShow] = useState(false);

  useEffect(() => {
    const onScroll = () => setShow(window.scrollY > 700);
    onScroll();
    window.addEventListener("scroll", onScroll, { passive: true });
    return () => window.removeEventListener("scroll", onScroll);
  }, []);

  const toTop = () => {
    const reduce = window.matchMedia(
      "(prefers-reduced-motion: reduce)",
    ).matches;
    window.scrollTo({ top: 0, behavior: reduce ? "auto" : "smooth" });
  };

  return (
    <button
      type="button"
      onClick={toTop}
      aria-label="Back to top"
      className={cn(
        "fixed right-[clamp(1rem,3vw,2rem)] bottom-[clamp(1rem,3vw,2rem)] z-50 inline-flex h-11 w-11 items-center justify-center rounded-[50%] border border-white/22 bg-brand-fill text-white shadow-[0_6px_16px_-8px_rgba(10,132,255,0.4)] [transition:opacity_0.2s_ease,translate_0.2s_ease,background-color_0.15s_ease] hovered:bg-[color-mix(in_srgb,var(--brand-fill)_82%,#000)] motion-reduce:translate-none motion-reduce:[transition:opacity_0.2s_ease] max-md:hidden",
        show ? "translate-y-0 opacity-100" : "pointer-events-none translate-y-3 opacity-0",
      )}
      tabIndex={show ? 0 : -1}
    >
      <ArrowUp className="w-5 h-5" aria-hidden="true" />
    </button>
  );
}
