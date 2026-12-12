"use client";

import { useEffect, useRef, useState, type ReactNode } from "react";
import { ChevronLeft, ChevronRight, Gift, Smile, Users } from "lucide-react";
import { SAMPLE_TRACKS, type SampleTrack } from "./sample-tracks";
import { useCyclingTrack, cyclingPauseHandlers, demoVisibilityRef } from "./useCyclingTrack";

/**
 * Simulated Twitch "Stream Chat" popout. Messages stream in over time
 * (viewers run !song / !sr / !last / !queue / !voteskip / !wolfwave and ask
 * about pricing) and the WolfWave bot replies with the CURRENT / LAST track
 * pulled from the shared cycling store, so its answers always match what the
 * Discord card and OBS overlay are showing. Dark in both site themes (Twitch
 * chat always is). All usernames/messages invented; song names come from the
 * single source of truth, sample-tracks.ts. Viewer lines only demonstrate
 * features. No praise lines: on a marketing page they read as testimonials.
 */

/** Twitch chat dark-theme palette (fixed; the widget ignores the site theme). */
const TW = {
  bg: "#18181b",
  header: "#1f1f23",
  field: "#0e0e10",
  border: "#2a2a2d",
  text: "#efeff1",
  muted: "#adadb8",
  purple: "#9147ff",
};
// Widget is a fixed-dark Twitch recreation. Badge bg darkened from #0a84ff
// (white text 3.65:1) to #0A6CD6 (5.09:1) so the BOT label clears WCAG AA.
const BOT = { color: "#3aa0ff", badge: { label: "BOT", bg: "#0A6CD6" } };

/** One rendered chat line; `id` is the React key and increases monotonically. */
interface Msg {
  id: number;
  user: string;
  color: string;
  body: ReactNode;
  badge?: { label: string; bg: string };
}
/** A message before it is assigned an id. */
type Line = Omit<Msg, "id">;
/** Live track context handed to script steps at fire time. */
interface Ctx {
  cur: SampleTrack;
  last: SampleTrack;
}

/** Song titles viewers "request" in the script; drawn from the shared sample list. */
const REQUESTS = SAMPLE_TRACKS.map((t) => t.title);

/** Builds a viewer chat line. */
function v(user: string, color: string, body: ReactNode): Line {
  return { user, color, body };
}
/** Builds a WolfWave bot reply line (BOT badge, brand color). */
function bot(body: ReactNode): Line {
  return { user: "WolfWave", color: BOT.color, badge: BOT.badge, body };
}
/** Bot reply body for `!song` style answers. Mirrors `StringFormatting.songReply` in the app. */
function nowPlaying(t: SampleTrack): ReactNode {
  return (
    <>
      <span aria-hidden="true">🐺 ▶️ </span>Playing: <b style={{ color: TW.text }}>{t.title}</b> by {t.artist}
    </>
  );
}

/** The sample track after `t`, wrapping around (used for the queue reply). */
function nextTrack(t: SampleTrack): SampleTrack {
  const i = SAMPLE_TRACKS.findIndex((s) => s.title === t.title);
  return SAMPLE_TRACKS[(i + 1) % SAMPLE_TRACKS.length];
}

// Scripted, looping. Each step returns the lines to append (a viewer line and
// the bot's reply usually arrive together). Track-specific lines resolve at
// fire time from the live store.
let reqI = 0;
let queueN = 1;
const SCRIPT: ((c: Ctx) => Line[])[] = [
  () => [v("wolf_fan_88", "#ff8c5a", "what song is this?")],
  ({ cur }) => [v("nightowl", "#c08bff", "!song"), bot(nowPlaying(cur))],
  ({ cur }) => [
    v("emote_lord", "#2fd6c3", "!voteskip"),
    bot(
      <>
        Vote to skip <b style={{ color: TW.text }}>{cur.title}</b> started · 1/3
      </>,
    ),
  ],
  () => [v("curious_kate", "#5ac8fa", "wait is wolfwave free?")],
  () => [bot("Yep, free & open source. No paywall. 🐺")],
  ({}) => {
    const title = REQUESTS[reqI++ % REQUESTS.length];
    const n = ++queueN;
    return [
      v("dj_pup", "#ffd60a", `!sr ${title}`),
      bot(
        <>
          Added <b style={{ color: TW.text }}>{title}</b> to the queue · #{n}
        </>,
      ),
    ];
  },
  ({ cur }) => [
    v("lurker_lobo", "#34c759", "!queue"),
    bot(
      <>
        Up next: <b style={{ color: TW.text }}>{nextTrack(cur).title}</b> · {nextTrack(cur).artist}
      </>,
    ),
  ],
  ({ last }) => [
    v("retro_raccoon", "#ff6abf", "!last"),
    bot(
      <>
        {/* Mirrors `StringFormatting.lastSongReply` in the app. */}
        <span aria-hidden="true">🐺 </span>Previous: <b style={{ color: TW.text }}>{last.title}</b> by {last.artist}
      </>,
    ),
  ],
  () => [v("synthwave_sam", "#2fd6c3", "what app is the bot?")],
  () => [
    v("pixel_paws", "#c08bff", "!wolfwave"),
    bot(
      <>
        🐺 <b style={{ color: TW.text }}>WolfWave</b> by MrDemonWolf. Free macOS app
        that puts Apple Music in chat, Discord, and the overlay.
      </>,
    ),
  ],
  ({ cur }) => [v("howler_99", "#ff8c5a", "!song"), bot(nowPlaying(cur))],
];

