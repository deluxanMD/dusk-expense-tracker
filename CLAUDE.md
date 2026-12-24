# Dusk — multi-currency iOS expense tracker

Native SwiftUI app. "Dusk" is a working name. "Alex", every amount, account, date
and exchange rate in the design is a **placeholder**: never hard-code them into
app logic or ship them as user data (previews and debug seed data only).

## Design sources (source of truth)
- Artboards: https://claude.ai/artifact/FUMPyeDcRYZCudmME17XPw (files `project/*.dc.html`; `*Dark` = same screen, dark theme)
- Design system: https://claude.ai/artifact/EytoW8GsRiD6mbkELtryeg (`project/tokens.json`, `components/`)

The artboards decide layout, colour, type and light/dark. Where this file and an
artboard disagree, the artboard wins; update this file.

## Rules
- SwiftUI. Use native Liquid Glass (`.glassEffect()`, `GlassEffectContainer`,
  `.buttonStyle(.glass / .glassProminent)`, system `TabView`) and Swift Charts.
  Never port the HTML/CSS or rebuild blur and highlights by hand.
- SF Pro for text. SF Pro Rounded (`.fontDesign(.rounded)`) with tabular digits
  (`.monospacedDigit()`) for titles and amounts.
- **The app cannot read SMS.** Tracking is an App Intent titled exactly
  **"Log card transaction"**, run by a Shortcuts *Message* automation that passes
  the text in. Never claim or imply inbox access. Parse on device, ignore
  one-time codes, never log or sync the raw message text.
- Light and dark are equal; follow the system setting by default.
- Support Dynamic Type, VoiceOver, Reduce Transparency, Increase Contrast.
  Touch targets at least 44pt. Never rely on colour alone.
- SF Symbols for icons (outline, closest match). No emoji.
- Colours, spacing and radii come from the theme layer, never inline literals.

## Copy
Plain, calm, short. Sentence case. Buttons name the action ("Create budget",
"Mark as paid"). Money is shown in the default currency; an account keeps its own
currency in its subtitle (€2,400.00). Grouped digits, `−` (U+2212) for spending,
`+` for income, plain for balances.
Account balances and the Accounts totals are `income` green above zero and `expense` red below.
The total assets chart is red when assets fell over the range, green otherwise.

## Colours (`Dusk/Theme/Theme.swift`, light / dark)
| Token | Light | Dark | Use |
|---|---|---|---|
| background | #FFF5F1 | #140919 | screen base under glows |
| glowCoral | #FF8064 55% | #E0465A 42% | top-right glow |
| glowPlum | #A846AA 34% | #8030A0 50% | left glow |
| glowPeach | #FFBC78 45% | #BE5046 28% | bottom-right glow |
| surfaceCard | #FFFFFF 72% | #30183A 66% | content cards |
| glass | #FFFFFF 52% | #FFFFFF 8.5% | reference only; use system glass |
| glassRim | #FFFFFF 80% | #FFFFFF 14% | 1pt card edge |
| glassHighlight | #FFFFFF 95% | #FFFFFF 22% | inner top highlight |
| cardShadow | #6E2470 12% | #000000 45% | radius 28/2, y 10 |
| ink | #2A1230 | #FFF1F4 | primary text |
| inkMuted | #654D6B | #CDB6D3 | secondary text, axis labels |
| accent | #9E1F63 | #FF9E8E | links, selected tab, tag text |
| income | #0C6B40 | #5BE3A1 | money in |
| expense | #B41830 | #FF8E9A | money out, owed |
| track | #6E2470 12% | #FFFFFF 13% | gauge tracks, gridlines, dividers |
| pill | #C9306E 13% | #FF9E8E 18% | tag and selected-tab fill |

Glows (on a 390×844 screen; elliptical radial, fade to clear at 70%):
coral 360×300 at (105%, −4%); plum 330×320 at (−15%, 30%); peach 380×340 at (90%, 82%).

### Gradients (same in both themes)
- Primary (buttons, selected chip/segment): #C42C55 → #6E2470, 120°; text white
- Hero balance card: #C9364F → #8E2870 (55%) → #48195E, 135°; 1pt white 35% rim
- Add button: #D2375A → #732574, 145°
- Switch on: #D2375A → #8A2E8C (tint native `Toggle`)
- Linear budget gauge: #FF8A62 → #D93A6A (60%) → #8A2E8C
- Ring gauge: #FF8A62 → #9B2C86, top to bottom
- Bar chart: #FF8A62 → #B02C74, top to bottom; over limit solid #C81E3A
- Pace / net worth area: #D93A6A → clear

### Category icon tiles (white glyph, 145°)
c1 #F4735E→#D13B55 · c2 #9B4BB5→#5E2377 · c3 #E0618F→#A82566 ·
c4 #E88A45→#B45314 · c5 #6D6AD6→#423A9E · c6 #2FA49A→#14665F

