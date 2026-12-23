import React from "react";
import { AbsoluteFill, Easing, interpolate, useCurrentFrame } from "remotion";
import { PALETTE } from "./palette";

interface TopoBackgroundProps {
  eclipseRadiusPercent: number; // 0 = light archival paper, 0..135 = circular radial sweep to deep slate-forest dark
}

const clamp = {
  extrapolateLeft: "clamp" as const,
  extrapolateRight: "clamp" as const,
};
const smooth = Easing.bezier(0.22, 1, 0.36, 1);

const TopoLayer: React.FC<{
  mode: "light" | "dark";
  driftX: number;
  driftY: number;
}> = ({ mode, driftX, driftY }) => {
  const colors = PALETTE[mode];

  return (
    <AbsoluteFill
      style={{
        backgroundColor: colors.canvas,
        overflow: "hidden",
      }}
    >
      <svg
        width="2120"
        height="1220"
        viewBox="0 0 2120 1220"
        fill="none"
        style={{
          position: "absolute",
          left: -100,
          top: -70,
          transform: `translate(${driftX}px, ${driftY}px)`,
        }}
      >
        <g stroke={colors.topoStroke} strokeWidth="2" fill="none">
          <path d="M-80 210 C 240 120, 480 340, 820 260 C 1160 180, 1480 60, 2180 220" />
          <path d="M-80 285 C 260 195, 510 410, 850 325 C 1190 240, 1510 140, 2180 300" />
          <path d="M-80 365 C 290 280, 540 480, 880 395 C 1220 310, 1540 220, 2180 385" />
          <path d="M-80 860 C 320 760, 640 980, 1020 880 C 1380 785, 1680 680, 2180 840" />
          <path d="M-80 945 C 340 845, 670 1055, 1050 955 C 1420 860, 1720 760, 2180 925" />
          <path d="M-80 1030 C 370 930, 700 1130, 1090 1030 C 1450 935, 1750 850, 2180 1015" />
          <ellipse
            cx="320"
            cy="720"
            rx="260"
            ry="150"
            transform="rotate(-12 320 720)"
          />
          <ellipse
            cx="320"
            cy="720"
            rx="190"
            ry="105"
            transform="rotate(-12 320 720)"
          />
          <ellipse
            cx="320"
            cy="720"
            rx="115"
            ry="62"
            transform="rotate(-12 320 720)"
          />
          <ellipse
            cx="1640"
            cy="360"
            rx="290"
            ry="165"
            transform="rotate(14 1640 360)"
          />
          <ellipse
            cx="1640"
            cy="360"
            rx="215"
            ry="118"
            transform="rotate(14 1640 360)"
          />
          <ellipse
            cx="1640"
            cy="360"
            rx="135"
            ry="72"
            transform="rotate(14 1640 360)"
          />
        </g>
        <g stroke={colors.topoAccent} strokeWidth="1.5" strokeDasharray="6 10">
          <line x1="280" y1="0" x2="280" y2="1220" />
          <line x1="960" y1="0" x2="960" y2="1220" />
          <line x1="1640" y1="0" x2="1640" y2="1220" />
          <line x1="0" y1="540" x2="2120" y2="540" />
        </g>
      </svg>

      <AbsoluteFill
        style={{
          background:
            mode === "dark"
              ? "radial-gradient(circle at 50% 48%, rgba(115,199,133,0.055) 0%, rgba(18,23,20,0) 60%, rgba(7,10,8,0.45) 100%)"
              : "radial-gradient(circle at 50% 48%, rgba(255,254,250,0.35) 0%, rgba(245,242,232,0) 62%, rgba(20,31,28,0.06) 100%)",
        }}
      />
    </AbsoluteFill>
  );
};

export const TopoBackground: React.FC<TopoBackgroundProps> = ({
  eclipseRadiusPercent,
}) => {
  const frame = useCurrentFrame();

  const driftX = interpolate(frame, [402, 438], [0, -48], {
    ...clamp,
    easing: smooth,
  });
  const driftY = interpolate(frame, [402, 438], [0, -18], {
    ...clamp,
    easing: smooth,
  });

  return (
    <AbsoluteFill>
      {/* Light archival paper base */}
      {eclipseRadiusPercent < 134 && (
        <TopoLayer mode="light" driftX={driftX} driftY={driftY} />
      )}

      {/* Dark slate-forest layer revealed by one continuous circular eclipse expanding from the centered iPhone */}
      {eclipseRadiusPercent > 0.01 && (
        <AbsoluteFill
          style={{
            clipPath:
              eclipseRadiusPercent >= 134
                ? undefined
                : `circle(${eclipseRadiusPercent}% at 50% 56%)`,
          }}
        >
          <TopoLayer mode="dark" driftX={driftX} driftY={driftY} />
        </AbsoluteFill>
      )}
    </AbsoluteFill>
  );
};
