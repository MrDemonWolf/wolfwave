import type { ComponentProps } from "react";
import { cn } from "@/lib/cn";

/** Flat raised surface: hairline border, no drop shadow. Tighter padding on phones, where the gutters already take 20%. */
export function Card({ className, ...props }: ComponentProps<"div">) {
  return (
    <div
      className={cn("squircle rounded-ds-2xl border border-hairline bg-surface p-5 shadow-edge md:p-8", className)}
      {...props}
    />
  );
}