### Chart series (both themes, always with a legend label)
chart1 #E2556A Groceries · chart2 #8E3A9E Bills · chart3 #F08A4B Dining out ·
chart4 #E0699A Shopping · chart5 #6D66C9 Transport · chart6 #2A9D92 Fun

## Type (size at default Dynamic Type; scale with `relativeTo:`)
| Style | Face | Size/line | Weight |
|---|---|---|---|
| amountHero | rounded | 38/44 | heavy, tracking −0.8 |
| titleLarge (tab screens) | rounded | 30/35 | heavy, tracking −0.4 |
| titleInline (pushed screens) | rounded | 20/26 | heavy |
| headline (section) | rounded | 18/24 | bold |
| amount (rows) | rounded | 15/20 | bold, tabular |
| bodyStrong (row title) | SF Pro | 15/20 | semibold |
| body | SF Pro | 14/20 | regular |
| caption (subtitle) | SF Pro | 12.5/17 | medium in tokens; artboards render regular |
| tag | SF Pro | 11.5 | bold |
| tabLabel | SF Pro | 10.5/14 | semibold (system tab bar owns this) |

Screen-specific: Welcome title 33, Home greeting 26, SMS title 28, Add amount 48,
Bills total 30, report card figure 24, budget detail remaining 26.

## Spacing and shape
- Spacing: 4, 8, 12 (between cards), 16 (card side), 18 (screen margin), 24
- Card padding 14×16; list card 4×16; list rows min 58pt, `track` hairlines
- Radii: tag 10, icon tile 14 (40×40), chip 19 (38 high), round button 22 (44),
  card 26, primary button 27 (54 high), hero 30, tab bar 32 (64 high)
- Designed at 390×844. Use safe areas, not the artboard's fixed offsets.

## Components
- Cards group content on `surfaceCard`; never nest cards.
- One primary button per screen, pinned above the home indicator.
- Chips multi- or single-select, wrap (never scroll sideways), selected trait set.
- Segmented controls: `Picker(.segmented)`.
- Tab bar: Home, Activity, Budgets, Reports, plus a separate Add button.
- Budget gauges print the figure as text too; dashed 80% alert marker.
- Charts: `BarMark` + `RuleMark` (dashed limit/average), rounded bars, trailing
  y-axis, light gridlines; `SectorMark` donut with total in the middle;
  `LineMark` + `AreaMark`, dashed `inkMuted` for the comparison period.

## Project
- iOS 26+, Swift 6, SwiftUI, SwiftData, Swift Charts. No third-party packages.
- `project.yml` is the source of the Xcode project. After adding or removing files
  run `xcodegen generate`; `Dusk.xcodeproj` and `Dusk/Info.plist` are not committed.
- Test: `xcodebuild test -project Dusk.xcodeproj -scheme Dusk -destination "platform=iOS Simulator,name=iPhone 17e"`
- Debug launch arguments: `-sampleData YES` (artboard figures, in memory),
  `-onboarded YES -defaultCurrency LKR -userName Alex`, `-screen <name>` where name is
  currency, firstAccount, sms, activity, budgets, budgetDetail, newBudget, reports,
  add, settings, accounts, bills or goals.

Layout: `App/` (entry, lock, tabs, sample data), `Theme/`, `Models/` (SwiftData and pure
maths), `SMS/` (parser, logger, App Intent), `Services/` (CSV, notifications), `Features/`.

## Decisions
- Accounts opens with a total assets chart (1W to All in a segmented row below the card, 6M first; money owed not subtracted). Not in the artboards.
- Data stays on device. Models are CloudKit-ready (defaults, optional relationships);
  sync needs a paid developer account. No iCloud wording in the UI until it exists.
- Exchange rates are typed by the user; no network. Past transactions convert at today's rate.
- Add button: `TabRole.prominent` on iOS 27, `.search` slot on iOS 26. That slot selects
  itself regardless of the binding, so `MainTabs` reverts the selection and presents the form.
- A card payment in a currency with no rate is kept with amount 0 and its original figure.
- Deleting a model that a screen is showing: leave the screen first, then delete.
- A `ModelContext` does not retain its container; tests must hold on to the container.
- Categories have one level of subcategories (not in the artboards). Budgets and
  reports count a subcategory towards its parent; CSV writes it as `Parent > Child`.
  Deleting a subcategory moves its transactions and bills to the parent.
- Settings lists Categories and Tags separately, both as two panes (`Features/TwoPane.swift`).
  Tag groups only organise tags; transactions and budgets still refer to tags by name.
- A card account is credit (money owed) or debit. A debit card holds no money: it links
  to a bank, savings or wallet account and its payments are recorded there. Account
  pickers use `holdingMoney`, which leaves debit cards out.
