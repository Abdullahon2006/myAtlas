import React from "react";
import {
  AbsoluteFill,
  Easing,
  interpolate,
  spring,
  useCurrentFrame,
  useVideoConfig,
} from "remotion";
import { loadFont as loadSerif } from "@remotion/google-fonts/Newsreader";
import { loadFont as loadSans } from "@remotion/google-fonts/Inter";
import { loadFont as loadMono } from "@remotion/google-fonts/JetBrainsMono";
import { IPhoneFrame, ScreenLayer, TouchIndicator } from "./IPhoneFrame";
import { MaskedLine } from "./MaskedText";
import { PALETTE } from "./palette";
import { TopoBackground } from "./TopoBackground";

const { fontFamily: serifFont } = loadSerif("normal", {
  weights: ["500", "600", "700"],
  subsets: ["latin"],
});
const { fontFamily: sansFont } = loadSans("normal", {
  weights: ["400", "500", "600"],
  subsets: ["latin"],
});
const { fontFamily: monoFont } = loadMono("normal", {
  weights: ["500", "600"],
  subsets: ["latin"],
});

const clamp = {
  extrapolateLeft: "clamp" as const,
  extrapolateRight: "clamp" as const,
};

const expoOut = Easing.bezier(0.16, 1, 0.3, 1);

/**
 * Single-stage, 20.5s (615 frames @ 30fps) promotional film for myatlas.
 * Real iOS navigation choreography — zero cheap opacity crossfades:
 *   0   - 96  (0.0 - 3.2s): Hook — Atlas map (01-atlas-light)
 *   96  - 198 (3.2 - 6.6s): Tap Explore -> sheet rises (02-explore-light) -> pin preview card (03-preview-light)
 *   198 - 306 (6.6 - 10.2s): Tap View details -> native iOS horizontal push (04-place-light)
 *   306 - 402 (10.2 - 13.4s): Tap Offline tab -> crisp tab glide (06-offline-light)
 *   402 - 516 (13.4 - 17.2s): Tap History tab -> single glide to center -> unified circular Light-to-Dark eclipse
 *                             across stage + phone + dark-mode triptych fan-out (05->09 + 07 & 08 wings)
 *   516 - 615 (17.2 - 20.5s): Triptych retracts cleanly -> masked reveal of myatlas + AI agent llms.txt prompt card
 */