// Script steps to pre-play so the chat looks "already live" on first paint
// instead of showing a near-empty bottom-anchored viewport (see buildSeed).
// Skips index 5 (the !sr request line): it advances the module-level
// reqI/queueN counters as a side effect, and every OTHER step here is a pure
// function of its ctx argument.
const SEED_STEPS = [0, 1, 2, 3, 4, 6, 7, 8];

/** Pure: no refs, no side effects, safe to call during render. */
function buildSeed(ctx: Ctx): { msgs: Msg[]; lastId: number; nextStep: number } {
  const lines: Line[] = [];
  for (const i of SEED_STEPS) {
    lines.push(...SCRIPT[i](ctx));
  }
  let id = 0;
  const msgs = lines.map((l) => ({ ...l, id: ++id }));
  return { msgs, lastId: id, nextStep: Math.max(...SEED_STEPS) + 1 };
}

/** Small colored chat badge (e.g. BOT) shown before the username. */
function Badge({ label, bg }: { label: string; bg: string }) {
  return (
    <span
      style={{
        display: "inline-flex",
        alignItems: "center",
        height: 16,
        padding: "0 5px",
        marginRight: 6,
        borderRadius: 4,
        background: bg,
        color: "#fff",
        fontSize: 9,
        fontWeight: 700,
        letterSpacing: "0.04em",
        verticalAlign: "middle",
      }}
    >
      {label}
    </span>
  );
}

/** One chat row: optional badge, colored username, message body. */
function ChatLine({ msg }: { msg: Msg }) {
  return (
    <div className="ww-tw-line" style={{ fontSize: 13, lineHeight: 1.5 }}>
      {msg.badge ? <Badge label={msg.badge.label} bg={msg.badge.bg} /> : null}
      <span style={{ color: msg.color, fontWeight: 700 }}>{msg.user}</span>
      <span style={{ color: TW.muted }}>: </span>
      <span style={{ color: TW.text }}>{msg.body}</span>
    </div>
  );
}

/**
 * The chat window itself. Streams the scripted lines while the shared demo is
 * running; `viewportHeight` is the fixed pixel height of the message area.
 */
