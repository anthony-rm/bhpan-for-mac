# Design system — bhpan app shell

`Sources/BHPanApp/DesignSystem.swift` is the single scale for the app's own
surfaces (theme components and the six views). `NativeControls.swift` stays the
shared house control layer: its glass/material/button branches and radii
(`nativeGlassCard(16)`, `nativeScrollCard(16)`, `nativeGlassBar(22)`) already
match these tokens.

## Scale

- **Radius** (`DesignRadius`): `row` 8 (selection highlight, sidebar rows),
  `inset` 12 (stat tiles, inline edit row), `card` 16 (every glass card and
  scroll card), `bar` 22.
- **Spacing** (`DesignSpacing`): 2 hairline (title/subtitle stack), 4 tight,
  6 compact, 8 base (row icon/label gap, button clusters), 12 medium (card
  header gap, table row padding), 16 wide (card padding, card stack gap), 24
  section (empty/loading states, onboarding rhythm), plus window chrome: 36
  top inset under the traffic lights, 20 edge and bottom.
- **Sizes** (`DesignSize`): 24 row icon column and row action hit frame, 36
  card header `IconTile` / `AppIconMark`, 40 dialog tile, 80 transfer progress
  bar, 6 status dot, 18 sidebar glyph column, 24 empty-state glyph, 13/15/17
  row glyphs.
- **Fonts** (`DesignFont`): 32 bold display (onboarding welcome), 24 semibold
  window title (onboarding steps), 21 semibold page header; everything else
  uses system text styles (`headline`, `callout`, `caption`).
- **Palette** (`DesignPalette`): `fill` = primary 5 % (inset tiles, pills,
  edit row), `hairline` = primary 8 % (1 pt strokes, tracks), `chip` = primary
  12 % (neutral chips, inactive progress), `brandTint` = brand 12 % (selected
  rows/number circles), `tint(_:)` = 12 % status-tint pills, `danger` = red,
  `disabled` = secondary 45 %. Brand colors stay in `AppTheme`; the backdrop
  glows are the only per-view values left in `Theme.swift`.

## Fixes applied

- Unified card corner radii 18/14 → 16, inline edit row and stat tiles 10 → 12,
  sidebar selection 9 → 8.
- Unified card header tiles (32/34/38) → 36, dialog header tiles (40/42) → 40;
  row icon columns (22/24) → 24 with divider indents derived from
  `rowIcon + spacing` (33/31/43/42/58 → 32/44/54).
- Snapped spacing to the scale: 1/2 → 2, 3/5 → 4/6, 7/9/10 → 6/8/12,
  14 → 12 or 16 by role, 18 → 16; table row padding 9 → 8 vertical; sidebar
  row padding 9/7 → 8/6; window chrome standardized to top 36 / edge 20 /
  bottom 20, onboarding column margin 24.
- Unified typography: welcome title 34 → 32, onboarding titles 26 → 24,
  page header 21 via a token; glyph sizes 13/15/17 via tokens.
- Collapsed transparency literals (0.035/0.045/0.05/0.06/0.08/0.10/0.12/0.14)
  into the five palette levels; dropped raw red opacity 0.85 and 0.4.
- Matched `SettingsView` minimum frame height (620) to the window minimum.

Verification: `./scripts/verify.sh` (106 tests, 6 suites) and
`BHPAN_HOME=<tmp> dist/BHPan.app/Contents/MacOS/BHPanApp --probe-ui` (every
screen evaluates; share form fits 440 pt windows at 415 pt ideal).
