"use client";

import { useRef, useState } from "react";
import Link from "next/link";
import { codeBlock, textLink, trafficLights } from "@/components/ui/styles";
import { cn } from "@/lib/cn";

/** Tab ids for the developer code samples. */
type TabId = "overlay" | "browser" | "node";

const TABS: { id: TabId; label: string; lang: string }[] = [
  { id: "overlay", label: "Overlay", lang: "JS" },
  { id: "browser", label: "Browser source", lang: "HTML" },
  { id: "node", label: "Node client", lang: "Node" },
];

// Text color classes for the hand-rolled syntax highlighting in SNIPPETS.
const BRAND = "text-brand-500";
const DIM = "text-txt-2";

/** Wraps text in a colored span. Snippet strings are rendered as HTML, so literal `<` and `>` in them are pre-escaped as `&lt;` / `&gt;`. */
function span(colorClass: string, text: string) {
  return `<span class="${colorClass}">${text}</span>`;
}

/** Pre-highlighted HTML per tab. Ports (8765 WebSocket, 8766 widget HTTP) must match the AppConstants defaults; `make lint-sync` checks docs pages, not this file. */
const SNIPPETS: Record<TabId, string> = {
  overlay: [
    `${span(DIM, "// Settings → Stream Widgets → Build your own overlay: copy token.")}`,
    `${span(BRAND, "const")} token = ${span(BRAND, '"YOUR_OVERLAY_TOKEN"')};`,
    `${span(BRAND, "const")} ws = ${span(BRAND, "new")} WebSocket(${span(BRAND, '"ws://localhost:8765"')}, [\`wolfwave.overlay.\${token}\`]);`,
    ``,
    `ws.onmessage = (event) =&gt; {`,
    `  ${span(BRAND, "const")} message = JSON.parse(event.data);`,
    `  ${span(BRAND, "if")} (message.type !== ${span(BRAND, '"now_playing"')}) return;`,
    `  ${span(BRAND, "const")} { track, artist, artworkURL } = message.data;`,
    `  document.querySelector(${span(BRAND, '"#title"')}).textContent  = track;`,
    `  document.querySelector(${span(BRAND, '"#artist"')}).textContent = artist;`,
    `  document.querySelector(${span(BRAND, '"#art"')}).src = artworkURL || ${span(BRAND, '""')};`,
    `};`,
  ].join("\n"),

  browser: [
    `${span(DIM, "&lt;!-- Enable Stream Widgets in Settings first. --&gt;")}`,
    `${span(DIM, "&lt;!-- Use your configured port if you changed the default. --&gt;")}`,
    `&lt;iframe src=${span(BRAND, '"http://localhost:8766/"')}`,
    `        title=${span(BRAND, '"WolfWave overlay"')}&gt;&lt;/iframe&gt;`,
  ].join("\n"),

  node: [
    `${span(DIM, "// Node client using the ws package and your overlay token.")}`,
    `${span(BRAND, "import")} WebSocket ${span(BRAND, "from")} ${span(BRAND, '"ws"')};`,
    ``,
    `${span(BRAND, "const")} token = process.env.WOLFWAVE_OVERLAY_TOKEN;`,
    `${span(BRAND, "const")} ws = ${span(BRAND, "new")} WebSocket(${span(BRAND, '"ws://localhost:8765"')}, [\`wolfwave.overlay.\${token}\`]);`,
    ``,
    `ws.on(${span(BRAND, '"message"')}, (raw) =&gt; {`,
    `  ${span(BRAND, "const")} message = JSON.parse(raw.toString());`,
    `  ${span(BRAND, "if")} (message.type === ${span(BRAND, '"now_playing"')}) {`,
    `    console.log(message.data.track, message.data.artist);`,
    `  }`,
    `});`,
  ].join("\n"),
};

