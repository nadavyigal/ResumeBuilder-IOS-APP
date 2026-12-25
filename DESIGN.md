---
name: Resumely for iPhone
description: Dark navy canvas, soft glass cards, one violet to teal gradient for the main action.
colors:
  background: "#050814"
  surface: "#0D1224"
  glass-fill: "#FFFFFF0F"
  glass-stroke: "#FFFFFF14"
  violet: "#6C63FF"
  sky: "#4EA8FF"
  teal: "#40E0D0"
  cta-start: "#5A4FE0"
  cta-mid: "#2F6FD6"
  cta-end: "#0E7C86"
  text-primary: "#FFFFFF"
  text-secondary: "#FFFFFFB8"
  text-tertiary: "#FFFFFF80"
typography:
  numeric:
    fontFamily: "SF Pro Rounded"
    fontSize: "largeTitle"
    fontWeight: 700
  title:
    fontFamily: "SF Pro"
    fontSize: "title2"
    fontWeight: 600
  body:
    fontFamily: "SF Pro"
    fontSize: "body"
    fontWeight: 400
  caption:
    fontFamily: "SF Pro"
    fontSize: "caption"
    fontWeight: 400
rounded:
  sm: "8px"
  md: "12px"
  lg: "16px"
  glass: "24px"
spacing:
  xs: "4px"
  sm: "8px"
  md: "12px"
  lg: "16px"
  xl: "24px"
  xxl: "32px"
  xxxl: "48px"
components:
  button-primary:
    textColor: "{colors.text-primary}"
    rounded: "{rounded.md}"
    height: "52px"
  card-glass:
    backgroundColor: "{colors.glass-fill}"
    rounded: "{rounded.glass}"
---

# Design System: Resumely for iPhone

Last updated: 2026-12-25. Taken from `ResumeBuilder IOS APP/Core/DesignSystem/`. If this page and the code disagree, the code is right: fix this page in the same PR. The June export in `audit/design-export-2026-06-25/` is history; its text opacities are out of date.

## Overview

A dark, quiet canvas that keeps attention on one thing: the resume and what to fix. Near-black navy, soft glass cards, and one bright gradient saved for the main action. Dark only: never change `.preferredColorScheme(.dark)`.

## Colors

- **Navy** (`AppColors.backgroundTop`, `backgroundMid`): the screen and its cards.
- **Action gradient** (`AppGradients.cta`): the main button. White text on it passes 4.5:1. One button per screen; the selected tab also uses it.
- **Brand gradient** (`AppGradients.primary`, violet to sky to teal): rings and decoration. Do not put white text on it; the light end is too bright.
- **Sky** (`Theme.accent`): links, selected items, icons.
- **Text**: white, 72% white for help text, 50% white for small details. Nothing fainter for words.
- A low Match Score is information. Do not paint it as an error.

Use `AppColors`, `AppGradients` and `Theme`. No hex values in views.

## Typography

San Francisco, through the `Font.app...` styles in `AppTypography.swift`. They scale with Dynamic Type, so do not set fixed sizes. Rounded bold is for big numbers only.

## Elevation

Glass cards: thin material, a 6% white fill, an 8% white line and one soft shadow (`glassCard()`). One level deep: never glass on glass. An optional glow at the top of a screen comes from `resumelyBackground(glow:)`.

## Components

- **Main button** (`GradientButton`): full width, 52 pt, with a built-in loading state.
- **Cards** (the `glassCard()` modifier, `ResumeSectionCard`): 16 pt inner padding (`ResumeSectionCard` adds it; with `glassCard()` you add it), 24 pt between sections, 20 pt page margins.
- **Edits** (`BulletDiffRow`): before and after together, with Reject and Accept.
- **Score** (`ScoreRingView`, `ATSDial`): draw only the number. The screen adds what it means and that it is an estimate.
- **Tab bar** (`ResumlyTabBar`): floats over content. `MainTabViewV2` reserves `Theme.tabBarClearance`; do not add your own, except for a bar pinned to the bottom, as in `HomeTabView`.

## Do's and Don'ts

- **Do** use leading and trailing, never left and right, so Hebrew mirrors.
- **Do** check Hebrew, the largest text size and an iPhone SE size (`verify` skill).
- **Do** respect Reduce Motion for every animation.
- **Don't** type a price. Show Apple's `displayPrice`.
- **Don't** show a raw error or an empty screen.
- **Don't** copy a screen from the website or from another product.
