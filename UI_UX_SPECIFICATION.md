# UI / UX SPECIFICATION

Implemented in `lib/design/`. The visual language follows the supplied brand sheets: a geometric
shield with a nest cradle and keyhole, deep navy surfaces, a teal accent, and a calm, high-contrast
interface that never decorates a secret.

## 1. Brand mark

`lib/design/brand/passnest_logo.dart` draws the mark with `CustomPainter`, so it scales without
assets and can be tinted per theme.

- Shield: rounded-down pentagon outline, 1.6 px stroke.
- Nest cradle: three nested arcs crossing the lower third.
- Keyhole: filled circle plus tapered stem inside the shield.
- Variants: full lockup, horizontal lockup, compact (mark only), monochrome, and a
  `PassnestLogo.symbolOnly` flag for tight corners.
- Clear space: at least 25 % of the mark's width on all sides.

## 2. Colour tokens

| Token | Light | Dark |
| --- | --- | --- |
| background | `#F6F8FA` | `#0B1117` |
| surface | `#FFFFFF` | `#131C26` |
| elevated | `#EDF2F7` | `#1B2735` |
| primary | `#0F1E2E` | `#E2E8F0` |
| secondary | `#1E3A52` | `#60A5FA` |
| accent | `#0E8A7E` | `#26A69A` |
| text primary | `#101820` | `#F1F5F9` |
| text secondary | `#475569` | `#94A3B8` |
| text tertiary | `#64748B` | `#64748B` |
| border | `#DCE4EC` | `#263445` |
| success | `#15803D` | `#34D399` |
| warning | `#B45309` | `#FBBF24` |
| error | `#B91C1C` | `#F87171` |
| info | `#1D4ED8` | `#38BDF8` |

Status colours always appear with an icon and a word, never alone.

## 3. Type

- **Inter** for all interface text: display 32, title 24, section 18, body 14, caption 12.
- **JetBrains Mono** for passwords, passphrases, license keys, recovery codes and IDs, with
  `letterSpacing: 0.4` and tabular figures where available.
- Minimum body size 12; nothing below 11 anywhere.

## 4. Spacing, radius, borders, elevation

- 4 px grid: 4, 8, 12, 16, 24, 32, 48.
- Radii: 4 (inputs, chips), 8 (buttons, list rows), 12 (cards), 16 (dialogs, panels).
- Borders: exactly 1 px, `border` token, on every card and input.
- Elevation is expressed by surface tint and border, not heavy shadow. One soft shadow is allowed
  for dialogs and the mobile nav bar.

## 5. Layout

| Breakpoint | Width | Shell |
| --- | --- | --- |
| compact | < 760 | Single column, bottom navigation (5 destinations), full-screen detail pages |
| medium | 760–1119 | Collapsed rail, single content column |
| expanded | ≥ 1120 | 264 px sidebar, list pane (360 px), detail pane |

Window sizes: 1180×780 default, 900×640 minimum, 1400×900 preferred.

## 6. Components (`lib/design/components/`)

| Component | Notes |
| --- | --- |
| `PnButton` | filled, tonal, outline, ghost, danger; sizes; loading state; icon support |
| `PnIconButton` | 40 px target, tooltip required, semantic label |
| `PnCard` | surface, elevated and flat variants, optional tap |
| `PnTextField` | label, hint, helper, error, mono/obscure, prefix/suffix, max lines |
| `PnSearchField` | search icon, clear action, quiet styling |
| `PnSensitiveValue` | value or bullet mask, reveal, copy, optional regenerate |
| `PnStrengthMeter` | four segments plus label and hint |
| `PnBadge`/`PnChip` | neutral, accent, success, warning, error |
| `PnSegmentedControl` | generic over any value type |
| `PnSelectRow` | settings row with an inline dropdown |
| `PnToggleRow` | settings row with a switch and description |
| `PnCheckRow` | checkbox row with description |
| `PnNotice` | info/success/warning/error banner with icon |
| `PnEmptyState` | icon, title, message, optional action |
| `PnStatTile`, `PnInfoRow`, `PnSectionHeader`, `PnPageHeader`, `PnDivider` | page furniture |
| Dialogs | confirm, destructive confirm, prompt, generated-password sheet |
| Toasts | success/info/error snackbars, never containing secrets |

## 7. Screen inventory

1. Welcome — brand lockup, three principles, "Create vault", "Restore backup".
2. Create master passphrase — single field with strength, confirm, acknowledgement checkbox.
3. Unlock — mark, passphrase field, biometric button when enrolled, recovery help sheet.
4. Shell — sidebar/navigation, content area, search entry, lock action.
5. Dashboard — counts per type, favorites, recently modified, category overview, duplicate warning.
6. All items / Favorites / Secure notes — list with search, type filter, sort, empty states.
7. Record detail — header, meta, fields with masked secrets, copy/reveal, edit/delete/favorite.
8. Record form — type-specific template, tags, category, custom fields, inline password generator.
9. Categories — grid of categories with counts, create/rename/delete.
10. Generator — password and passphrase modes, options, strength, copy, batch alternatives.
11. Backup & restore — export with passphrase + confirmation, import and verify.
12. Restore flow — backup summary, new master passphrase, destructive confirmation when replacing.
13. Settings — theme, locking, clipboard, biometrics, generator defaults, vault, about.
14. Change master passphrase — current + new + confirm.
15. Security information — plain-language limits, storage locations, version numbers.
16. About — purpose, privacy statement, licences, no certification claim.

## 8. Interaction rules

- Secrets masked on entry to any screen and after any edit save.
- Reveal is per field, never global, and never persists across navigation.
- Destructive actions require a typed or explicit confirmation naming the object.
- Errors state what happened and what to do next; they never include secret values.
- Focus is visible on every interactive element; keyboard operation is complete on Windows
  (Tab order follows reading order, Enter activates, Escape closes dialogs).
- Loading states are explicit; no spinner sits forever without an error path.

## 9. Copy and tone

Short, factual, second person. No fear-based marketing. Examples:

- "There is no reset. Your master passphrase is the only way in."
- "Biometric unlock is a convenience. Your master passphrase always works."
- "Clipboard history in other apps is outside our control."
