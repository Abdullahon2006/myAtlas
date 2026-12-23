import { interpolateColors } from "remotion";

// Exact color tokens from myatlas/Design/Colors.swift ("Adaptive Cartographer's Field Journal")
export const PALETTE = {
  light: {
    canvas: "#F5F2E8",
    surface: "#FFFEFA",
    mist: "#D9E0D4",
    ink: "#141F1C",
    inkMuted: "#4E5B55",
    clay: "#AB3D21",
    moss: "#295733",
    amber: "#945905",
    hairline: "rgba(20, 31, 28, 0.11)",
    pillBg: "rgba(255, 254, 250, 0.85)",
    topoStroke: "rgba(41, 87, 51, 0.085)",
    topoAccent: "rgba(171, 61, 33, 0.07)",
  },
  dark: {
    canvas: "#121714",
    surface: "#1F2421",
    mist: "#29332E",
    ink: "#F0EDE3",
    inkMuted: "#A6B0A9",
    clay: "#F08A6B",
    moss: "#73C785",
    amber: "#F5BF42",
    hairline: "rgba(240, 237, 227, 0.13)",
    pillBg: "rgba(31, 36, 33, 0.90)",
    topoStroke: "rgba(115, 199, 133, 0.08)",
    topoAccent: "rgba(240, 138, 107, 0.07)",
  },
} as const;

export const getStageColors = (darkProgress: number) => ({
  canvas: interpolateColors(
    darkProgress,
    [0, 1],
    [PALETTE.light.canvas, PALETTE.dark.canvas],
  ),
  surface: interpolateColors(
    darkProgress,
    [0, 1],
    [PALETTE.light.surface, PALETTE.dark.surface],
  ),
  ink: interpolateColors(
    darkProgress,
    [0, 1],
    [PALETTE.light.ink, PALETTE.dark.ink],
  ),
  inkMuted: interpolateColors(
    darkProgress,
    [0, 1],
    [PALETTE.light.inkMuted, PALETTE.dark.inkMuted],
  ),
  clay: interpolateColors(
    darkProgress,
    [0, 1],
    [PALETTE.light.clay, PALETTE.dark.clay],
  ),
  moss: interpolateColors(
    darkProgress,
    [0, 1],
    [PALETTE.light.moss, PALETTE.dark.moss],
  ),
  hairline: interpolateColors(
    darkProgress,
    [0, 1],
    [PALETTE.light.hairline, PALETTE.dark.hairline],
  ),
  pillBg: interpolateColors(
    darkProgress,
    [0, 1],
    [PALETTE.light.pillBg, PALETTE.dark.pillBg],
  ),
  topoStroke: interpolateColors(
    darkProgress,
    [0, 1],
    [PALETTE.light.topoStroke, PALETTE.dark.topoStroke],
  ),
  topoAccent: interpolateColors(
    darkProgress,
    [0, 1],
    [PALETTE.light.topoAccent, PALETTE.dark.topoAccent],
  ),
});
