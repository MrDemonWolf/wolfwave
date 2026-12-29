"use client";

import { Check, Copy } from "lucide-react";
import { useState } from "react";
import { Button } from "@/components/ui/button";

/** Ghost button that copies `value` to the clipboard and shows "Copied" for 1.6 s. `label` is also used in the aria-label. */
export function CopyButton({ value, label = "Copy" }: { value: string; label?: string }) {
  const [copied, setCopied] = useState(false);

  async function onCopy() {
    try {
      await navigator.clipboard.writeText(value);
      setCopied(true);
      setTimeout(() => setCopied(false), 1600);
    } catch {
      // clipboard blocked, no-op
    }
  }

  return (
    <Button
      variant="ghost"
      size="sm"
      onClick={onCopy}
      aria-label={copied ? "Copied to clipboard" : `Copy ${label} to clipboard`}
    >
      {copied ? <Check className="w-3.5 h-3.5" aria-hidden /> : <Copy className="w-3.5 h-3.5" aria-hidden />}
      {copied ? "Copied" : label}
    </Button>
  );
}
