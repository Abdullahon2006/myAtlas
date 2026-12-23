import React from "react";
import { Img, staticFile } from "remotion";

export interface ScreenLayer {
  src: string;
  opacity?: number;
  slideXPercent?: number; // -100..100 for iOS NavigationStack push / tab transitions
  slideYPercent?: number; // -100..100 for sheet rises
  clipInsetTopPercent?: number; // reveals bottom sheet over underlying map
  clipPath?: string; // custom CSS clip-path (e.g., exact inset around a card or sheet)
  radialRevealPercent?: number; // 0..150 circular eclipse reveal from center
  dimAmount?: number; // 0..0.35 subtle dimming when pushed underneath
  edgeShadowOpacity?: number; // 0..1 realistic left-edge shadow on pushing screen
}

export interface TouchIndicator {
  xPercent: number;
  yPercent: number;
  progress: number; // 0..1
}

interface IPhoneFrameProps {
  height: number;
  screens: ScreenLayer[];
  darkStage: number;
  touch?: TouchIndicator | null;
  style?: React.CSSProperties;
}

// Native screenshot dimensions: 804 x 1748 (aspect ~ 0.45995)
const SCREEN_ASPECT = 804 / 1748;

export const IPhoneFrame: React.FC<IPhoneFrameProps> = ({
  height,
  screens,
  darkStage,
  touch,
  style,
}) => {
  const bezel = Math.round(height * 0.0155);
  const screenHeight = height - bezel * 2;
  const screenWidth = Math.round(screenHeight * SCREEN_ASPECT);
  const frameWidth = screenWidth + bezel * 2;
  const outerRadius = Math.round(frameWidth * 0.148);
  const innerRadius = Math.max(8, outerRadius - bezel + 2);

  const shadow =
    darkStage > 0.5
      ? "0 38px 90px rgba(0, 0, 0, 0.65), 0 12px 30px rgba(0, 0, 0, 0.45), 0 0 0 1.5px rgba(240, 237, 227, 0.16)"
      : "0 34px 76px rgba(20, 31, 28, 0.20), 0 10px 24px rgba(20, 31, 28, 0.11), 0 0 0 1.5px rgba(20, 31, 28, 0.13)";

  return (
    <div
      style={{
        position: "relative",
        width: frameWidth,
        height,
        borderRadius: outerRadius,
        background:
          "linear-gradient(145deg, #2e3230 0%, #171a19 45%, #242826 100%)",
        padding: bezel,
        boxSizing: "border-box",
        boxShadow: shadow,
        ...style,
      }}
    >
      <div
        style={{
          position: "relative",
          width: screenWidth,
          height: screenHeight,
          borderRadius: innerRadius,
          overflow: "hidden",
          backgroundColor: "#0c0f0e",
          boxShadow: "inset 0 0 0 1px rgba(255,255,255,0.08)",
        }}
      >
        {screens.map((layer, idx) => {
          const opacity = layer.opacity ?? 1;
          if (opacity <= 0.001) return null;

          let clipPath: string | undefined = layer.clipPath;
          if (!clipPath && layer.radialRevealPercent !== undefined) {
            if (layer.radialRevealPercent <= 0.01) return null;
            clipPath = `circle(${layer.radialRevealPercent}% at 50% 50%)`;
          } else if (!clipPath && layer.clipInsetTopPercent !== undefined) {
            if (layer.clipInsetTopPercent >= 99.9) return null;
            clipPath = `inset(${Math.max(0, layer.clipInsetTopPercent)}% 0 0 0 round 26px 26px 0 0)`;
          }

          const tx = layer.slideXPercent ?? 0;
          const ty = layer.slideYPercent ?? 0;
          const transform =
            tx !== 0 || ty !== 0 ? `translate(${tx}%, ${ty}%)` : undefined;

          return (
            <div
              key={`${layer.src}-${idx}`}
              style={{
                position: "absolute",
                inset: 0,
                opacity,
                transform,
                clipPath,
                boxShadow:
                  layer.edgeShadowOpacity && layer.edgeShadowOpacity > 0.01
                    ? `-18px 0 38px rgba(0, 0, 0, ${0.28 * layer.edgeShadowOpacity})`
                    : undefined,
              }}
            >
              <Img
                src={staticFile(layer.src)}
                style={{
                  width: "100%",
                  height: "100%",
                  objectFit: "cover",
                  display: "block",
                }}
              />
              {layer.dimAmount && layer.dimAmount > 0.001 ? (
                <div
                  style={{
                    position: "absolute",
                    inset: 0,
                    backgroundColor: `rgba(12, 16, 14, ${layer.dimAmount})`,
                    pointerEvents: "none",
                  }}
                />
              ) : null}
            </div>
          );
        })}

        {/* Restrained keynote tap indicator */}
        {touch && touch.progress > 0 && touch.progress < 1 && (
          <div
            style={{
              position: "absolute",
              left: `${touch.xPercent}%`,
              top: `${touch.yPercent}%`,
              transform: "translate(-50%, -50%)",
              pointerEvents: "none",
              zIndex: 20,
            }}
          >
            {/* Expanding outer ring */}
            <div
              style={{
                width: 24 + touch.progress * 38,
                height: 24 + touch.progress * 38,
                borderRadius: 999,
                border: "2.5px solid rgba(171, 61, 33, 0.9)",
                backgroundColor: `rgba(171, 61, 33, ${0.24 * (1 - touch.progress)})`,
                opacity: Math.sin(touch.progress * Math.PI),
              }}
            />
            {/* Crisp tactile dot */}
            <div
              style={{
                position: "absolute",
                left: "50%",
                top: "50%",
                transform: "translate(-50%, -50%)",
                width: 14,
                height: 14,
                borderRadius: 999,
                backgroundColor: "rgba(171, 61, 33, 0.85)",
                boxShadow: "0 0 0 3px rgba(255, 254, 250, 0.85)",
                opacity:
                  touch.progress < 0.65
                    ? Math.min(1, touch.progress * 4)
                    : Math.max(0, (1 - touch.progress) / 0.35),
              }}
            />
          </div>
        )}

        {/* Dynamic Island positioned cleanly between iOS clock and status icons */}
        <div
          style={{
            position: "absolute",
            top: Math.round(screenHeight * 0.014),
            left: "50%",
            transform: "translateX(-50%)",
            width: Math.round(screenWidth * 0.285),
            height: Math.round(screenHeight * 0.029),
            borderRadius: 999,
            backgroundColor: "#0a0b0b",
            boxShadow: "0 1px 2px rgba(0,0,0,0.35)",
            zIndex: 30,
          }}
        />

        {/* Subtle glass sheen along top edge */}
        <div
          style={{
            position: "absolute",
            inset: 0,
            borderRadius: innerRadius,
            pointerEvents: "none",
            background:
              "linear-gradient(125deg, rgba(255,255,255,0.06) 0%, rgba(255,255,255,0) 32%)",
            zIndex: 31,
          }}
        />
      </div>
    </div>
  );
};