export function TwitchChatPreview({
  viewportHeight = 300,
}: { viewportHeight?: number } = {}) {
  const { track, lastTrack, running } = useCyclingTrack();

  // Latest track in a ref so the interval closure always reads current values.
  const ctxRef = useRef<Ctx>({ cur: track, last: lastTrack });
  useEffect(() => {
    ctxRef.current = { cur: track, last: lastTrack };
  }, [track, lastTrack]);

  // Seed from the SCRIPT itself (the single source of truth for chat
  // content) instead of a few hand-written lines. A tiny 3-line seed left a
  // tall empty gap above the messages on first paint, since the viewport is
  // bottom-anchored with a fixed height and the rest only fills in as the
  // interval below fires. buildSeed plays the first several script steps up
  // front so the chat looks "already live" immediately. It's a plain pure
  // call (no refs), safe to run during render; only its first-render result
  // is kept, since useState/useRef ignore their initial-value argument on
  // every render after the first.
  const seed = buildSeed({ cur: track, last: lastTrack });
  const idRef = useRef(seed.lastId);
  const stepRef = useRef(seed.nextStep);
  const [msgs, setMsgs] = useState<Msg[]>(seed.msgs);

  // `running` already folds in reduced motion, hover/focus pause, tab
  // visibility, and on-screen state, so the chat stops with the other widgets.
  useEffect(() => {
    if (!running) return;
    const id = window.setInterval(() => {
      const lines = SCRIPT[stepRef.current % SCRIPT.length](ctxRef.current);
      stepRef.current += 1;
      setMsgs((prev) =>
        [...prev, ...lines.map((l) => ({ ...l, id: ++idRef.current }))].slice(-14),
      );
    }, 2600);
    return () => window.clearInterval(id);
  }, [running]);

  return (
    <div
      ref={demoVisibilityRef}
      role="img"
      aria-label="Simulated Twitch chat demo: made-up viewers request songs and run !song while the WolfWave bot replies with the current sample track"
      {...cyclingPauseHandlers()}
      style={{
        width: "100%",
        maxWidth: 380,
        margin: "0 auto",
        display: "flex",
        flexDirection: "column",
        background: TW.bg,
        border: `1px solid ${TW.border}`,
        borderRadius: 14,
        overflow: "hidden",
        boxShadow: "0 10px 28px -18px rgba(0,0,0,0.45)",
        fontFamily:
          "'Inter', -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif",
      }}
    >
      <style>{`
        @keyframes ww-tw-in { from { opacity: 0; transform: translateY(6px); } to { opacity: 1; transform: none; } }
        .ww-tw-line { animation: ww-tw-in 0.22s ease both; }
        @media (prefers-reduced-motion: reduce) { .ww-tw-line { animation: none; } }
      `}</style>

      {/* Header */}
      <div
        style={{
          display: "flex",
          alignItems: "center",
          justifyContent: "space-between",
          padding: "10px 12px",
          borderBottom: `1px solid ${TW.border}`,
          background: TW.header,
        }}
      >
        <ChevronLeft size={16} color={TW.muted} aria-hidden="true" />
        <span style={{ color: TW.text, fontSize: 13, fontWeight: 700 }}>Stream Chat</span>
        <span style={{ display: "inline-flex", alignItems: "center", gap: 4, color: TW.muted, fontSize: 12 }}>
          <Users size={15} aria-hidden="true" />
          312
        </span>
      </div>

      {/* Gift a sub */}
      <div
        style={{
          display: "flex",
          alignItems: "center",
          gap: 8,
          padding: "10px 12px",
          borderBottom: `1px solid ${TW.border}`,
        }}
      >
        <ChevronLeft size={14} color={TW.muted} aria-hidden="true" />
        <span
          style={{
            flex: 1,
            display: "inline-flex",
            alignItems: "center",
            justifyContent: "center",
            gap: 7,
            padding: "7px 0",
            borderRadius: 4,
            background: TW.purple,
            color: "#fff",
            fontSize: 12.5,
            fontWeight: 700,
          }}
        >
          <Gift size={15} aria-hidden="true" />
          Gift a Subscription
        </span>
        <ChevronRight size={14} color={TW.muted} aria-hidden="true" />
      </div>

      {/* Live message viewport: bottom-anchored, fixed height, scrolls itself */}
      <div
        style={{
          height: viewportHeight,
          display: "flex",
          flexDirection: "column",
          justifyContent: "flex-end",
          gap: 4,
          padding: "10px 12px",
          overflow: "hidden",
        }}
      >
        {msgs.map((m) => (
          <ChatLine key={m.id} msg={m} />
        ))}
      </div>

      {/* Composer */}
      <div style={{ padding: "10px 12px", borderTop: `1px solid ${TW.border}` }}>
        <div
          style={{
            display: "flex",
            alignItems: "center",
            gap: 8,
            padding: "9px 10px",
            borderRadius: 6,
            background: TW.field,
            border: `1px solid ${TW.border}`,
          }}
        >
          <span style={{ flex: 1, color: TW.muted, fontSize: 12.5 }}>Send a message</span>
          <Smile size={16} color={TW.muted} aria-hidden="true" />
        </div>
        <div style={{ display: "flex", alignItems: "center", justifyContent: "flex-end", marginTop: 8 }}>
          <span
            style={{
              padding: "6px 16px",
              borderRadius: 4,
              background: TW.purple,
              color: "#fff",
              fontSize: 12.5,
              fontWeight: 700,
            }}
          >
            Chat
          </span>
        </div>
      </div>
    </div>
  );
}