/** Tabbed code samples for the landing page's developer section, with arrow/Home/End keyboard navigation. */
export function DeveloperTabs() {
  const [active, setActive] = useState<TabId>("overlay");
  const tabRefs = useRef<(HTMLButtonElement | null)[]>([]);

  const focusTab = (id: TabId) => {
    setActive(id);
    const idx = TABS.findIndex((t) => t.id === id);
    requestAnimationFrame(() => {
      tabRefs.current[idx]?.focus();
    });
  };

  const onTabKeyDown = (e: React.KeyboardEvent<HTMLButtonElement>) => {
    const idx = TABS.findIndex((t) => t.id === active);
    switch (e.key) {
      case "ArrowRight":
        e.preventDefault();
        focusTab(TABS[(idx + 1) % TABS.length].id);
        break;
      case "ArrowLeft":
        e.preventDefault();
        focusTab(TABS[(idx - 1 + TABS.length) % TABS.length].id);
        break;
      case "Home":
        e.preventDefault();
        focusTab(TABS[0].id);
        break;
      case "End":
        e.preventDefault();
        focusTab(TABS[TABS.length - 1].id);
        break;
    }
  };

  return (
    <div className="relative">
      {/* status pill: static on purpose. It states the default endpoint; a
          pulsing "live" dot would claim a connection this page doesn't have. */}
      <div className="mb-2.5 flex justify-end">
        <span className="inline-flex items-center gap-2 rounded-ds-md border border-hairline bg-surface px-2.5 py-1 font-mono text-[11px] tracking-[0.04em] text-txt-2">
          DEFAULT · ws://localhost:8765
        </span>
      </div>

      {/* window chrome */}
      <div className="squircle overflow-hidden rounded-ds-2xl border border-hairline bg-page">
        <div className="flex items-center gap-3 border-b border-hairline bg-surface px-3.5 py-2.5">
          <div className="inline-flex gap-1.5" aria-hidden="true">
            {trafficLights.map((color) => (
              <span key={color} className={cn("inline-block h-[11px] w-[11px] rounded-full", color)} />
            ))}
          </div>
          <span className="flex-1 text-center font-mono text-[11px] tracking-[0.02em] text-txt-2">wolfwave://now-playing</span>
          {/* Mirrors the lights cluster so the title stays centered. */}
          <span className="w-[39px]" aria-hidden="true" />
        </div>

        {/* Tabs wrap instead of scrolling: a hidden-scrollbar strip hid the
            third tab off the right edge on phones. */}
        <div
          role="tablist"
          aria-label="Integration examples"
          className="flex flex-wrap gap-1 border-b border-hairline p-2"
        >
          {TABS.map((tab, idx) => {
            const isActive = active === tab.id;
            return (
              <button
                key={tab.id}
                ref={(el) => {
                  tabRefs.current[idx] = el;
                }}
                role="tab"
                type="button"
                aria-selected={isActive}
                aria-controls={`dev-panel-${tab.id}`}
                id={`dev-tab-${tab.id}`}
                tabIndex={isActive ? 0 : -1}
                onClick={() => setActive(tab.id)}
                onKeyDown={onTabKeyDown}
                className={cn(
                  "inline-flex min-h-10 cursor-pointer appearance-none items-center gap-2 rounded-[9px] px-3.5 py-[9px] font-mono text-[12px] whitespace-nowrap [transition:color_150ms_ease,background-color_150ms_ease]",
                  isActive ? "bg-brand-50 text-brand-600" : "text-txt-2 hovered:bg-surface/60 hovered:text-txt-1",
                )}
              >
                <span>{tab.label}</span>
                <span
                  className={cn(
                    "rounded-[5px] px-1.5 py-0.5 text-[10px] tracking-[0.06em]",
                    isActive ? "bg-brand-500/14 text-brand-600" : "bg-surface text-txt-2",
                  )}
                >{tab.lang}</span>
              </button>
            );
          })}
        </div>

        {/* code panels: one per tab, so every aria-controls resolves. The
            panel is focusable so keyboard users can scroll a wide snippet. */}
        {TABS.map((tab) => (
          <div
            key={tab.id}
            role="tabpanel"
            id={`dev-panel-${tab.id}`}
            aria-labelledby={`dev-tab-${tab.id}`}
            hidden={active !== tab.id}
            tabIndex={0}
            className="animate-panel-in focus-visible:-outline-offset-2! focus-visible:outline-brand-500! motion-reduce:animate-none"
          >
            <pre
              className={cn(codeBlock, "rounded-none border-0")}
              dangerouslySetInnerHTML={{ __html: SNIPPETS[tab.id] }}
            />
          </div>
        ))}
      </div>

      {/* hint */}
      <p className="mt-3.5 text-center text-[13px] text-txt-2">
        Enable Stream Widgets in Settings and copy the token under Build your own overlay.
        Defaults are WebSocket 8765 and widget HTTP 8766; use your configured ports.
        Need the payload schema?{" "}
        <Link href="/docs/architecture" className={textLink()}>
          Read the architecture →
        </Link>
      </p>
    </div>
  );
}
