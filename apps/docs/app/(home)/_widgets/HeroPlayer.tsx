"use client";

import Image from "next/image";
import { type CSSProperties, useEffect, useState } from "react";
import { formatTime } from "@/lib/format-time";
import { trafficLights } from "@/components/ui/styles";
import { cn } from "@/lib/cn";
import { getAssetPath } from "@/lib/utils";
import { AlbumArt } from "./AlbumArt";
import { demoVisibilityRef, pauseDemo, resumeDemo, useCyclingTrack } from "./useCyclingTrack";

/** A single now-playing preview, using the shared demo clock. */
export function HeroPlayer() {
  const { track, elapsedSec, progress } = useCyclingTrack();
  const [paused, setPaused] = useState(false);
  useEffect(() => {
    if (!paused) return;
    pauseDemo();
    return resumeDemo;
  }, [paused]);
  return (
    <div>
    {/* Dark: the album cover (--ww-art) tints the top of the window and fades
        out by the progress bar, so the text below sits on the plain surface. */}
    <div className="relative overflow-hidden rounded-ds-2xl border border-hairline bg-elev shadow-[var(--ww-edge),0_8px_24px_-16px_rgba(0,0,0,0.18)] dark:bg-transparent dark:bg-[linear-gradient(to_bottom,color-mix(in_srgb,var(--ww-art)_24%,var(--ds-color-surface-elev)),var(--ds-color-surface-elev)_62%)] dark:[transition:--ww-art_0.6s_ease] dark:motion-reduce:transition-none" style={{ "--ww-art": track.color } as CSSProperties} ref={demoVisibilityRef} role="group" aria-label="WolfWave Apple Music and Twitch chat demo">
      <div className="grid min-h-[3.4rem] grid-cols-[1fr_auto_1fr] items-center border-b border-hairline bg-surface/55 px-[1.1rem] max-sm:min-h-[3.1rem] max-sm:px-[0.85rem] dark:bg-transparent">
        <div className="flex gap-[0.38rem] dark:filter-[saturate(0.65)_brightness(0.9)]" aria-hidden="true">
          {trafficLights.map((color) => <span key={color} className={cn("h-[0.55rem] w-[0.55rem] rounded-[50%]", color)} />)}
        </div>
        <div className="inline-flex items-center gap-[0.45rem] text-[0.78rem] font-[650] tracking-[-0.01em] text-txt-1">
          <Image src={getAssetPath("/logo.svg")} width={26} height={26} alt="" unoptimized />
          WolfWave
        </div>
      </div>
      <div className="p-[clamp(1.2rem,4vw,2rem)] max-sm:p-4">
        <p className="flex justify-between gap-4 text-[0.75rem] font-bold tracking-[0.11em] text-txt-2">NOW PLAYING FROM APPLE MUSIC</p>
        <div className="mt-[1.2rem] flex items-center gap-[1.15rem] max-sm:gap-3">
          <AlbumArt gradient={track.gradient} glyph={track.glyph} size={80} radius={8} />
          <div className="flex min-w-0 flex-col gap-[0.33rem] text-left">
            <strong className="truncate text-[clamp(1.15rem,2.8vw,1.55rem)] font-bold tracking-[-0.035em] text-txt-1 max-sm:text-[1.18rem]">{track.title}</strong>
            <span className="text-[0.92rem] text-txt-2">{track.artist}</span>
            <span className="mt-[0.15rem] text-[0.76rem] font-semibold text-brand-600">{track.album}</span>
          </div>
        </div>
        <div className="mt-[1.6rem] h-[0.3rem] overflow-hidden rounded-full bg-hairline" aria-hidden="true">
          <span className="block h-full w-full origin-left rounded-[inherit] bg-brand-500" style={{ transform: `scaleX(${progress})` }} />
        </div>
        <div className="mt-[0.45rem] flex justify-between font-mono text-[0.75rem] text-txt-2" aria-hidden="true"><span>{formatTime(elapsedSec)}</span><span>{formatTime(track.durationSec)}</span></div>
      </div>
      <div className="flex items-center gap-3 border-t border-hairline px-5 py-4 text-left text-[0.9rem] text-txt-2 max-sm:items-start max-sm:px-4 max-sm:py-3">
        <code className="flex-none rounded-ds-md bg-surface px-2 py-1 font-mono font-semibold text-txt-1">!song</code>
        {/* Mirrors `StringFormatting.songReply` in the app, so the demo shows the real reply. */}
        <span className="min-w-0"><span aria-hidden="true">🐺 ▶️ </span>Playing: <strong className="text-txt-1">{track.title}</strong> by {track.artist}</span>
      </div>
    </div>
    <div className="mt-2 flex flex-wrap items-center justify-between gap-x-4 gap-y-2 text-[0.8125rem] text-txt-2">
      <span>Demo · Fictional song</span>
      {/* Reduced motion freezes the demo on its first track, so a pause control
          would do nothing. CSS, not `motionEnabled`, so it never flashes on load. */}
      <button type="button" className="min-h-11 cursor-pointer px-2 text-brand-600 underline underline-offset-3 motion-reduce:hidden" onClick={() => setPaused(!paused)}>
        {paused ? "Resume preview" : "Pause preview"}
      </button>
    </div>
    </div>
  );
}
