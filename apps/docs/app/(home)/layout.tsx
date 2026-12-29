import Link from "next/link";
import { HomeLayout } from "fumadocs-ui/layouts/home";
import { baseOptions } from "@/lib/layout.shared";
import { siteText } from "@/components/ui/styles";
import { cn } from "@/lib/cn";
import { repoUrl } from "@/lib/site";

/**
 * The commit this build came from. CI passes `NEXT_PUBLIC_COMMIT_SHA`; the bare
 * `GITHUB_SHA` is the fallback for any workflow that forgets to. Undefined
 * locally, where there is no deploy to point at.
 */
const commitSha = process.env.NEXT_PUBLIC_COMMIT_SHA ?? process.env.GITHUB_SHA;

/** Landing/download shell: Fumadocs home nav plus the shared footer (copyright, optional build commit link, site links). */
export default function Layout({ children }: LayoutProps<"/">) {
  const currentYear = new Date().getFullYear();
  return (
    <HomeLayout {...baseOptions()}>
      {children}
      <footer
        className={cn(siteText, "border-t border-hairline px-[10%] md:px-6")}
      >
        <div className="mx-auto max-w-6xl py-10 flex flex-col sm:flex-row items-center justify-between gap-4">
          <p className="text-sm text-txt-2">
            &copy; {currentYear} WolfWave by{" "}
            <a
              href="https://www.mrdemonwolf.com"
              target="_blank"
              rel="noopener noreferrer"
              className="text-txt-1 underline underline-offset-3"
            >
              MrDemonWolf, Inc.
            </a>
            {commitSha ? (
              <>
                {" · built from "}
                <a
                  href={`${repoUrl}/commit/${commitSha}`}
                  target="_blank"
                  rel="noopener noreferrer"
                  className="font-mono text-txt-1 underline underline-offset-3"
                >
                  {commitSha.slice(0, 7)}
                </a>
              </>
            ) : null}
          </p>
          <nav aria-label="Footer" className="flex flex-wrap justify-center items-center gap-6 text-sm text-txt-2">
            <a
              href="https://github.com/MrDemonWolf/WolfWave"
              target="_blank"
              rel="noopener noreferrer"
            >
              GitHub
            </a>
            <a
              href="https://mrdwolf.net/discord"
              target="_blank"
              rel="noopener noreferrer"
            >
              Discord
            </a>
            <Link href="/docs">
              Docs
            </Link>
            <Link href="/changelog">
              Changelog
            </Link>
            <Link href="/design-system">
              Design system
            </Link>
            <Link
              href="/docs/privacy-policy"
            >
              Privacy
            </Link>
          </nav>
        </div>
      </footer>
    </HomeLayout>
  );
}
