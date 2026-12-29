import type { Metadata } from "next";
import { ArrowRight, AudioLines, Check, Moon, Sun } from "lucide-react";
import tokens from "../../../../../design-system/tokens.json";
import { contrastRatio } from "../../../../../design-system/contrast";
import { absoluteUrl, pageUrl, repoUrl } from "@/lib/site";
import { jsonLdScript } from "@/lib/seo";
import { ButtonAnchor, ButtonLink } from "@/components/ui/button";
import { Kicker } from "@/components/ui/kicker";
import { heading, siteText } from "@/components/ui/styles";
import { cn } from "@/lib/cn";

const title = "WolfWave Design System: Color, Typography & Motion";
const description = "Explore WolfWave’s shared design system: Montserrat and Roboto typography, accessible light and dark colors, reusable components, and considered motion.";
const image = { url: absoluteUrl("/og/docs/design-system/image.png"), width: 1200, height: 630, alt: "WolfWave Design System: tokens, components, brand, and one shared source." };

const section = "mx-auto max-w-6xl scroll-mt-24 border-t border-hairline px-6 py-20 max-md:px-[10%] max-md:py-14";
const sectionHead = "mb-8 max-w-176";
const sectionTitle = cn(heading(), "my-4 text-[clamp(1.875rem,3.8vw,var(--ds-font-size-web-section))] leading-[1.15]");
const specimen = "min-w-0 rounded-[1.25rem] border border-hairline bg-surface p-8 max-md:p-6";
const specimenTitle = "mt-4 mb-4 flex items-center gap-2.5 text-xl/[1.6] font-semibold";
const label = "text-sm/[1.6] font-semibold text-txt-2";
const note = "mt-6 max-w-216 text-[0.9375rem] leading-[1.75] text-txt-2";
const actions = "mt-7 flex flex-wrap gap-3";
const twoColumns = "grid grid-cols-1 gap-5 md:grid-cols-2";

export const metadata: Metadata = {
  title: { absolute: title }, description,
  keywords: ["WolfWave design system", "accessible macOS app design", "WolfWave design tokens", "stream overlay design"],
  alternates: { canonical: pageUrl("/design-system") },
  openGraph: { type: "website", title, description, url: pageUrl("/design-system"), siteName: "WolfWave", images: [image] },
  twitter: { card: "summary_large_image", title, description, images: [image.url] },
};

