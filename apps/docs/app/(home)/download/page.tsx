import type { Metadata } from "next";
import {
  ArrowRight,
  Download,
  Terminal,
} from "lucide-react";
import { GithubIcon } from "@/components/icons";
import {
  absoluteUrl,
  getLatestDmgUrl,
  getLatestVersion,
  homepageSeo,
  pageUrl,
  repoUrl,
} from "@/lib/site";
import { ButtonAnchor, ButtonLink } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Pill } from "@/components/ui/pill";
import { codeBlock, heading, reveal, siteText } from "@/components/ui/styles";
import { cn } from "@/lib/cn";
import { downloadGraphLd, jsonLdScript } from "@/lib/seo";
import { SendToMac } from "../_widgets/SendToMac";
import { CopyButton } from "./copy-button";

// ── Constants ────────────────────────────────────────────────
const REPO_URL = repoUrl;
const BREW_CMD = "brew tap mrdemonwolf/den\nbrew install --cask wolfwave";

const SOCIAL_TITLE = "Download WolfWave: Free for macOS 26+";
const SOCIAL_DESCRIPTION =
  "Free Apple Music app for Mac streamers. Twitch song requests, AutoPlay handoff, Discord Rich Presence, and OBS. Signed DMG or Homebrew.";
const SOCIAL_IMAGE = {
  url: absoluteUrl("/opengraph-image.png"),
  width: 1200,
  height: 630,
  alt: homepageSeo.ogImageAlt,
};

// `title.absolute`: the string already names WolfWave, so the root
// "%s | WolfWave" template would brand it twice. `openGraph` and `twitter` are
// spelled out in full: Next replaces (does not merge) these objects, so a
// partial `openGraph` here dropped the card image and the page inherited the
// homepage's Twitter title.
export const metadata: Metadata = {
  title: { absolute: "Download WolfWave: Free for macOS 26+ (DMG or Homebrew)" },
  description:
    "Download WolfWave free for macOS 26+ on Apple Silicon. Take Twitch song requests and hand playback to Apple Music AutoPlay. Signed .dmg or Homebrew.",
  keywords: [
    "download wolfwave",
    "wolfwave dmg",
    "brew install wolfwave",
    "brew tap mrdemonwolf/den",
    "apple music twitch bot download",
    "apple music autoplay twitch download",
    "free macos streamer app",
  ],
  alternates: { canonical: pageUrl("/download") },
  openGraph: {
    type: "website",
    url: pageUrl("/download"),
    siteName: "WolfWave",
    title: SOCIAL_TITLE,
    description: SOCIAL_DESCRIPTION,
    images: [SOCIAL_IMAGE],
  },
  twitter: {
    card: "summary_large_image",
    site: "@mrdemonwolf",
    creator: "@mrdemonwolf",
    title: SOCIAL_TITLE,
    description: SOCIAL_DESCRIPTION,
    images: [SOCIAL_IMAGE.url],
  },
};

