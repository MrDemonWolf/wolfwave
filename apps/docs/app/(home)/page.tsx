import type { Metadata } from "next";
import Link from "next/link";
import {
  absoluteUrl,
  getLatestDmgUrl,
  getLatestRelease,
  homepageSeo,
  pageUrl,
} from "@/lib/site";
import { buildFaqJsonLd, landingFaq } from "@/lib/faq";
import { homeGraphLd, jsonLdScript } from "@/lib/seo";
import { ButtonAnchor, ButtonLink } from "@/components/ui/button";
import { Kicker, KickerNumber } from "@/components/ui/kicker";
import { heading, reveal, siteText, textLink, trafficLights } from "@/components/ui/styles";
import { cn } from "@/lib/cn";
import { ArrowRight, Check, Download, MessageSquareText, Music } from "lucide-react";
import { TwitchIcon } from "@/components/icons";
import { OBSOverlayWidget } from "./_widgets/OBSOverlayWidget";
import { SendToMac } from "./_widgets/SendToMac";
import { HeroPlayer } from "./_widgets/HeroPlayer";
import { ScrollMotion } from "./_widgets/ScrollMotion";

const DISCORD_URL = "https://mrdwolf.net/discord";

// Homepage SEO is centralized in `homepageSeo` (lib/site.ts) so the page meta,
// the OG image, and the Twitter image always tell the same story.
// `title.absolute` skips the root "%s | WolfWave" template; the homepage title
// already leads with the brand, so the template would print it twice.
export const metadata: Metadata = {
  title: { absolute: homepageSeo.title },
  description: homepageSeo.description,
  keywords: [...homepageSeo.keywords],
  alternates: { canonical: pageUrl("/") },
  openGraph: {
    type: "website",
    url: pageUrl("/"),
    siteName: "WolfWave",
    title: homepageSeo.title,
    description: homepageSeo.socialDescription,
    images: [
      {
        url: absoluteUrl("/opengraph-image.png"),
        width: 1200,
        height: 630,
        alt: homepageSeo.ogImageAlt,
      },
    ],
  },
  twitter: {
    card: "summary_large_image",
    site: "@mrdemonwolf",
    creator: "@mrdemonwolf",
    title: homepageSeo.title,
    description: homepageSeo.socialDescription,
    images: [absoluteUrl("/opengraph-image.png")],
  },
};

// ── Centered section heading (kicker + title + sub) ──────────
function CenterHead({
  index,
  kicker,
  title,
  sub,
}: {
  index: string;
  kicker: string;
  title: React.ReactNode;
  sub?: React.ReactNode;
}) {
  return (
    <div data-scroll-reveal className="max-w-3xl mx-auto text-center">
      <div className="flex justify-center mb-4">
        <Kicker index={index}>{kicker}</Kicker>
      </div>
      <h2 className={heading()}>{title}</h2>
      {sub ? (
        <p className="text-txt-2 text-lg sm:text-xl mt-4 leading-relaxed">
          {sub}
        </p>
      ) : null}
    </div>
  );
}

// ── Demo caption ─────────────────────────────────────────────
// Every simulated widget says so in plain sight, so invented chat and songs
// can never be read as real viewers or real social proof.
function DemoCaption({
  children,
  as: Tag = "p",
}: {
  children: React.ReactNode;
  as?: "p" | "figcaption";
}) {
  return <Tag className="mt-[0.85rem] text-center text-[0.8rem] text-txt-2">{children}</Tag>;
}

// ── FAQ row (native details/summary, token-styled) ───────────
function FaqRow({ q, a }: { q: string; a: React.ReactNode }) {
  return (
    <details className="group squircle rounded-ds-lg2 border border-hairline bg-elev shadow-edge [transition:border-color_0.2s_ease,background-color_0.2s_ease] open:border-[color-mix(in_srgb,var(--ds-color-brand-500)_30%,var(--ds-color-surface-hairline))] open:bg-[color-mix(in_srgb,var(--ds-color-brand-50)_35%,var(--ds-color-surface-elev))]">
      <summary className="flex cursor-pointer list-none items-center justify-between gap-4 rounded-ds-lg2 px-5 py-4 font-semibold hovered:bg-[color-mix(in_srgb,var(--ds-color-brand-50)_60%,transparent)] focus-visible:outline-brand-500! [&::-webkit-details-marker]:hidden">
        <span className="text-txt-1 text-base sm:text-lg">{q}</span>
        <span
          className="text-brand-600 text-2xl leading-none transition-transform group-open:rotate-45"
          aria-hidden="true"
        >
          +
        </span>
      </summary>
      <div className="px-5 pb-4 text-base leading-relaxed text-txt-2">{a}</div>
    </details>
  );
}

