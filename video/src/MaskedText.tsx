import React from "react";
import { Easing, interpolate } from "remotion";

const clamp = {
  extrapolateLeft: "clamp" as const,
  extrapolateRight: "clamp" as const,
};

const expoOut = Easing.bezier(0.16, 1, 0.3, 1);
const expoIn = Easing.bezier(0.7, 0, 0.84, 0);

interface MaskedLineProps {
  frame: number;
  enterStart: number;
  exitStart: number;
  enterDuration?: number;
  exitDuration?: number;
  stagger?: number;
  children: React.ReactNode;
  style?: React.CSSProperties;
}

/**
 * Editorial masked typography reveal: rises cleanly from a clipped baseline and
 * exits upward out of the mask (zero generic opacity crossfades).
 */
export const MaskedLine: React.FC<MaskedLineProps> = ({
  frame,
  enterStart,
  exitStart,
  enterDuration = 18,
  exitDuration = 13,
  stagger = 0,
  children,
  style,
}) => {
  const inStart = enterStart + stagger;
  const inEnd = inStart + enterDuration;
  const outStart = exitStart + Math.round(stagger * 0.6);
  const outEnd = outStart + exitDuration;

  if (frame < inStart || frame > outEnd) return null;

  const yPercent =
    frame < outStart
      ? interpolate(frame, [inStart, inEnd], [112, 0], {
          ...clamp,
          easing: expoOut,
        })
      : interpolate(frame, [outStart, outEnd], [0, -112], {
          ...clamp,
          easing: expoIn,
        });

  const opacity =
    frame < outStart
      ? interpolate(frame, [inStart, inStart + 6], [0, 1], clamp)
      : interpolate(frame, [outEnd - 5, outEnd], [1, 0], clamp);

  return (
    <div
      style={{
        overflow: "hidden",
        paddingBottom: 8,
        marginBottom: -8,
      }}
    >
      <div
        style={{
          transform: `translateY(${yPercent}%)`,
          opacity,
          ...style,
        }}
      >
        {children}
      </div>
    </div>
  );
};
