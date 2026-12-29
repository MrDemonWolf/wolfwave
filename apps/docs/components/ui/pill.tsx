import type { ComponentProps } from "react";
import { cva, type VariantProps } from "class-variance-authority";
import { cn } from "@/lib/cn";

const pillVariants = cva(
  "inline-flex items-center gap-[0.4rem] rounded-ds-md px-[0.9rem] py-[0.4rem] text-[0.8rem] font-medium",
  {
    variants: {
      tone: {
        neutral: "bg-surface text-txt-2",
        /** For a pill on a surface-colored card. */
        page: "bg-page text-txt-2",
        brand: "bg-brand-50 text-brand-600",
      },
    },
    defaultVariants: { tone: "neutral" },
  },
);

/** Small static label. */
export function Pill({ tone, className, ...props }: ComponentProps<"span"> & VariantProps<typeof pillVariants>) {
  return <span className={cn(pillVariants({ tone }), className)} {...props} />;
}
