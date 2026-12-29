import { defineDocs } from 'fumadocs-mdx/macro';
import { type InferPageType, loader } from 'fumadocs-core/source';
import { metaSchema, pageSchema } from 'fumadocs-core/source/schema';
import { z } from 'zod';
import { docsTreePlugin } from './docs-tree';
import { absoluteUrl, docsPageUrl } from './site';

// Adds the SEO / Open Graph fields read by `app/og/docs/[...slug]/route.tsx`
// and page metadata; all optional so existing pages stay valid.
const extendedFrontmatter = pageSchema.extend({
  keywords: z.array(z.string()).optional(),
  ogChips: z.array(z.string()).optional(),
  ogEyebrow: z.string().optional(),
  ogTitle: z.string().optional(),
  ogDescription: z.string().optional(),
  // `<title>` override for search results when the sidebar/visible title is
  // too short to say what the page is for ("Install"). Not shown on the page.
  metaTitle: z.string().optional(),
});

// Compiled by the bundler plugin (`createMDX` in next.config.mjs), so the options
// must stay inline literals. MDX plugins are in source.config.ts.
const docs = defineDocs({
  dir: 'content/docs',
  docs: {
    // Every page is prerendered, so load bodies up front instead of per page.
    async: false,
    schema: extendedFrontmatter,
  },
  meta: {
    schema: metaSchema,
  },
});

// See https://fumadocs.dev/docs/headless/source-api for more info
export const source = loader({
  baseUrl: '/docs',
  source: docs.toFumadocsSource(),
  // Turns the meta.json groups into collapsible sidebar folders and applies the
  // short sidebar labels (lib/docs-tree.ts, lib/docs-nav.ts).
  plugins: [docsTreePlugin()],
});

/** Returns the OG-image slug segments + absolute URL for a docs page's social card. */
export function getPageImage(page: InferPageType<typeof source>) {
  const segments = [...page.slugs, 'image.png'];

  return {
    segments,
    url: absoluteUrl(`/og/docs/${segments.join('/')}`),
  };
}

/**
 * Renders a docs page as plain markdown for the llms-full.txt export: title,
 * canonical URL, one-line description, then the processed body.
 */
export async function getLLMText(page: InferPageType<typeof source>) {
  const processed = await page.data.getText('processed');
  const description = page.data.description ? `\n\n> ${page.data.description}` : '';

  return `# ${page.data.title}

URL: ${docsPageUrl(page.url)}${description}

${processed}`;
}
