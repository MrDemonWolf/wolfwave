import Link from "next/link";
import type { ComponentProps } from "react";
import { cva, type VariantProps } from "class-variance-authority";
import { cn } from "@/lib/cn";

/** Button look. Use the components below; reach for this only on another element. */
export const buttonVariants = cva(
  "inline-flex items-center justify-center gap-2 rounded-ds-md font-medium tracking-[-0.01em] [transition:background-color_0.15s_ease,color_0.15s_ease,scale_0.1s_ease] active:scale-98",
  {
    variants: {
      variant: {
        // Dark keeps the vivid brand blue instead of the deeper fill; a black
        // label lifts it to AA (black on #0A84FF = 5.76:1).
        primary:
          "bg-brand-fill text-white hovered:bg-[color-mix(in_srgb,var(--brand-fill)_82%,#000)] dark:bg-brand-500 dark:text-black dark:hovered:bg-[color-mix(in_srgb,var(--ds-color-brand-500)_85%,#fff)]",
        secondary:
          "border border-[color-mix(in_srgb,var(--ds-color-brand-600)_50%,var(--ds-color-surface-hairline))] text-brand-600 hovered:underline hovered:underline-offset-3",
        ghost:
          "bg-surface text-txt-1 hovered:bg-[color-mix(in_srgb,var(--ds-color-surface-surface)_80%,var(--ds-color-brand-500))]",
      },
      size: {
        sm: "px-4 py-[0.55rem] text-[0.85rem]",
        md: "px-[1.4rem] py-[0.85rem] text-[0.95rem]",
        lg: "px-[1.6rem] py-[1.05rem] text-[1.02rem]",
      },
    },
    defaultVariants: { variant: "primary", size: "md" },
  },
);

type ButtonStyle = VariantProps<typeof buttonVariants>;

/** An internal route that looks like a button. */
export function ButtonLink({ variant, size, className, ...props }: ComponentProps<typeof Link> & ButtonStyle) {
  return <Link className={cn(buttonVariants({ variant, size }), className)} {...props} />;
}

/** A plain `<a>` (download, mailto, another site, same-page anchor) that looks like a button. */
export function ButtonAnchor({ variant, size, className, ...props }: ComponentProps<"a"> & ButtonStyle) {
  return <a className={cn(buttonVariants({ variant, size }), className)} {...props} />;
}

export function Button({ variant, size, className, ...props }: ComponentProps<"button"> & ButtonStyle) {
  return <button type="button" className={cn(buttonVariants({ variant, size }), className)} {...props} />;
}
