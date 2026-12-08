# Asset Manifest

Tracks every visual asset from TRD Section 8.1 and its status. Raster artwork isn't available yet,
so each spot currently renders an on-brand SwiftUI fallback (gradients built from the color sets
below, or SF Symbols in `ContentUnavailableView`). Swapping in final art means adding the image set
to `Assets.xcassets` and changing the matching `ImageAsset` case in `Theme/Colors.swift` — no view
code changes.

| Asset | Intended final art | Dimensions | Catalog name | Status | Current fallback |
|---|---|---|---|---|---|
| App Icon | Hourglass merging into an upward line chart, indigo → teal | 1024×1024 (+ Dark, Tinted) | `AppIcon` | final | — |
| Launch screen | Brand background color + centered logo | — | `LaunchBackground`, `LaunchLogo` | placeholder | `LaunchBackground` color only |
| Onboarding 1 | Clock face rewinding over a rising chart ("what if I had invested?") | 1170×1000 | `onboarding-step-1` | placeholder | Gradient + `clock.arrow.circlepath` |
| Onboarding 2 | Target / horizon line ahead of the chart ("what if it hits $X?") | 1170×1000 | `onboarding-step-2` | placeholder | Gradient + `target` |
| Onboarding 3 | Phone with a lock — data stays on device | 1170×1000 | `onboarding-step-3` | placeholder | Gradient + `lock.iphone` |
| Home hero background | Subtle split timelines, low contrast | 1170×2532 | `backgrounds/home-hero` | placeholder | `BrandIndigo` → `BrandTeal` gradient |
| Retrospective accent | Rewinding timeline motif | 1170×800 | `backgrounds/retrospective-bg` | placeholder | Gradient |
| Prospective accent | Forward-looking horizon motif | 1170×800 | `backgrounds/prospective-bg` | placeholder | Gradient |
| History empty state | Empty hourglass | 800×800 | `empty-states/history-empty` | placeholder | `ContentUnavailableView` + `clock.badge.questionmark` |
| Watchlist empty state | Empty star constellation | 800×800 | `empty-states/watchlist-empty` | placeholder | `ContentUnavailableView` + `star` |

## Color sets (final)

`BrandIndigo`, `BrandTeal` (app accent), `AccentGold` (gains), `LossCoral` (losses),
`BackgroundPrimary`, `TextPrimary`, `LaunchBackground` — each with Any / Dark appearances.
