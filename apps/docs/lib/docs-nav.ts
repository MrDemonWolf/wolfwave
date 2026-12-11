import type { SearchResultItem } from 'fumadocs-core/search/client';

/** Put the best matching guide first, keeping its headings, excerpts and tables together. */
export function guideFirst(items: SearchResultItem[], query: string): SearchResultItem[] {
  const term = query.trim().toLowerCase();
  if (!term) return items;
  const groups: { rank: number; items: SearchResultItem[] }[] = [];
  for (const item of items) {
    if (item.type === 'page') {
      const title = item.content.toLowerCase();
      const command = term.startsWith('!') && item.url === '/docs/bot-commands';
      const rank = command || title === term ? 0 : title.startsWith(term + ' ') ? 1 : 3;
      groups.push({ rank, items: [item] });
      continue;
    }
    const group = groups.at(-1);
    if (!group) return items;
    if (item.type === 'heading' && item.content.toLowerCase() === term) {
      group.rank = Math.min(group.rank, 2);
    }
    group.items.push(item);
  }
  return groups.sort((a, b) => a.rank - b.rank).flatMap((group) => group.items);
}

/**
 * Shorter sidebar labels, keyed by page URL. A page that isn't listed shows
 * its title. Page order and groups live in `content/docs/meta.json`, and
 * `lib/docs-tree.ts` turns each `---Group---` separator there into a
 * collapsible sidebar folder, so a label never changes a page's `<h1>`,
 * `<title>`, or URL.
 */
export const SIDEBAR_LABELS: Readonly<Record<string, string>> = {
  "/docs/listening-history": "Listening History",
  "/docs/faq": "FAQ",
  "/docs/support": "Help & Support",
  "/docs/comparison": "Compare Alternatives",
  "/docs/acknowledgements": "Acknowledgements",
  "/docs/widget": "OBS Widget Internals",
  "/docs/design-system": "Overview",
  "/docs/design-system/components": "Components",
};
