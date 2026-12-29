import { getPageImage, source } from '@/lib/source';
import {
  DocsBody,
  DocsDescription,
  DocsPage,
  DocsTitle,
  MarkdownCopyButton,
} from 'fumadocs-ui/layouts/notebook/page';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { getMDXComponents } from '@/mdx-components';
import type { Metadata } from 'next';
import { createRelativeLink } from 'fumadocs-ui/mdx';
import { ChevronRight, SquarePen } from 'lucide-react';
import { groupForUrl } from '@/lib/docs-tree';
import { docsPageUrl, repoUrl } from '@/lib/site';
import { docsPageLd, docsTitle, jsonLdScript, lastCommitDate } from '@/lib/seo';

/** Secondary-colored link that darkens on hover. */
const quietLink = 'text-txt-2 transition-[color] duration-fast ease-standard hovered:text-txt-1';

const updatedFormat = new Intl.DateTimeFormat('en-US', { dateStyle: 'long', timeZone: 'UTC' });

/**
 * One MDX docs page: breadcrumb (docs home › group) and page actions, the title
 * and lede between two hairlines, the body, then "last updated" and an edit link
 * above Fumadocs' previous/next cards. TechArticle + BreadcrumbList JSON-LD (see
 * `lib/seo.ts`). The docs home is a normal page too, minus the breadcrumb row
 * and the TOC.
 */
export default async function Page(props: PageProps<'/docs/[[...slug]]'>) {
  const params = await props.params;
  const page = source.getPage(params.slug);
  if (!page) notFound();

  const MDX = page.data.body;
  const url = docsPageUrl(page.url);
  const isDocsRoot = !params.slug?.length;
  const absolutePath = (page as { absolutePath?: string }).absolutePath;
  const updated = lastCommitDate(absolutePath);
  const editUrl = `${repoUrl}/blob/main/apps/docs/content/docs/${page.path}`;
  const group = groupForUrl(source.getPageTree(), page.url);

  const jsonLd = docsPageLd({
    url,
    title: page.data.title,
    description: page.data.description,
    dateModified: updated,
    isDocsRoot,
  });

  return (
    <DocsPage
      toc={page.data.toc}
      full={page.data.full}
      breadcrumb={{ enabled: false }}
      // The docs home is one short screen, so it skips the TOC. Full-width
      // pages have none either, so neither gets the "On this page" bar.
      tableOfContent={{ style: 'clerk', ...(isDocsRoot ? { enabled: false } : {}) }}
      tableOfContentPopover={{ style: 'clerk', ...(isDocsRoot || page.data.full ? { enabled: false } : {}) }}
    >
      <script
        type="application/ld+json"
        dangerouslySetInnerHTML={{ __html: jsonLdScript(jsonLd) }}
      />
      <header className="mb-8 border-b border-hairline pb-7">
        {/* The docs home has no trail and no Markdown export, so it shows
            just the title and lede. */}
        {isDocsRoot ? null : (
          <div className="mb-7 flex min-h-8 flex-wrap items-center justify-between gap-4 border-b border-hairline pb-4">
            <nav aria-label="Breadcrumb" className="flex min-w-0 items-center gap-1.5 text-[0.875rem] text-txt-2">
              <Link href="/docs" className={quietLink}>WolfWave docs</Link>
              {group ? (
                <>
                  <ChevronRight aria-hidden="true" className="size-3.5 shrink-0 opacity-60" />
                  <span>{group}</span>
                </>
              ) : null}
            </nav>
            <div>
              <MarkdownCopyButton
                markdownUrl={`/llms.mdx${page.url}.md`}
                className="h-8 gap-1.5 rounded-(--ds-radius-md) border-hairline bg-transparent px-2.5 text-[0.8125rem] leading-[calc(1/0.75)] text-txt-2 hovered:bg-(--ww-fill) hovered:text-txt-1"
              />
            </div>
          </div>
        )}
        <DocsTitle className="font-display text-[clamp(1.875rem,1.6rem+0.9vw,2.25rem)] leading-[1.15] tracking-[-0.02em] text-balance text-txt-1 dark:font-medium">{page.data.title}</DocsTitle>
        <DocsDescription className="mt-3 mb-0 text-[1.0625rem] leading-[1.55] text-pretty text-txt-2">{page.data.description}</DocsDescription>
      </header>
      <DocsBody>
        <MDX
          components={getMDXComponents({
            // this allows you to link to other pages with relative file paths
            a: createRelativeLink(source, page),
          })}
        />
      </DocsBody>
      <div data-page-end className="mt-14 mb-5 flex flex-wrap items-center justify-between gap-x-4 gap-y-2 border-t border-hairline pt-5 text-[0.8125rem] text-txt-2">
        {updated ? (
          <p>
            Last updated <time dateTime={updated.toISOString()}>{updatedFormat.format(updated)}</time>
          </p>
        ) : (
          <span />
        )}
        <a
          href={editUrl}
          target="_blank"
          rel="noopener noreferrer"
          className={`inline-flex items-center gap-1.5 ${quietLink}`}
        >
          <SquarePen aria-hidden="true" className="size-3.5" />
          Edit this page
        </a>
      </div>
    </DocsPage>
  );
}

/** Static export: one param set per docs page. */
export async function generateStaticParams() {
  return source.generateParams();
}

/** Keywords merged into every page's own `keywords` frontmatter. */
const GLOBAL_KEYWORDS = [
  'WolfWave',
  'Apple Music',
  'Twitch',
  'Discord',
  'macOS',
  'menu bar',
  'now playing',
  'stream overlay',
  'OBS',
  'open source',
];

/**
 * Per-page metadata. `<title>` is `metaTitle` (search-intent wording) when set,
 * else the visible `title`; see `docsTitle` for the double-brand rule. Canonical, OpenGraph/Twitter cards (image from `getPageImage`), merged keywords. */
export async function generateMetadata(props: PageProps<'/docs/[[...slug]]'>): Promise<Metadata> {
  const params = await props.params;
  const page = source.getPage(params.slug);
  if (!page) notFound();

  const isChangelog = params.slug?.join('/') === 'changelog';
  const url = docsPageUrl(page.url);
  const ogImage = getPageImage(page).url;
  const ogTitle = page.data.ogTitle ?? page.data.title;
  const ogDescription = page.data.ogDescription ?? page.data.description;
  const alt = `${ogTitle}. WolfWave for Apple Music on macOS (Twitch, Discord, OBS)`;
  const pageKeywords = page.data.keywords ?? [];

  return {
    title: docsTitle(page.data.metaTitle ?? page.data.title),
    description: page.data.description,
    ...(isChangelog ? { robots: { index: false, follow: true } } : {}),
    keywords: [...new Set([...pageKeywords, ...GLOBAL_KEYWORDS])],
    alternates: {
      canonical: url,
    },
    openGraph: {
      type: 'article',
      url,
      siteName: 'WolfWave',
      title: ogTitle,
      description: ogDescription,
      images: [
        {
          url: ogImage,
          width: 1200,
          height: 630,
          alt,
        },
      ],
    },
    twitter: {
      card: 'summary_large_image',
      site: '@mrdemonwolf',
      creator: '@mrdemonwolf',
      title: ogTitle,
      description: ogDescription,
      images: [ogImage],
    },
  };
}