export default function DesignSystemPage() {
  return (
    <main id="nd-page" tabIndex={-1} className={cn(siteText, "text-txt-1")}>
      <script type="application/ld+json" dangerouslySetInnerHTML={{ __html: jsonLdScript({
        "@context": "https://schema.org", "@type": "WebPage", name: title, description,
        url: pageUrl("/design-system"), about: { "@type": "SoftwareApplication", name: "WolfWave", operatingSystem: "macOS 26+", applicationCategory: "MultimediaApplication" },
      }) }} />
      <header className="mx-auto max-w-6xl px-6 pt-24 pb-20 max-md:px-[10%] max-md:pt-16 max-md:pb-14">
        <Kicker as="p"><AudioLines size={16} aria-hidden="true" /> The WolfWave system</Kicker>
        <h1 className={cn(heading({ size: "page" }), "my-6 max-w-240 text-[clamp(2.375rem,5.6vw,var(--ds-font-size-web-hero))]")}>Every detail.<br /><span className="text-brand-600">On the same wavelength.</span></h1>
        <p className="max-w-172 text-xl leading-[1.7] text-txt-2">A shared visual language for a small Mac app with a big presence. Clear type, quiet surfaces, and motion that keeps up with your music.</p>
        <nav aria-label="Design system sections" className={actions}>
          {["Typography", "Color", "Components", "Motion"].map((label) => <ButtonAnchor key={label} href={`#${label.toLowerCase()}`} variant="secondary">{label}</ButtonAnchor>)}
        </nav>
      </header>

      <section id="typography" className={section} aria-labelledby="typography-title">
        <div className={sectionHead}><Kicker as="p">01 / Typography</Kicker><h2 id="typography-title" className={sectionTitle}>A familiar voice. Room to read.</h2><p className="leading-[1.75] text-txt-2">Drawn from the MrDemonWolf website: Montserrat for headings, Roboto for reading, and JetBrains Mono for code. Web body text starts at 16px with generous line spacing.</p></div>
        <div className={twoColumns}>
          <div className={specimen}><span className={label}>Montserrat / Display</span><p className="my-7 font-display text-[clamp(2rem,4vw,3.5rem)] leading-[1.15] font-medium tracking-[-0.03em]">Made for<br />your next set.</p><p className="leading-[1.75] text-txt-2">Medium and semibold. Balanced lines, deliberate spacing.</p></div>
          <div className={specimen}><span className={label}>Roboto / Body</span><p className="my-7 text-lg leading-[1.75]">Your music belongs in the moment. Keep the current song in view, let chat join the queue, and carry on with your stream.</p><p className="font-mono leading-[1.75]">JetBrains Mono / !song</p><div className="mt-8 flex flex-wrap gap-6">{["webSmall", "webBody", "webSection", "webHero"].map((key) => <span key={key} className="grid gap-1 text-sm/[1.6] text-txt-2"><strong className="text-xl/[1.6] text-txt-1">{tokens.font.size[key as keyof typeof tokens.font.size]}px</strong>{key.replace("web", "")}</span>)}</div></div>
        </div>
        <p className={note}>Headlines scale down to fit smaller screens. Native app controls retain their macOS type scale; web sizes are separate tokens.</p>
      </section>

      <section id="color" className={section} aria-labelledby="color-title">
        <div className={sectionHead}><Kicker as="p">02 / Color & contrast</Kicker><h2 id="color-title" className={sectionTitle}>Bright personality. Clear information.</h2><p className="leading-[1.75] text-txt-2">System blue anchors the product. Primary, secondary, and muted text tokens meet 7:1 contrast on the three solid surfaces in each theme. Color always has a text label.</p></div>
        <div className={twoColumns}>
          {(["light", "dark"] as const).map((mode) => <article key={mode} className="min-w-0 rounded-[1.25rem] border p-8 max-md:p-6" style={{ background: tokens.color.surface[mode].base, color: tokens.color.text[mode].primary, borderColor: tokens.color.surface[mode].hairline }}>
            <h3 className="mb-4 flex items-center gap-2.5 text-xl/[1.6] font-semibold">{mode === "light" ? <Sun aria-hidden="true" size={20} /> : <Moon aria-hidden="true" size={20} />}{mode === "light" ? "Light" : "Dark"} appearance</h3>
            <p className="mb-6 leading-[1.7]" style={{ color: tokens.color.text[mode].secondary }}>A quieter background for whatever is playing.</p>
            {Object.entries(tokens.color.text[mode]).map(([role, foreground]) => <div key={role} className="flex items-center gap-3 py-4" style={{ color: foreground }}><span className="h-8 w-8 shrink-0 rounded-lg" style={{ background: foreground }} /><span>{role}<code className="mt-1 block text-sm/[1.6]">{foreground}</code></span><strong className="ml-auto text-right tabular-nums">{contrastRatio(foreground, tokens.color.surface[mode].base).toFixed(2)}:1<span className="block text-sm/[1.6] font-normal">AAA text</span></strong></div>)}
          </article>)}
        </div>
        <p className={note}>These are measured token pairs, not a blanket accessibility certification. Interactive text targets AA (4.5:1); large text and meaningful UI boundaries target 3:1. Transparent overlays must be checked against the actual scene.</p>
      </section>

      <section id="components" className={section} aria-labelledby="components-title">
        <div className={sectionHead}><Kicker as="p">03 / Components</Kicker><h2 id="components-title" className={sectionTitle}>Small pieces. One clear rhythm.</h2><p className="leading-[1.75] text-txt-2">Flat cards, simple hierarchy, and actions you can reach with a keyboard. These examples use the same components and styles as the website.</p></div>
        <div className={twoColumns}>
          <article className={specimen}><span className={label}>Actions / Primary & secondary</span><h3 className={specimenTitle}>Ready when you are.</h3><p className="leading-[1.75] text-txt-2">One next step, with help close by.</p><div className={actions}><ButtonLink href="/download" variant="primary">Get WolfWave <ArrowRight size={16} aria-hidden="true" /></ButtonLink><ButtonLink href="/docs" variant="secondary">Read the docs</ButtonLink></div></article>
          <article className={specimen}><span className={label}>Feedback / Text & icon</span><h3 className={specimenTitle}><Check size={20} aria-hidden="true" /> All in sync</h3><p className="leading-[1.75] text-txt-2">State is spelled out, with an icon to reinforce it. Focus rings show where you are when navigating by keyboard.</p><ButtonLink href="/#overlay" variant="secondary">Explore the overlay <ArrowRight size={16} aria-hidden="true" /></ButtonLink></article>
        </div>
      </section>

      <section id="motion" className={section} aria-labelledby="motion-title">
        <div className={sectionHead}><Kicker as="p">04 / Motion</Kicker><h2 id="motion-title" className={sectionTitle}>Feel the change. Keep your focus.</h2><p className="leading-[1.75] text-txt-2">Short transitions explain what changed. Transform and opacity carry entrances; reduced motion keeps the same information without movement.</p></div>
        <div className="grid grid-cols-1 gap-4 md:grid-cols-3">{Object.entries(tokens.motion.duration).map(([name, duration]) => <button type="button" key={name} className={cn(specimen, "group cursor-pointer text-left")} aria-label={`Preview ${name} motion, ${duration} milliseconds`}><span className={label}>{name}</span><span className="my-2 block text-[2.5rem] font-medium">{duration}<span className="ml-1 text-base/[1.6]">ms</span></span><span className="block h-2 overflow-hidden rounded-2xl bg-hairline"><span className="block h-full w-1/4 rounded-[inherit] bg-brand-fill transition-transform ease-standard group-focus-within:translate-x-[300%] group-hovered:translate-x-[300%] motion-reduce:transition-none" style={{ transitionDuration: `${duration}ms` }} /></span></button>)}</div>
        <p className={note}>Hover or focus the motion samples to compare timing. Overlay progress pauses while hidden; preview colors come from the same tokens as the shipped widget.</p>
        <div className={actions}><ButtonLink href="/docs/design-system" variant="primary">Explore the full reference <ArrowRight aria-hidden="true" size={16} /></ButtonLink><ButtonAnchor variant="secondary" href={`${repoUrl}/blob/main/design-system/tokens.json`}>View the source tokens</ButtonAnchor></div>
      </section>
    </main>
  );
}
