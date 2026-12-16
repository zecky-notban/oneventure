# NaViganTour (oneVenture) UI Architecture

How the app's UI layer is organised after the design-system modernization.
Read this before adding a screen or changing shared styling.

## Theme

- `lib/core/theme/app_colors.dart` — **the palette**. A `ThemeExtension`
  with two const editions, `AppColors.light()` (rose paper) and
  `AppColors.dark()` (plum night). Resolve it with `context.appColors`.
  Never hardcode a `Color(0x…)`: add the token to both constructors instead.
- `lib/core/theme/app_type.dart` — type scale. `AppType` holds font
  families only; resolve styles with `context.text.body`, `context.text.caption`,
  `context.text.captionMuted`, … so text colours follow the theme.
- `lib/core/theme/app_spacing.dart` — spacing, radii, and motion tokens
  (`AppSpacing`, `AppRadius`, `AppDuration`, `kMinTouchTarget`).
- `lib/core/theme/app_theme.dart` — builds both `ThemeData`s from the same
  recipe (`buildLightTheme()` / `buildDarkTheme()`), so component styling
  stays in one place.
- `lib/core/theme/theme_controller.dart` — `ThemeMode` state
  (system/light/dark), persisted with `shared_preferences` under the key
  `oneventure.theme_mode`. `main.dart` awaits `restore()` before the first
  frame and rebuilds `MaterialApp` when the controller notifies.

## Responsiveness

- `lib/core/responsive.dart` — breakpoints (compact < 600 px, medium
  600–1023 px, expanded ≥ 1024 px), the `context.windowSize` /
  `context.isCompact` accessors, `ResponsiveBuilder`, content-width tokens
  (`ContentWidth.reading/form/editor/workspace/wide`), `ContentClamp`, and
  `centeredGutter`. Layout is decided by window width only — never by
  platform detection.
- `lib/core/widgets/adaptive_shell.dart` — the one navigation shell all four
  roles share: floating bottom bar on phones, `NavigationRail` on tablets,
  labelled sidebar (with the app-bar actions moved into it) on desktop.
- `AppWindowFrame` in `main.dart` no longer caps width; it only paints the
  theme canvas behind pushed routes. Screens clamp themselves with
  `ContentClamp` where a reading column is wanted.

## Shared widgets

`lib/core/widgets/` holds the component library (`AppButton`, `AppCard`,
`AppTextField`, `AppSearchField`, `AppDropdown`, `AppBadge`, `AppSegmented`,
`AppEmptyState`, `AppInfoNote`, `AppThemeSelector`, …). All of them read the
palette through `context.appColors`, so dark mode is automatic. Reuse them
before writing a new control.

## Maps

- `lib/core/map/map_style.dart` — cartography colours live in `MapPalette`
  with light and dark editions; geometry/zoom rules stay in `MapStyle`.
- `MapPainter` takes a palette; `SmartMap` and `MapPanel` pick it from the
  ambient `Theme.brightness`. The MapLibre style asset
  (`assets/map/style/oneventure_light.json`) is a fixed light style — pins,
  labels, and app chrome around it are theme-aware, but the tile art itself
  does not switch with the theme.

## Platform support

Android, iOS, and Flutter Web are configured. Windows/Linux/macOS desktop
folders are intentionally absent: `maplibre_gl 0.27.1` ships only Android,
iOS, and Web implementations, so a desktop build would compile and then
crash on every map surface. When the map stack gains desktop support, run
`flutter create --platforms=windows,linux,macos .` inside `frontend/` — the
responsive layouts (sidebar navigation, split map workspaces) are already
width-driven and will work on a desktop window as-is.

## Testing

- `test/app_theme_contrast_test.dart` — WCAG contrast floors for both
  palette editions. If you add a palette token, extend the checks.
- `test/theme_switching_test.dart` — controller + selector behaviour.
- `test/dark_mode_smoke_test.dart` — renders key screens and the shell
  across the breakpoint matrix (phone portrait/landscape, tablet, narrow and
  large desktop) in dark mode, asserting no layout exceptions.
