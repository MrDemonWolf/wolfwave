"use client";
import type { ComponentProps } from "react";
import Link from "fumadocs-core/link";
import { usePathname } from "fumadocs-core/framework";
import { useNotebookLayout } from "fumadocs-ui/layouts/notebook";
import { PanelLeft } from "lucide-react";

const iconButton =
  "inline-grid size-11 place-items-center rounded-(--ds-radius-md) text-txt-2 hovered:bg-(--ww-fill) hovered:text-txt-1 md:hidden [&_svg]:size-5";

/**
 * Docs top bar. Same pieces, order and look as the landing navbar (logo,
 * site links, search, theme, Download), so moving between the homepage and
 * the docs keeps one header. Replaces the Notebook layout's default header
 * slot; the sidebar trigger opens the page tree on phones.
 *
 * `cn` inside Fumadocs' slots does not know our `rounded-ds-*` names, so the
 * slot classes use `rounded-(--ds-radius-md)`.
 */
export function DocsHeader(props: ComponentProps<"header">) {
  const { slots, navItems } = useNotebookLayout();
  const pathname = usePathname();
  const links = navItems.filter((item) => item.type === undefined || item.type === "main");
  const buttons = navItems.filter((item) => item.type === "button");

  /** "page" on the exact page, "true" inside a section (Docs on a docs page), else undefined. */
  const currentState = (url: string, mode: "url" | "nested-url" | "none" = "url") => {
    if (mode === "none" || url.includes("#")) return undefined;
    const clean = url.replace(/\/$/, "");
    const current = pathname.replace(/\/$/, "");
    if (current === clean) return "page" as const;
    return mode === "nested-url" && current.startsWith(`${clean}/`) ? ("true" as const) : undefined;
  };

  return (
    <header id="nd-subnav" {...props} className="sticky top-(--fd-docs-row-1) isolate z-30 h-(--fd-header-height) [grid-area:header] before:absolute before:inset-x-[-100vw] before:inset-y-0 before:-z-1 before:border-b before:border-hairline before:bg-page/86 before:backdrop-blur-xl before:backdrop-saturate-180">
      {/* The frosted ::before runs edge to edge, past the layout's max width;
          the layout clips horizontal overflow, so it stops at the viewport. */}
      <div className="flex h-full items-center gap-5 px-4 md:px-6">
        {slots.navTitle ? <slots.navTitle className="inline-flex shrink-0 items-center gap-2.5" /> : null}
        <nav aria-label="Site" className="hidden items-center gap-0.5 lg:flex">
          {links.map((item) =>
            "url" in item && item.url ? (
              <Link
                key={item.url}
                href={item.url}
                className="rounded-ds-md px-[0.8rem] py-[0.4rem] text-[0.9rem] font-medium tracking-[-0.005em] text-txt-2 transition-[background-color,color] duration-fast ease-standard hovered:bg-(--ww-fill) hovered:text-txt-1 data-[active=true]:text-txt-1"
                data-active={currentState(item.url, item.active) !== undefined}
                aria-current={currentState(item.url, item.active)}
              >
                {item.text}
              </Link>
            ) : null,
          )}
        </nav>
        <div className="ms-auto flex items-center gap-2">
          {slots.searchTrigger ? (
            <>
              <slots.searchTrigger.full hideIfDisabled className="hidden h-9 w-56 rounded-(--ds-radius-md) border-hairline bg-surface text-txt-2 hover:bg-surface hover:text-txt-2 md:flex" />
              <slots.searchTrigger.sm hideIfDisabled className={iconButton} />
            </>
          ) : null}
          {slots.themeSwitch ? <slots.themeSwitch className="hidden md:inline-flex" /> : null}
          {buttons.map((item) =>
            "url" in item && item.url ? (
              <Link key={item.url} href={item.url} className="hidden h-9 items-center rounded-ds-md bg-brand-fill px-4 text-[0.875rem] font-semibold text-white hovered:bg-[color-mix(in_srgb,var(--brand-fill)_88%,#000)] md:inline-flex">
                {item.text}
              </Link>
            ) : null,
          )}
          {slots.sidebar ? (
            <slots.sidebar.trigger className={iconButton} aria-label="Open navigation">
              <PanelLeft aria-hidden="true" />
            </slots.sidebar.trigger>
          ) : null}
        </div>
      </div>
    </header>
  );
}
