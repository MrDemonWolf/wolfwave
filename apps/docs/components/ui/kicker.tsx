import type { ComponentProps, ReactNode } from "react";
import { cn } from "@/lib/cn";

/** Small numbered square, used in kickers and step lists. */
export function KickerNumber({ className, ...props }: ComponentProps<"span">) {
  return (
    <span
      className={cn(
        "inline-flex h-6 min-w-6 items-center justify-center rounded-ds-md bg-brand-50 px-[0.4rem] tracking-normal text-brand-600",
        className,
      )}
      {...props}
    />
  );
}

/** Section tag above a heading, with an optional number: 01 · Your music, connected. */
export function Kicker({
  index,
  as: Tag = "span",
  children,
}: {
  index?: string;
  as?: "span" | "p";
  children: ReactNode;
}) {
  return (
    <Tag className="inline-flex items-center gap-[0.55rem] rounded-ds-md border border-hairline bg-elev/70 py-[0.32rem] pr-[0.85rem] pl-[0.4rem] font-kicker text-[0.72rem] font-semibold tracking-[0.12em] text-txt-2 uppercase">
      {index ? <KickerNumber>{index}</KickerNumber> : null}
      {children}
    </Tag>
  );
}