/** Download page: latest DMG (resolved at build time) plus the Homebrew command. */
export default async function DownloadPage() {
  const [downloadUrl, version] = await Promise.all([getLatestDmgUrl(), getLatestVersion()]);

  return (
    <main id="nd-page" tabIndex={-1} className={siteText}>
      <script
        type="application/ld+json"
        dangerouslySetInnerHTML={{ __html: jsonLdScript(downloadGraphLd(version, downloadUrl)) }}
      />
      {/* ═══════════════ HERO ═══════════════ */}
      <section className="relative overflow-hidden">
        <div className="relative z-10 px-[10%] md:px-6 pt-12 pb-8 sm:pt-16">
          <div className="mx-auto max-w-3xl text-center">
            <Pill tone="brand" className={reveal}>
              macOS 26+ · Apple Silicon · Apple Music
            </Pill>
            <h1 className={cn(reveal, heading({ size: "page" }), "mt-4 text-5xl sm:text-7xl")}>
              Download WolfWave
            </h1>
            <p className={cn(reveal, "mx-auto mt-4 max-w-md text-lg leading-relaxed text-txt-2 [--rise-delay:40ms] sm:text-xl")}>
              Tiny menu bar app. Install in under a minute.
            </p>

            <div className={cn(reveal, "mt-8 flex flex-col items-center justify-center gap-3 [--rise-delay:80ms] sm:flex-row")}>
              <ButtonAnchor href={downloadUrl} size="lg" className="phone:hidden">
                <Download className="w-4 h-4" aria-hidden="true" />
                Download .dmg
              </ButtonAnchor>
              <SendToMac
                url={pageUrl("/download")}
                size="lg"
                className="phone:w-full"
              />
              <ButtonAnchor
                href={REPO_URL}
                target="_blank"
                rel="noopener noreferrer"
                variant="ghost"
                size="lg"
                className="phone:w-full"
              >
                <GithubIcon className="w-4 h-4" aria-hidden="true" />
                View on GitHub
              </ButtonAnchor>
            </div>

            <p className="mt-4 hidden text-sm text-txt-2 phone:block">
              WolfWave installs on a Mac. Send yourself the link.
            </p>

            <p className="mt-6 text-sm text-txt-2">
              Free · Open source · Signed by MrDemonWolf · Notarized by Apple
            </p>
          </div>
        </div>
      </section>

      {/* ═══════════════ INSTALL METHODS ═══════════════ */}
      <section className="bg-page px-[10%] md:px-6 pb-12">
        <div className="mx-auto max-w-5xl">
          <div className="grid md:grid-cols-2 gap-6 items-stretch">
            {/* DMG */}
            <Card className="flex h-full flex-col">
              <div className="flex items-center justify-between gap-3 mb-4">
                <Download className="h-5 w-5 text-brand-600 dark:text-brand-500" aria-hidden="true" />
                <Pill tone="brand">Recommended</Pill>
              </div>
              <h2 className={cn(heading({ size: "card" }), "mb-2")}>
                DMG installer
              </h2>
              <p className="text-txt-2 text-base leading-relaxed flex-1">
                Drag to Applications. Auto-updates via Sparkle.
              </p>
              <ButtonAnchor href={downloadUrl} className="mt-6">
                <Download className="w-4 h-4" />
                Download .dmg
              </ButtonAnchor>
            </Card>

            {/* Homebrew */}
            <Card className="flex h-full flex-col">
              <div className="flex items-center justify-between gap-3 mb-4">
                <Terminal className="h-5 w-5 text-brand-600 dark:text-brand-500" aria-hidden="true" />
                <Pill tone="page">Homebrew</Pill>
              </div>
              <h2 className={cn(heading({ size: "card" }), "mb-2")}>
                Command line
              </h2>
              <p className="text-txt-2 text-base leading-relaxed mb-4">
                Update with <code className="font-mono text-txt-1 whitespace-nowrap">brew upgrade wolfwave</code>.
              </p>
              <pre className={cn(codeBlock, "flex-1")}>{BREW_CMD}</pre>
              <div className="mt-4 flex justify-end">
                <CopyButton value={BREW_CMD} label="Copy command" />
              </div>
            </Card>
          </div>

          {/* ═══════════════ TRUST + REQUIREMENTS ═══════════════ */}
          <div className="mt-8 flex flex-wrap items-center justify-center gap-2">
            {["Notarized", "Keychain", "No telemetry", "GPL-3.0"].map(
              (label) => (
                <Pill key={label}>{label}</Pill>
              ),
            )}
          </div>
          <p className="text-txt-2 text-sm text-center mt-4 max-w-xl mx-auto">
            Requires macOS 26 Tahoe, Apple Silicon, and the Apple Music app. Intel Macs and Spotify are not supported.
          </p>

          <div className="mt-8 flex flex-wrap items-center justify-center gap-3">
            <ButtonLink href="/docs/installation" variant="ghost">
              Installation guide
              <ArrowRight className="w-3.5 h-3.5" />
            </ButtonLink>
            <ButtonLink href="/docs/features" variant="ghost">
              Usage guide
              <ArrowRight className="w-3.5 h-3.5" />
            </ButtonLink>
          </div>
        </div>
      </section>
    </main>
  );
}
