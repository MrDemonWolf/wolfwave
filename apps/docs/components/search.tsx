'use client';
import {
  SearchDialog,
  SearchDialogClose,
  SearchDialogContent,
  SearchDialogHeader,
  SearchDialogIcon,
  SearchDialogInput,
  SearchDialogList,
  SearchDialogOverlay,
  type SharedProps,
} from 'fumadocs-ui/components/dialog/search';
import { useStaticSearch } from 'fumadocs-core/search/client/orama-static';
import { guideFirst } from '@/lib/docs-nav';
import { useI18n } from 'fumadocs-ui/contexts/i18n';
import { basePath } from '@/lib/site';

/**
 * Static (client-side) search dialog backed by the index served from
 * `app/api/search/route.ts`. It searches every docs page.
 */
export default function DefaultSearchDialog(props: SharedProps) {
  const { locale } = useI18n();
  const state = useStaticSearch({ from: `${basePath}/api/search`, locale });
  const { data } = state;

  return (
    <SearchDialog {...props} {...state}>
      <SearchDialogOverlay />
      <SearchDialogContent>
        <SearchDialogHeader>
          <SearchDialogIcon />
          <SearchDialogInput />
          <SearchDialogClose />
        </SearchDialogHeader>
        <SearchDialogList items={data ? guideFirst(data.items, data.query) : null} />
      </SearchDialogContent>
    </SearchDialog>
  );
}
