import { Card } from "@/components/ui/card";
import { cn } from "@/lib/cn";
import { Check, Minus, X as XIcon } from "lucide-react";

/**
 * Responsive WolfWave-vs-the-rest comparison.
 *
 * Desktop (>= md): a real table.
 * Mobile / tablet (< md): the table would force a horizontal scroll, which
 * reads badly on a phone, so the same data renders as one stacked card per
 * feature with the three columns as labeled rows. WolfWave's row is
 * emphasized so the takeaway survives the smaller layout.
 */

type CellState = "yes" | "no" | "partial";

// Columns are categories of tools, not named products. page.tsx carries the
// footnote that says so; keep the two in step.
const COLUMNS = ["WolfWave", "Browser-source widgets", "Spotify-first bots"] as const;

interface Row {
  feature: string;
  ww: CellState;
  browser: CellState;
  spotify: CellState;
}

const ROWS: Row[] = [
  { feature: "Apple Music support", ww: "yes", browser: "partial", spotify: "no" },
  { feature: "Native macOS app", ww: "yes", browser: "no", spotify: "no" },
  { feature: "Free, no paywall", ww: "yes", browser: "partial", spotify: "partial" },
  { feature: "Chat song requests", ww: "yes", browser: "no", spotify: "yes" },
  { feature: "Requests with channel points + Bits", ww: "yes", browser: "no", spotify: "partial" },
  { feature: "Stream overlay included", ww: "yes", browser: "yes", spotify: "no" },
  { feature: "Discord Rich Presence", ww: "yes", browser: "no", spotify: "no" },
  // Manual install until the Elgato Marketplace listing lands; drop the
  // qualifier then.
  { feature: "Stream Deck plugin (manual install)", ww: "yes", browser: "no", spotify: "no" },
  { feature: "Open source", ww: "yes", browser: "partial", spotify: "no" },
];

function stateLabel(state: CellState): string {
  return state === "yes" ? "Yes" : state === "no" ? "No" : "Partial";
}

function CompareIcon({ state }: { state: CellState }) {
  const tone =
    state === "yes"
      ? "bg-brand-50 text-brand-600"
      : state === "partial"
        ? "bg-[#E0930C]/16 text-warn-ink"
        : "bg-surface text-txt-2";
  const Icon = state === "yes" ? Check : state === "partial" ? Minus : XIcon;
  return (
    <span
      className={cn("inline-flex h-7 w-7 items-center justify-center rounded-full", tone)}
      aria-label={stateLabel(state)}
    >
      <Icon className="w-3.5 h-3.5" aria-hidden="true" />
    </span>
  );
}

export function ComparisonTable() {
  return (
    <>
      {/* Desktop / large tablet: real table */}
      <div className="mt-12 hidden md:block">
        <Card>
          <table className="w-full text-sm">
            <thead>
              <tr className="border-b border-hairline">
                <th
                  className="text-left py-4 pr-4 text-txt-2 font-medium"
                  scope="col"
                >
                  Feature
                </th>
                <th
                  className="text-center py-4 px-3 text-brand-600 font-semibold"
                  scope="col"
                >
                  WolfWave
                </th>
                <th
                  className="text-center py-4 px-3 text-txt-2 font-medium"
                  scope="col"
                >
                  {COLUMNS[1]}
                </th>
                <th
                  className="text-center py-4 pl-3 text-txt-2 font-medium"
                  scope="col"
                >
                  {COLUMNS[2]}
                </th>
              </tr>
            </thead>
            <tbody>
              {ROWS.map((row, i) => (
                <tr
                  key={row.feature}
                  className={i < ROWS.length - 1 ? "border-b border-hairline" : undefined}
                >
                  <td className="py-4 pr-4 text-txt-1">{row.feature}</td>
                  <td className="py-4 px-3">
                    <div className="flex justify-center">
                      <CompareIcon state={row.ww} />
                    </div>
                  </td>
                  <td className="py-4 px-3">
                    <div className="flex justify-center">
                      <CompareIcon state={row.browser} />
                    </div>
                  </td>
                  <td className="py-4 pl-3">
                    <div className="flex justify-center">
                      <CompareIcon state={row.spotify} />
                    </div>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </Card>
      </div>

      {/* Mobile / small tablet: stacked cards, no horizontal scroll */}
      <div className="mt-10 grid gap-3 sm:grid-cols-2 md:hidden">
        {ROWS.map((row) => (
          <Card key={row.feature} className="px-[1.1rem] py-4 md:px-[1.1rem] md:py-4">
            <p className="text-txt-1 font-semibold text-base mb-3">
              {row.feature}
            </p>
            <ul className="space-y-2">
              {COLUMNS.map((col, ci) => {
                const state = ci === 0 ? row.ww : ci === 1 ? row.browser : row.spotify;
                const isWW = ci === 0;
                return (
                  <li
                    key={col}
                    className="flex items-center justify-between gap-3"
                  >
                    <span
                      className={`text-sm ${isWW ? "text-brand-600 font-semibold" : "text-txt-2"}`}
                    >
                      {col}
                    </span>
                    <CompareIcon state={state} />
                  </li>
                );
              })}
            </ul>
          </Card>
        ))}
      </div>
    </>
  );
}
