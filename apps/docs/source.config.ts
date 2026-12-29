import { defineConfig } from 'fumadocs-mdx/config';
import { remarkStructureDefaultOptions } from 'fumadocs-core/mdx-plugins/remark-structure';
import { remarkReleasedChangelog } from './lib/remark-released-changelog';
import { rehypeIssueBlocks, rehypeMermaid, rehypeUiPaths } from './lib/rehype-docs';

// Global MDX options only. The docs collection and its frontmatter schema live in lib/source.ts.
export default defineConfig({
  mdxOptions: {
    remarkPlugins: [remarkReleasedChangelog],
    // Link cards otherwise appear as raw JSX and compete with the guide they link to.
    remarkStructureOptions: {
      filterElement: (node) => node.name !== 'Card' && remarkStructureDefaultOptions.filterElement(node),
    },
    // `defaults` is Fumadocs' [rehypeCode, rehypeToc]. Mermaid must run before
    // rehypeCode, or the fence turns into a highlighted code block first.
    rehypePlugins: (defaults) => [rehypeMermaid, ...defaults, rehypeUiPaths, rehypeIssueBlocks],
  },
});