// ── Viewer song request path ─────────────────────────────────
// The three steps a request takes, each linked to the docs page that covers
// it. Claims here mirror features.mdx, bot-commands.mdx, and settings.mdx;
// change them together.
const REQUEST_STEPS: {
  title: string;
  body: React.ReactNode;
  href: string;
  cta: string;
}[] = [
  {
    title: "A viewer asks in chat.",
    body: (
      <>
        They type <code className="font-mono text-txt-1">!sr</code> and a song
        name, or paste an Apple Music, Spotify, or YouTube link. Channel
        points and Bits are optional.
      </>
    ),
    href: "/docs/bot-commands#song-requests",
    cta: "What viewers type",
  },
  {
    title: "You stay in charge.",
    body: "Turn on approval to screen each request first. Hold the queue, limit how many songs one viewer can add, and block songs, artists, or people.",
    href: "/docs/features#request-queue-window",
    cta: "Manage the queue",
  },
  {
    title: "Apple Music plays it.",
    body: "The song plays in the Music app on your Mac. When the queue empties, choose Apple Music AutoPlay, a playlist, or Stop.",
    href: "/docs/features#song-requests",
    cta: "How song requests work",
  },
];

/** Landing page. Section ids are linked from the navbar; keep them stable (see apps/docs/AGENTS.md). */
export default async function HomePage() {
  const [downloadUrl, release] = await Promise.all([
    getLatestDmgUrl(),
    getLatestRelease(),
  ]);
  const downloadPageUrl = pageUrl("/download");
  const faqJsonLd = buildFaqJsonLd();
  const siteJsonLd = homeGraphLd(release?.version ?? null, downloadUrl);

  return (
    <main id="nd-page" tabIndex={-1} className={siteText}>
      <ScrollMotion />
      <script
        type="application/ld+json"
        dangerouslySetInnerHTML={{ __html: jsonLdScript(siteJsonLd) }}
      />
      <script
        type="application/ld+json"
        dangerouslySetInnerHTML={{ __html: jsonLdScript(faqJsonLd) }}
      />
      <section className="relative overflow-hidden bg-page">
        <div className="relative z-1 mx-auto grid w-[min(100%,75rem)] grid-cols-[minmax(0,0.96fr)_minmax(0,1.04fr)] items-center gap-[clamp(2.5rem,5vw,5rem)] px-6 py-[clamp(3rem,7vw,6rem)] max-lg:max-w-2xl max-lg:grid-cols-[minmax(0,1fr)] max-lg:gap-8 max-lg:text-center max-sm:gap-5 max-sm:px-[10%] max-sm:py-9">
          <div className="relative z-1">
            <h1 className={cn(reveal, heading({ size: "page" }), "text-[clamp(2.375rem,5.7vw,4.625rem)] tracking-[-0.015em] text-balance max-sm:text-[2.375rem]")}>
              Apple Music{" "}
              <span className="block text-brand-600">for streamers.</span>
            </h1>
            <p className={cn(reveal, "mt-6 max-w-132 text-[clamp(1.05rem,1.5vw,1.2rem)] leading-[1.65] text-txt-2 [--rise-delay:40ms] max-lg:mx-auto max-sm:mt-[1.15rem]")}>
              {homepageSeo.socialDescription}
            </p>
            <div className={cn(reveal, "mt-[1.8rem] flex flex-wrap items-center gap-[0.7rem] [--rise-delay:80ms] max-lg:justify-center max-sm:mt-[1.15rem] max-sm:flex-col max-sm:items-stretch max-sm:gap-[0.3rem] max-sm:*:w-full")}>
              {/* Desktop primary: the .dmg itself. Phones get SendToMac
                  instead (CSS swap, see the `phone` variant in global.css). */}
              <ButtonAnchor href={downloadUrl} size="lg" className="min-h-14 phone:hidden">
                <Download className="w-4 h-4" aria-hidden="true" />
                Download for Mac
              </ButtonAnchor>
              <SendToMac
                url={downloadPageUrl}
                size="lg"
                className="min-h-14 phone:w-full"
              />
              <Link href="/download" className="inline-flex min-h-11 items-center justify-center gap-2 text-[0.9375rem] text-txt-2 underline-offset-4 hovered:text-txt-1 hovered:underline">
                Other install options
                <ArrowRight className="w-4 h-4" aria-hidden="true" />
              </Link>
            </div>
            <p className={cn(reveal, "mt-4 flex items-center gap-2 text-[0.86rem] text-txt-2 [--rise-delay:80ms] max-lg:justify-center max-sm:mt-[0.35rem] max-sm:flex-wrap max-sm:text-[0.78rem]")}>
              <Check className="w-4 h-4 text-brand-600 dark:text-brand-500" aria-hidden="true" />
              macOS 26+ · Apple Silicon · Free
            </p>
          </div>

          <div className={cn(reveal, "relative isolate mx-auto w-full max-w-124 [--rise-delay:40ms]")}>
            <HeroPlayer />
          </div>
        </div>
      </section>

      <div aria-hidden="true" className="h-0">
        {["chat", "more", "compare", "privacy", "dev-what", "dev-how", "dev-docs"].map((id) => <span id={id} key={id} className="scroll-mt-24" />)}
      </div>
      <section
        id="audiences"
        className="bg-surface px-[10%] md:px-6 py-12 sm:py-16 scroll-mt-20"
      >
        <div className="mx-auto max-w-6xl">
          <CenterHead
            index="01"
            kicker="Your music, connected"
            title={<>One Mac app. Your whole stream.</>}
            sub="Play from the Music app. WolfWave takes care of the rest."
          />

          <div className="mt-12 grid md:grid-cols-3 gap-8">
            {[
              {
                icon: TwitchIcon,
                id: "twitch",
                title: "Let chat pick the next song.",
                body: "Viewers request with !sr. Approve songs or hold the queue, then choose Apple Music AutoPlay or a fallback playlist for what plays next.",
                href: "/docs/features#song-requests",
                cta: "Song request setup",
              },
              {
                icon: MessageSquareText,
                id: "discord",
                title: "Share what’s playing.",
                body: "Your Discord profile shows the current song, album art, and live progress. Works with the current Discord app and the Phoenix beta. No bot or Discord server setup.",
                href: "/docs/features#discord-status",
                cta: "Discord setup",
              },
              {
                id: "developers",
                icon: Music,
                title: "Built for your Mac.",
                body: "A native menu bar app, with optional Stream Deck controls. Turn on the integrations you need and keep your credentials in Keychain.",
                href: "/docs/features#menu-bar-and-music-sync",
                cta: "Mac app guide",
              },
            ].map(({ id, icon: Icon, title, body, href, cta }) => (
              <Link
                key={title}
                id={id}
                href={href}
                data-scroll-reveal
                className="flex min-w-0 scroll-mt-24 flex-col"
              >
                <Icon className="mb-3 h-5 w-5 text-brand-600 dark:text-brand-500" aria-hidden="true" />
                <h3 className={cn(heading({ size: "feature" }), "mb-2")}>{title}</h3>
                <p className="flex-1 text-base leading-relaxed text-txt-2">
                  {body}
                </p>
                <span className={cn(textLink({ arrow: true }), "mt-4")}>
                  {cta}
                  <ArrowRight className="w-3.5 h-3.5" />
                </span>
              </Link>
            ))}
          </div>

          {/* The viewer request path, start to finish. Stays inside section 01
              so the page keeps its five-section spine; every step links to the
              docs page that covers it. */}
          <div
            id="song-requests"
            data-scroll-reveal
            className="mt-12 scroll-mt-24 border-t border-hairline pt-8"
          >
            <div className="flex flex-col md:flex-row md:items-end md:justify-between gap-4">
              <div>
                <h3 className={cn(heading({ size: "feature" }), "mb-2")}>
                  How a song request works
                </h3>
                <p className="text-txt-2 text-base leading-relaxed">
                  From a chat message to the Music app on your Mac, in three
                  steps.
                </p>
              </div>
              <Link
                href="/docs/settings#song-requests"
                className={cn(textLink({ arrow: true }), "shrink-0")}
              >
                Set up song requests
                <ArrowRight className="w-3.5 h-3.5" aria-hidden="true" />
              </Link>
            </div>

            <ol className="mt-8 grid md:grid-cols-3 gap-8">
              {REQUEST_STEPS.map(({ title, body, href, cta }, i) => (
                <li
                  key={title}
                  className="flex flex-col items-start text-left"
                >
                  <div className="flex items-center gap-3 mb-2">
                    <KickerNumber className="font-mono text-xs font-semibold" aria-hidden="true">
                      {i + 1}
                    </KickerNumber>
                    <h4 className="text-txt-1 text-base font-semibold">
                      {title}
                    </h4>
                  </div>
                  <p className="text-txt-2 text-base leading-relaxed flex-1">
                    {body}
                  </p>
                  <Link
                    href={href}
                    className={cn(textLink({ arrow: true }), "mt-4")}
                  >
                    {cta}
                    <ArrowRight className="w-3.5 h-3.5" aria-hidden="true" />
                  </Link>
                </li>
              ))}
            </ol>
          </div>
        </div>
      </section>

      <section
        id="overlay"
        className="bg-page px-[10%] md:px-6 py-12 sm:py-16 scroll-mt-20"
      >
        <div className="mx-auto max-w-6xl grid md:grid-cols-2 gap-8 lg:gap-12 items-center">
          <div data-scroll-reveal className="text-center md:text-left">
            <Kicker index="02">Stream overlay</Kicker>
            <h2 className={cn(heading(), "mt-5")}>
              Your music. On the scene.
            </h2>
            <p className="text-txt-2 text-lg mt-5 leading-relaxed">
              Add one browser source to OBS. Pick a theme and layout in the preview,
              then make it yours in WolfWave.
            </p>
            <Link
              href="/docs/obs-overlay"
              className={cn(textLink({ arrow: true }), "mt-6")}
            >
              Set up the overlay
              <ArrowRight className="w-3.5 h-3.5" aria-hidden="true" />
            </Link>
          </div>

          <figure data-scroll-reveal className="mx-auto w-full max-w-140">
            <div
              className="overflow-hidden rounded-ds-2xl border border-hairline shadow-[0_8px_24px_-16px_rgba(0,0,0,0.18)]"
              role="group"
              aria-label="WolfWave overlay rendered inside an OBS browser source"
            >
              <div
                className="flex items-center gap-2 border-b border-hairline bg-surface px-4 py-2.5 font-mono text-xs text-txt-2"
                aria-hidden="true"
              >
                {trafficLights.map((color) => (
                  <span
                    key={color}
                    className={cn("h-2.5 w-2.5 rounded-full dark:filter-[saturate(0.65)_brightness(0.9)]", color)}
                  />
                ))}
                <span className="ml-2">localhost:8766/</span>
              </div>
              {/* Stage backdrop. Neutral checkerboard to read as "browser source" */}
              <div className="bg-[#0d0d0f] bg-[linear-gradient(45deg,rgba(255,255,255,0.025)_25%,transparent_25%),linear-gradient(-45deg,rgba(255,255,255,0.025)_25%,transparent_25%),linear-gradient(45deg,transparent_75%,rgba(255,255,255,0.025)_75%),linear-gradient(-45deg,transparent_75%,rgba(255,255,255,0.025)_75%)] bg-size-[16px_16px] bg-position-[0_0,0_8px,8px_-8px,-8px_0]">
                <OBSOverlayWidget />
              </div>
            </div>
            <DemoCaption as="figcaption">Demo. Songs are made up.</DemoCaption>
          </figure>
        </div>
      </section>

      <section
        id="faq"
        className="bg-surface px-[10%] md:px-6 py-12 sm:py-16 scroll-mt-20"
      >
        <div className="mx-auto max-w-3xl">
          <CenterHead
            index="03"
            kicker="Before you download"
            title={<>A few things worth knowing.</>}
            sub="The common questions, answered. Setup details live in the full FAQ."
          />

          <div className="mt-8 space-y-3">
            {landingFaq.map((item) => (
              <FaqRow key={item.q} q={item.q} a={item.node} />
            ))}
          </div>

          <p className="mt-10 text-center text-sm text-txt-2">
            More questions?{" "}
            <Link href="/docs/faq" className={textLink()}>
              Read the full FAQ
            </Link>{" "}
            or{" "}
            <a
              href={DISCORD_URL}
              target="_blank"
              rel="noopener noreferrer"
              className={textLink()}
            >
              ask in Discord
            </a>
            .
          </p>
        </div>
      </section>

      <section id="cta" className="bg-page px-[10%] md:px-6 py-12 sm:py-16 scroll-mt-20">
        <div data-scroll-reveal className="mx-auto max-w-4xl text-center">
          <h2 className={heading()}>
            Press play.
            <br />
            <span className="text-brand-600">We&apos;ll handle the rest.</span>
          </h2>
          <div className="mt-8 flex flex-col sm:flex-row items-center justify-center gap-3">
            <ButtonAnchor href={downloadUrl} className="w-full sm:w-auto phone:hidden">
              <Download className="w-4 h-4" aria-hidden="true" />
              Download for Mac
            </ButtonAnchor>
            <SendToMac
              url={downloadPageUrl}
              className="w-full sm:w-auto"
            />
            <ButtonLink href="/docs" variant="secondary" className="w-full sm:w-auto">
              Read the docs
              <ArrowRight className="w-4 h-4" />
            </ButtonLink>
          </div>
          <p className="mt-5 text-sm text-txt-2">
            Free forever · macOS 26+ · Apple Silicon · Apple Music
          </p>
          <p className="mt-2 hidden text-sm text-txt-2 phone:block">
            WolfWave installs on a Mac. Send yourself the link.
          </p>
        </div>
      </section>

    </main>
  );
}