export const MyAtlasLaunch: React.FC = () => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();

  // Unified circular Dark Mode eclipse expanding smoothly from the centered phone (frames 430..466)
  const eclipseT = interpolate(frame, [430, 466], [0, 1], {
    ...clamp,
    easing: Easing.bezier(0.32, 0, 0.16, 1),
  });
  const stageEclipseRadius = eclipseT * 136; // 0% -> 136% covers full 1920x1080 diagonal cleanly
  const phoneEclipseRadius = interpolate(frame, [430, 456], [0, 120], {
    ...clamp,
    easing: Easing.bezier(0.32, 0, 0.16, 1),
  });
  const isDarkStage = eclipseT > 0.35 ? 1 : 0;

  // Stage intro + single deliberate center-stage glide for Beat 5
  const introRise = spring({
    frame,
    fps,
    config: { damping: 20, stiffness: 115, mass: 0.9 },
  });

  const phoneX = interpolate(frame, [404, 434], [360, 0], {
    ...clamp,
    easing: expoOut,
  });

  const beat5OffsetY = interpolate(frame, [404, 434], [0, 66], {
    ...clamp,
    easing: expoOut,
  });

  // Clean Beat 5 -> Beat 6 exit: phone glides smoothly upward/back as cards tuck in
  const exitT = interpolate(frame, [504, 530], [0, 1], {
    ...clamp,
    easing: Easing.bezier(0.45, 0, 0.85, 0.25),
  });
  const phoneY =
    interpolate(introRise, [0, 1], [100, 0]) + beat5OffsetY + exitT * 160;

  const phoneScale =
    interpolate(introRise, [0, 1], [0.95, 1.0]) *
    interpolate(frame, [404, 434], [1.0, 0.87], { ...clamp, easing: expoOut }) *
    (1 - exitT * 0.12);

  const mainPhoneOpacity =
    interpolate(frame, [0, 12], [0, 1], clamp) *
    interpolate(frame, [514, 530], [1, 0], clamp);

  // --- TACTILE KEYNOTE TAP INDICATORS (tell the viewer WHY each screen changes) ---
  const activeTouch: TouchIndicator | null = (() => {
    // 1. Tap "^ Explore" button (bottom-left of Atlas)
    if (frame >= 88 && frame <= 102) {
      return { xPercent: 15.5, yPercent: 86.6, progress: (frame - 88) / 14 };
    }
    // 2. Tap "View details >" on Moda Pier preview card
    if (frame >= 194 && frame <= 208) {
      return { xPercent: 79, yPercent: 79.2, progress: (frame - 194) / 14 };
    }
    // 3. Tap "Offline" tab in floating bottom tab bar
    if (frame >= 302 && frame <= 316) {
      return { xPercent: 71, yPercent: 93.4, progress: (frame - 302) / 14 };
    }
    // 4. Tap "History" tab in floating bottom tab bar
    if (frame >= 396 && frame <= 410) {
      return { xPercent: 50, yPercent: 93.4, progress: (frame - 396) / 14 };
    }
    return null;
  })();

  // --- REAL iOS NAVIGATION PHYSICS INSIDE THE IPHONE ---
  const heroScreens: ScreenLayer[] = [];

  if (frame < 228) {
    // Beat 1 -> Beat 2a -> Beat 2b -> Beat 3 push
    const pushToPlace = interpolate(frame, [202, 224], [0, 1], {
      ...clamp,
      easing: expoOut,
    });

    // Base Atlas map stays rock-solid underneath until 03-preview-light switches to full-screen at frame 174
    if (frame < 176) {
      heroScreens.push({
        src: "screenshots/01-atlas-light.png",
      });
    }

    // Beat 2a: ONLY the white Explore drawer rises cleanly over the Atlas map and retracts completely by frame 158
    if (frame >= 96 && frame < 159) {
      const sheetRise = spring({
        frame: frame - 96,
        fps,
        config: { damping: 22, stiffness: 175, mass: 0.8 },
      });
      const sheetDrop = interpolate(frame, [144, 158], [0, 1], {
        ...clamp,
        easing: Easing.in(Easing.cubic),
      });
      const visibleRatio = Math.max(0, sheetRise * (1 - sheetDrop));
      if (visibleRatio > 0.01) {
        // Exact bounds of the Explore card in 02-explore-light.png (top 44.8%, sides 3.1%, bottom 10.6%)
        heroScreens.push({
          src: "screenshots/02-explore-light.png",
          clipPath: "inset(44.8% 3.1% 10.6% 3.1% round 26px)",
          slideYPercent: interpolate(visibleRatio, [0, 1], [48, 0], clamp),
          opacity: interpolate(visibleRatio, [0, 0.12], [0, 1], clamp),
        });
      }
    }

    // Beat 2b: Moda Pier preview card springs up cleanly AFTER Explore finishes retracting (zero card overlap)
    if (frame >= 159) {
      const cardPop = spring({
        frame: frame - 159,
        fps,
        config: { damping: 20, stiffness: 185, mass: 0.75 },
      });
      if (frame < 174) {
        // Exact bounds of the white Moda Pier preview card in 03-preview-light.png
        heroScreens.push({
          src: "screenshots/03-preview-light.png",
          clipPath: "inset(61.3% 3.1% 16.8% 3.1% round 22px)",
          slideYPercent: interpolate(cardPop, [0, 1], [16, 0], clamp),
          opacity: interpolate(cardPop, [0, 0.18], [0, 1], clamp),
        });
      } else {
        heroScreens.push({
          src: "screenshots/03-preview-light.png",
          slideXPercent: -28 * pushToPlace,
          dimAmount: 0.16 * pushToPlace,
        });
      }
    }

    // Beat 3: Authentic iOS NavigationStack horizontal push from right -> left
    if (frame >= 202) {
      heroScreens.push({
        src: "screenshots/04-place-light.png",
        slideXPercent: (1 - pushToPlace) * 100,
        edgeShadowOpacity: pushToPlace > 0.01 && pushToPlace < 0.99 ? 1 : 0,
      });
    }
  } else if (frame < 332) {
    // Beat 3 -> Beat 4: Crisp iOS tab transition (Place Detail -> Offline Vault)
    const tabSlide = interpolate(frame, [310, 328], [0, 1], {
      ...clamp,
      easing: expoOut,
    });

    if (tabSlide < 0.999) {
      heroScreens.push({
        src: "screenshots/04-place-light.png",
        slideXPercent: -100 * tabSlide,
        dimAmount: 0.08 * tabSlide,
      });
    }
    if (tabSlide > 0.001) {
      heroScreens.push({
        src: "screenshots/06-offline-light.png",
        slideXPercent: (1 - tabSlide) * 100,
        edgeShadowOpacity: tabSlide < 0.98 ? 0.65 : 0,
      });
    }
  } else if (frame < 424) {
    // Beat 4 -> Beat 5a: Crisp tab switch from Offline Vault -> History Light
    const toHistory = interpolate(frame, [404, 420], [0, 1], {
      ...clamp,
      easing: expoOut,
    });

    if (toHistory < 0.999) {
      heroScreens.push({
        src: "screenshots/06-offline-light.png",
        slideXPercent: 100 * toHistory, // History tab is to the LEFT of Offline tab!
        dimAmount: 0.08 * toHistory,
      });
    }
    if (toHistory > 0.001) {
      heroScreens.push({
        src: "screenshots/05-history-light.png",
        slideXPercent: -(1 - toHistory) * 100,
        edgeShadowOpacity: toHistory < 0.98 ? 0.65 : 0,
      });
    }
  } else {
    // Beat 5: History Light -> History Dark via unified circular radial eclipse
    if (phoneEclipseRadius < 120) {
      heroScreens.push({
        src: "screenshots/05-history-light.png",
      });
    }
    if (phoneEclipseRadius > 0.01) {
      heroScreens.push({
        src: "screenshots/09-history-dark.png",
        radialRevealPercent:
          phoneEclipseRadius >= 119 ? undefined : phoneEclipseRadius,
      });
    }
  }

  // --- FLANKING DARK-MODE PHONES: physically fan out from BEHIND the center phone ---
  const wingsIn = spring({
    frame: Math.max(0, frame - 448),
    fps,
    config: { damping: 20, stiffness: 120, mass: 0.95 },
  });
  // Tuck back smoothly toward center before disappearing on Beat 6 transition
  const wingsRetract = interpolate(frame, [498, 522], [0, 1], {
    ...clamp,
    easing: Easing.in(Easing.cubic),
  });
  const wingSpread =
    frame >= 448
      ? interpolate(wingsIn, [0, 1], [0, 442]) * (1 - wingsRetract * 0.55)
      : 0;
  const wingTilt =
    frame >= 448
      ? interpolate(wingsIn, [0, 1], [0, 5.5]) * (1 - wingsRetract * 0.6)
      : 0;
  const wingsOpacity =
    frame >= 448
      ? interpolate(frame, [448, 456], [0, 1], clamp) *
        interpolate(frame, [506, 522], [1, 0], clamp)
      : 0;

  // Beat 5 headline (changes color synchronously with the circular stage eclipse!)
  const b5HeadlineColor =
    eclipseT > 0.52 ? PALETTE.dark.ink : PALETTE.light.ink;

  // Beat 6 End Card masked reveal + subtle Copy button press pulse
  const endWordmarkIn = interpolate(frame, [526, 546], [108, 0], {
    ...clamp,
    easing: expoOut,
  });
  const endCardSpring = spring({
    frame: Math.max(0, frame - 532),
    fps,
    config: { damping: 22, stiffness: 135, mass: 0.85 },
  });
  const endVisible = frame >= 526;
  const endCardY = interpolate(endCardSpring, [0, 1], [38, 0]);
  const endCardOp = interpolate(frame, [532, 546], [0, 1], clamp);
  const endFooterOp = interpolate(frame, [542, 558], [0, 1], clamp);

  // Subtle highlight glow on the Copy pill once settled (frames 566..584)
  const copyPulse =
    frame >= 566 && frame <= 586
      ? Math.sin(((frame - 566) / 20) * Math.PI)
      : 0;

  const lightPillStyle: React.CSSProperties = {
    display: "inline-flex",
    alignItems: "center",
    gap: 10,
    padding: "12px 22px",
    borderRadius: 999,
    backgroundColor: PALETTE.light.pillBg,
    border: `1.5px solid ${PALETTE.light.hairline}`,
    fontFamily: sansFont,
    fontSize: 25,
    fontWeight: 500,
    color: PALETTE.light.inkMuted,
    letterSpacing: "-0.01em",
    width: "fit-content",
  };

  return (
    <AbsoluteFill>
      <TopoBackground eclipseRadiusPercent={stageEclipseRadius} />

      {/* LEFT EDITORIAL COLUMN (Beats 1–4): Masked line reveals, zero cheap fades */}
      {frame < 414 && (
        <div
          style={{
            position: "absolute",
            left: 120,
            top: 0,
            bottom: 0,
            width: 830,
            display: "flex",
            flexDirection: "column",
            justifyContent: "center",
          }}
        >
          {/* Beat 1: Hook */}
          {frame < 106 && (
            <div style={{ display: "flex", flexDirection: "column", gap: 24 }}>
              <MaskedLine
                frame={frame}
                enterStart={4}
                exitStart={84}
                style={{
                  fontFamily: serifFont,
                  fontSize: 120,
                  fontWeight: 600,
                  color: PALETTE.light.ink,
                  letterSpacing: "-0.03em",
                  lineHeight: 0.98,
                }}
              >
                myatlas
              </MaskedLine>

              <div style={{ display: "flex", flexDirection: "column", gap: 4 }}>
                <MaskedLine
                  frame={frame}
                  enterStart={4}
                  exitStart={84}
                  stagger={4}
                  style={{
                    fontFamily: sansFont,
                    fontSize: 54,
                    fontWeight: 500,
                    color: PALETTE.light.ink,
                    letterSpacing: "-0.025em",
                    lineHeight: 1.14,
                  }}
                >
                  Private, offline-first
                </MaskedLine>
                <MaskedLine
                  frame={frame}
                  enterStart={4}
                  exitStart={84}
                  stagger={7}
                  style={{
                    fontFamily: sansFont,
                    fontSize: 54,
                    fontWeight: 500,
                    color: PALETTE.light.ink,
                    letterSpacing: "-0.025em",
                    lineHeight: 1.14,
                  }}
                >
                  personal atlas
                </MaskedLine>
              </div>

              <MaskedLine frame={frame} enterStart={4} exitStart={84} stagger={10}>
                <div style={lightPillStyle}>
                  <span
                    style={{
                      width: 10,
                      height: 10,
                      borderRadius: 999,
                      backgroundColor: PALETTE.light.moss,
                      display: "inline-block",
                    }}
                  />
                  iOS 17+ · SwiftUI · No accounts
                </div>
              </MaskedLine>
            </div>
          )}

          {/* Beat 2: Explore offline regions */}
          {frame >= 98 && frame < 214 && (
            <div style={{ display: "flex", flexDirection: "column", gap: 26 }}>
              <div style={{ display: "flex", flexDirection: "column", gap: 2 }}>
                <MaskedLine
                  frame={frame}
                  enterStart={100}
                  exitStart={192}
                  style={{
                    fontFamily: serifFont,
                    fontSize: 92,
                    fontWeight: 600,
                    color: PALETTE.light.ink,
                    letterSpacing: "-0.028em",
                    lineHeight: 1.04,
                  }}
                >
                  Explore
                </MaskedLine>
                <MaskedLine
                  frame={frame}
                  enterStart={100}
                  exitStart={192}
                  stagger={4}
                  style={{
                    fontFamily: serifFont,
                    fontSize: 92,
                    fontWeight: 600,
                    color: PALETTE.light.ink,
                    letterSpacing: "-0.028em",
                    lineHeight: 1.04,
                  }}
                >
                  offline regions
                </MaskedLine>
              </div>

              <MaskedLine
                frame={frame}
                enterStart={100}
                exitStart={192}
                stagger={8}
              >
                <div style={lightPillStyle}>
                  <span
                    style={{
                      width: 10,
                      height: 10,
                      borderRadius: 999,
                      backgroundColor: PALETTE.light.clay,
                      display: "inline-block",
                    }}
                  />
                  39 regions · MapLibre · OpenFreeMap
                </div>
              </MaskedLine>
            </div>
          )}

          {/* Beat 3: Notes, photos, and voice */}
          {frame >= 204 && frame < 322 && (
            <div style={{ display: "flex", flexDirection: "column", gap: 26 }}>
              <div style={{ display: "flex", flexDirection: "column", gap: 2 }}>
                <MaskedLine
                  frame={frame}
                  enterStart={206}
                  exitStart={298}
                  style={{
                    fontFamily: serifFont,
                    fontSize: 92,
                    fontWeight: 600,
                    color: PALETTE.light.ink,
                    letterSpacing: "-0.028em",
                    lineHeight: 1.04,
                  }}
                >
                  Notes, photos,
                </MaskedLine>
                <MaskedLine
                  frame={frame}
                  enterStart={206}
                  exitStart={298}
                  stagger={4}
                  style={{
                    fontFamily: serifFont,
                    fontSize: 92,
                    fontWeight: 600,
                    color: PALETTE.light.ink,
                    letterSpacing: "-0.028em",
                    lineHeight: 1.04,
                  }}
                >
                  and voice
                </MaskedLine>
              </div>

              <MaskedLine
                frame={frame}
                enterStart={206}
                exitStart={298}
                stagger={8}
              >
                <div
                  style={{
                    ...lightPillStyle,
                    fontFamily: monoFont,
                    fontSize: 24,
                    color: PALETTE.light.ink,
                  }}
                >
                  <span
                    style={{
                      width: 10,
                      height: 10,
                      borderRadius: 999,
                      backgroundColor: PALETTE.light.moss,
                      display: "inline-block",
                    }}
                  />
                  40.9794° N, 29.0251° E
                </div>
              </MaskedLine>
            </div>
          )}

          {/* Beat 4: Offline vault */}
          {frame >= 310 && frame < 414 && (
            <div style={{ display: "flex", flexDirection: "column", gap: 26 }}>
              <div style={{ display: "flex", flexDirection: "column", gap: 2 }}>
                <MaskedLine
                  frame={frame}
                  enterStart={312}
                  exitStart={392}
                  style={{
                    fontFamily: serifFont,
                    fontSize: 92,
                    fontWeight: 600,
                    color: PALETTE.light.ink,
                    letterSpacing: "-0.028em",
                    lineHeight: 1.04,
                  }}
                >
                  Everything
                </MaskedLine>
                <MaskedLine
                  frame={frame}
                  enterStart={312}
                  exitStart={392}
                  stagger={4}
                  style={{
                    fontFamily: serifFont,
                    fontSize: 92,
                    fontWeight: 600,
                    color: PALETTE.light.ink,
                    letterSpacing: "-0.028em",
                    lineHeight: 1.04,
                  }}
                >
                  stays on device
                </MaskedLine>
              </div>

              <MaskedLine
                frame={frame}
                enterStart={312}
                exitStart={392}
                stagger={8}
              >
                <div style={lightPillStyle}>
                  <span
                    style={{
                      width: 10,
                      height: 10,
                      borderRadius: 999,
                      backgroundColor: PALETTE.light.moss,
                      display: "inline-block",
                    }}
                  />
                  No cloud sync · GPX & Markdown export
                </div>
              </MaskedLine>
            </div>
          )}

        </div>
      )}

      {/* BEAT 5 — Masked headline above centered Dark Mode triptych */}
      {frame >= 412 && frame <= 522 && (
        <div
          style={{
            position: "absolute",
            top: 56,
            left: 100,
            right: 100,
            display: "flex",
            justifyContent: "center",
          }}
        >
          <MaskedLine
            frame={frame}
            enterStart={416}
            exitStart={502}
            style={{
              fontFamily: serifFont,
              fontSize: 72,
              fontWeight: 600,
              color: b5HeadlineColor,
              letterSpacing: "-0.025em",
              lineHeight: 1.06,
              textAlign: "center",
            }}
          >
            Travel history, light & dark
          </MaskedLine>
        </div>
      )}

      {/* FLANKING PHONES IN BEAT 5: emerge cleanly from behind the center phone */}
      {wingsOpacity > 0.001 && (
        <>
          <div
            style={{
              position: "absolute",
              left: "50%",
              top: "50%",
              opacity: wingsOpacity,
              transform: `translate(-50%, -50%) translate(${-wingSpread}px, ${84 + exitT * 140}px) rotate(${-wingTilt}deg) scale(0.76)`,
            }}
          >
            <IPhoneFrame
              height={910}
              darkStage={1}
              screens={[{ src: "screenshots/07-atlas-dark.png" }]}
            />
          </div>
          <div
            style={{
              position: "absolute",
              left: "50%",
              top: "50%",
              opacity: wingsOpacity,
              transform: `translate(-50%, -50%) translate(${wingSpread}px, ${84 + exitT * 140}px) rotate(${wingTilt}deg) scale(0.76)`,
            }}
          >
            <IPhoneFrame
              height={910}
              darkStage={1}
              screens={[{ src: "screenshots/08-place-dark.png" }]}
            />
          </div>
        </>
      )}

      {/* PERSISTENT HERO IPHONE ON THE CONTINUOUS STAGE */}
      {mainPhoneOpacity > 0.001 && (
        <div
          style={{
            position: "absolute",
            left: "50%",
            top: "50%",
            opacity: mainPhoneOpacity,
            transform: `translate(-50%, -50%) translate(${phoneX}px, ${phoneY}px) scale(${phoneScale})`,
          }}
        >
          <IPhoneFrame
            height={910}
            darkStage={isDarkStage}
            screens={heroScreens}
            touch={activeTouch}
          />
        </div>
      )}

      {/* BEAT 6 — End Card (masked reveal of myatlas + AI agent llms.txt prompt card) */}
      {endVisible && (
        <AbsoluteFill
          style={{
            display: "flex",
            flexDirection: "column",
            alignItems: "center",
            justifyContent: "center",
            gap: 36,
          }}
        >
          <div style={{ overflow: "hidden", paddingBottom: 10 }}>
            <div
              style={{
                fontFamily: serifFont,
                fontSize: 124,
                fontWeight: 600,
                color: PALETTE.dark.ink,
                letterSpacing: "-0.03em",
                lineHeight: 0.96,
                transform: `translateY(${endWordmarkIn}%)`,
              }}
            >
              myatlas
            </div>
          </div>

          {/* Stylish AI agent prompt card with active tab + Copy pill */}
          <div
            style={{
              width: 1520,
              borderRadius: 24,
              backgroundColor: PALETTE.dark.surface,
              border: `1.5px solid ${PALETTE.dark.hairline}`,
              boxShadow:
                "0 28px 64px rgba(0, 0, 0, 0.48), 0 0 0 1px rgba(240, 237, 227, 0.06)",
              overflow: "hidden",
              opacity: endCardOp,
              transform: `translateY(${endCardY}px)`,
            }}
          >
            <div
              style={{
                display: "flex",
                alignItems: "center",
                justifyContent: "space-between",
                padding: "18px 28px",
                borderBottom: `1px solid ${PALETTE.dark.hairline}`,
                backgroundColor: "rgba(255, 255, 255, 0.025)",
              }}
            >
              <div
                style={{
                  display: "inline-flex",
                  alignItems: "center",
                  gap: 10,
                  padding: "9px 20px",
                  borderRadius: 999,
                  backgroundColor: "rgba(115, 199, 133, 0.14)",
                  border: "1px solid rgba(115, 199, 133, 0.35)",
                  fontFamily: sansFont,
                  fontSize: 22,
                  fontWeight: 600,
                  color: PALETTE.dark.ink,
                  letterSpacing: "-0.01em",
                }}
              >
                <span
                  style={{
                    width: 9,
                    height: 9,
                    borderRadius: 999,
                    backgroundColor: PALETTE.dark.moss,
                    display: "inline-block",
                  }}
                />
                AI agent
              </div>

              <div
                style={{
                  display: "inline-flex",
                  alignItems: "center",
                  gap: 9,
                  padding: "9px 18px",
                  borderRadius: 999,
                  backgroundColor:
                    copyPulse > 0.05
                      ? `rgba(115, 199, 133, ${0.12 + copyPulse * 0.16})`
                      : "rgba(240, 237, 227, 0.07)",
                  border: `1px solid ${
                    copyPulse > 0.05
                      ? "rgba(115, 199, 133, 0.55)"
                      : PALETTE.dark.hairline
                  }`,
                  fontFamily: sansFont,
                  fontSize: 21,
                  fontWeight: 500,
                  color:
                    copyPulse > 0.05 ? PALETTE.dark.ink : PALETTE.dark.inkMuted,
                  transform: `scale(${1 - copyPulse * 0.04})`,
                }}
              >
                <svg
                  width="18"
                  height="18"
                  viewBox="0 0 24 24"
                  fill="none"
                  stroke="currentColor"
                  strokeWidth="2"
                  strokeLinecap="round"
                  strokeLinejoin="round"
                >
                  <rect x="9" y="9" width="13" height="13" rx="2" ry="2" />
                  <path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1" />
                </svg>
                Copy
              </div>
            </div>

            <div
              style={{
                padding: "32px 36px 36px",
                fontFamily: monoFont,
                fontSize: 29,
                fontWeight: 500,
                lineHeight: 1.55,
                color: PALETTE.dark.ink,
                letterSpacing: "-0.015em",
                display: "flex",
                alignItems: "flex-start",
                gap: 16,
              }}
            >
              <span
                style={{
                  color: PALETTE.dark.clay,
                  fontWeight: 600,
                  flexShrink: 0,
                }}
              >
                &gt;
              </span>
              <div style={{ flex: 1 }}>
                <span>Read </span>
                <span style={{ color: PALETTE.dark.moss, whiteSpace: "nowrap" }}>
                  https://raw.githubusercontent.com/Abdullahon2006/myAtlas/main/llms.txt
                </span>
                <br />
                <span>and set up myatlas.</span>
              </div>
            </div>
          </div>

          <div
            style={{
              display: "flex",
              alignItems: "center",
              gap: 20,
              fontFamily: monoFont,
              fontSize: 30,
              fontWeight: 500,
              color: PALETTE.dark.inkMuted,
              opacity: endFooterOp,
            }}
          >
            <span>github.com/Abdullahon2006/myAtlas</span>
            <span style={{ color: PALETTE.dark.moss }}>·</span>
            <span style={{ color: PALETTE.dark.moss }}>AGPL-3.0</span>
          </div>
        </AbsoluteFill>
      )}
    </AbsoluteFill>
  );
};
