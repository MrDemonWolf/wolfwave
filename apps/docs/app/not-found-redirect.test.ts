import { expect, test } from "bun:test";
import { resolveMovedPath } from "./not-found-redirect";

test("old docs URLs resolve under the deployed base path", () => {
  expect(resolveMovedPath("/docs/usage/", "")).toBe("/docs/features/");
  expect(resolveMovedPath("/wolfwave/docs/usage/", "")).toBe("/docs/features/");
  expect(resolveMovedPath("/fork/docs/usage/", "/fork")).toBe("/fork/docs/features/");
  expect(resolveMovedPath("/wolfwave/docs/settings/", "/wolfwave")).toBeNull();
  expect(resolveMovedPath("/wolfwave-x/docs/usage/", "")).toBeNull();
});

test("legacy redirect targets stay on the current site", () => {
  expect(resolveMovedPath("/wolfwave/docs/settings/", "")).toBe("/docs/settings/");
  expect(resolveMovedPath("/wolfwave", "")).toBe("/");
  expect(resolveMovedPath("/wolfwave//docs/settings/", "")).toBeNull();
});
