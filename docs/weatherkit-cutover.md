# WeatherKit cutover

Fit Check reads one forecast through one seam, [`WeatherProvider`](../FitCheck/Services/WeatherProvider.swift), and the release build has to read it from WeatherKit instead of Open-Meteo. This is the procedure for that switch, written to be followed once, in the window between the paid Apple Developer Program membership arriving and the App Store submission.

Every file, value and command below is what the repository says as of this document. None of it has been carried out: it cannot be, until the membership exists.

## 1. Why it happens late, and why not earlier

WeatherKit is gated on the paid Apple Developer Program. A free Apple ID cannot enable WeatherKit on an App ID, so no profile it signs can carry `com.apple.developer.weatherkit`. An earlier attempt therefore produces, at best, what the repository already has — `WeatherKitProvider` compiling, nothing more — and a build that will not install: signing fails on the entitlement before the app reaches a phone.

That makes this **the one part of the release candidate that cannot be exercised during free-account testing**. Everything else — closet, capture, styling, reminders, export, localisation, the no-forecast fallback — has to be finished and verified on a free install before the window opens, because nothing about them should still be moving when it does. The window is short, and one of the items in §3 consumes three hours of it.

## 2. Steps

Read the section through before starting. Steps 2, 3 and 6 land in **one commit**: stage the step-6 edits before the step-4 build, so a literal reading of this list never commits the block and the value on their own and leaves the attribution line and the allowlist reason describing a provider that has already gone. Step 1 happens in the portal; step 4 rebuilds from it. The block in step 2 and the value in step 3 are the two things a rollback undoes (§7).

### Before the window

- [ ] The release candidate is final on a free install: everything except the forecast verified on the phone.
- [ ] The paid team's Team ID is to hand (developer.apple.com › **Account › Membership details**).
- [ ] The bundle identifier is decided, and **not changed again after step 1**. [`project.yml`](../project.yml) names `com.mxo01.FitCheck`, which belongs to the repository owner; a build signed by anyone else uses their own identifier (README, "Install on your iPhone", step 2). WeatherKit has to be enabled on the identifier actually built.
- [ ] §3 is open somewhere you can tick it. This window is its only chance.

### Step 1 — Enable WeatherKit on the App ID

On [developer.apple.com](https://developer.apple.com/account), signed in as the paid team: **Certificates, Identifiers & Profiles › Identifiers › App IDs**, select the app's identifier, open **Capabilities**, tick **WeatherKit**, **Save**.

Correct afterwards: the App ID's capability list shows WeatherKit. Nothing is downloaded and no key is created — it is a capability of the identifier, which is why it comes before the build.

### Step 2 — Add the entitlement to `project.yml`

The target has no entitlements file today: capability-bearing configuration lives in [`project.yml`](../project.yml) and the project is generated from it. Adding a capability means adding the block. Inside `targets:`, under `FitCheck:`, at the same indentation level as the existing `info:` block:

```yaml
    entitlements:
      path: FitCheck/FitCheck.entitlements
      properties:
        com.apple.developer.weatherkit: true
```

`properties` is the entitlement itself, and `com.apple.developer.weatherkit: true` is the whole of it. `path` is where XcodeGen writes the generated `.entitlements` file — output, like `FitCheck/Info.plist`: never edited by hand, never committed, so `FitCheck/FitCheck.entitlements` is added to `.gitignore` in the same commit as the block. It is not there today because the file does not exist today.

### Step 3 — Flip the one value

[`FitCheck/Services/WeatherProvider.swift`](../FitCheck/Services/WeatherProvider.swift), line 42 of the current file:

```swift
static let active: WeatherProviderKind = .openMeteo
```

becomes

```swift
static let active: WeatherProviderKind = .weatherKit
```

That is the whole selection. `WeatherProviderKind.make()` switches on this value, and `WeatherService`'s `provider` parameter defaults to `WeatherProviderKind.active.make()` — its only production caller (`FitCheck/Services/WeatherService.swift`, `init`). Nothing else chooses a provider.

What the flip costs, in the shape the code has today: `WeatherKitProvider` is a parameterless `struct` that calls `WeatherKit.WeatherService.shared` directly. It takes no session, no session-like seam, and nothing that could be pointed at a stub, so it cannot be unit-tested at all — AGENTS.md entry 3 records it on the coverage allowlist as "compiled and deliberately unwired", a reason that stops being true at this step. The flip moves the transport from a tested adapter to an untested one, which is what §3 is for.

### Step 4 — Regenerate and build with the paid team

```bash
export FITCHECK_TEAM_ID=XXXXXXXXXX && xcodegen generate
```

The variable is read at generate time (`DEVELOPMENT_TEAM` in [`project.yml`](../project.yml)); exporting it without regenerating changes nothing. Then open the project, select the iPhone as the run destination, and **⌘R**. Automatic signing registers the capability on the profile; if Xcode reports the profile is out of date, let it regenerate rather than editing signing by hand.

### Step 5 — Install on the phone

This is the first build that can carry the entitlement, so it is the first one worth installing. Trust the developer certificate if the device is new (README, "Install on your iPhone", step 3), and confirm Apple Intelligence is on before ticking §3 — the conditions sheet is normally read beside a generated look.

### Step 6 — The statements the flip makes wrong

In the same commit, because each one describes the provider that is no longer answering:

- **The attribution line under the sheet's metrics.** `FitCheck/Resources/Strings/Weather.xcstrings` holds *"Read from Open-Meteo for your rounded coordinates…"*, drawn in `WeatherSheet`. At cutover it has to name WeatherKit and stop promising rounding (§5).
- **The condition catalogue.** WeatherKit's own condition names need entries in `Weather.xcstrings`; see §4 for what happens without them.
- **The coverage allowlist.** [`scripts/coverage-allowlist.txt`](../scripts/coverage-allowlist.txt) already carries the `FitCheck/Services/WeatherKitProvider.swift` line, with its pre-flip reason: *"compiled and deliberately unwired: a free provisioning profile cannot carry the WeatherKit entitlement, so it can neither run nor be tested"*. The line stays; the reason stops being true the moment the entitlement lands, so it is rewritten to what will then be the case — the file cannot reach 100% from the unit target because it calls `WeatherKit.WeatherService.shared` and offers nothing injectable to stand in for it. AGENTS.md entry 3 carries the same rewrite in the same commit: the two must not disagree.

## 3. Re-verify on the phone

Every reading below comes from WeatherKit's `currentWeather` and the first row of `dailyForecast` (`FitCheck/Services/WeatherKitProvider.swift`). Each line is something the flip can silently break, with what correct looks like next to it.

- [ ] **Current temperature** — the large number at the top of the conditions sheet. A whole °C matching another source for the same place to within a degree or two. It is the temperature now, not the day's high.
- [ ] **Feels-like** — the **Feels** metric under the rule. Present, and clearly below the current temperature on a cold or windy day; equal or close to it in still air. A copy of the current temperature on a windy day is wrong.
- [ ] **High / Low** — two numbers, high first, high ≥ low, both plausible next to the reading. Three identical numbers mean the daily row was missing and the provider fell back to the current temperature.
- [ ] **Chance of rain** — the **Rain** metric: an integer percentage from 0% to 100%. Zero on a dry day is a correct reading; a blank, a decimal, or a number over 100 is not.
- [ ] **Wind** — the **Wind** metric: whole km/h, in the right order of magnitude for the weather outside. The provider converts to km/h, so a value left in m/s reads about three and a half times too small.
- [ ] **Place name** — the small line above the temperature, with the pin, naming the town the fix is in. With location refused and a place named by hand, the wearer's own wording rather than a reverse-geocoded substitute.
- [ ] **Stale banner after three hours** — returning to a stale reading does not produce it: `RootView` refreshes on every `scenePhase == .active` whose reading `isStale`, so a three-hour return fetches a new reading before the sheet is opened. It takes one of two set-ups.
  - *Keep the sheet open across the mark:* load a reading, open the conditions sheet, and leave it on screen in the foreground — Auto-Lock off — for three hours. The sheet draws its own clock (`TimelineView`, ticking once a minute), so the banner appears within a minute of the third hour.
  - *Or cut the network first:* load a reading, put the phone in airplane mode, background Fit Check, and return after three hours. The scene-phase refresh fires because the reading is stale and fails, and a failed read keeps the previous reading, so the old one is still there.
  - Correct either way: the orange banner reads *"This reading is 3 hours old."* with **Try again** beneath it, drawn over a full reading — temperatures and metrics still visible, the sheet not fallen back to **Weather unavailable**. On the cut-network path, Try again fails and leaves the reading and the banner exactly as they were.
  - A relaunch does not test this: a reading lives in memory only, so a cold start reads a fresh one and the banner never appears.
- [ ] **The no-forecast fallback** — turn location off for Fit Check and name no place. Correct: the sheet reads **Weather unavailable**, then *"Location access is off, so Fit Check can't read local conditions."* and *"Until conditions load, suggestions assume a mild day."*, with **Set a place**; the wardrobe pill reads **No weather**; the composer says *"…it'll assume a mild day."*; **Style Me** still returns a look.

A 16 °C reading with a plain cloud symbol and no place name is the mild-day placeholder, not a forecast — the same thing the fallback shows by design. Check the first six lines and the last together: the placeholder succeeding where a reading should appear reads as a green tick and is not one.

## 4. What deliberately changes

**Condition wording and symbols come from WeatherKit.** `WeatherKitProvider` takes `currentWeather.condition.description` as the reading's `condition` and `currentWeather.symbolName` as its symbol — wording and SF Symbol ready-made. Two consequences:

- the wording is WeatherKit's vocabulary (*Partly Cloudy*, *Mostly Clear*, *Cloudy*) rather than the WMO names the app catalogues today, so `Weather.xcstrings` needs the new keys. A missing key falls back to the provider's own English string (`WeatherSnapshot.conditionLabel(_:)`), so it ships untranslated rather than breaking;
- the symbols are WeatherKit's, and may differ from the ones hand-picked for the WMO table — the day/night distinction for clear and partly cloudy skies is now the provider's business, not a table's.

**The WMO mapping leaves with `OpenMeteoProvider`.** `OpenMeteo.Sky`, the code → wording/symbol table, is Open-Meteo's vocabulary; no other provider speaks codes. It is deleted with the provider, and so is every test that pins only it:

- `FitCheckTests/OpenMeteoProviderTests.swift` in full — the stub session, the payload, status and decoding rows, and the `WeatherCodeTests` table (every code, both halves of the day, the duplicate-row check);
- `FitCheckTests/FitCheckTests.swift`, the `SkyCodeTests` suite under the "Open-Meteo sky codes" heading — an older, second pass over the same table, in a file the cutover otherwise leaves alone.

Deleting the tests with the table is the point: they assert a mapping nothing reads any more, and keeping them green would mean keeping the table.

**What remains, and why it is what protects the app:**

| Suite | File | What it holds |
| --- | --- | --- |
| Weather provider seam | `FitCheckTests/WeatherProviderSeamTests.swift` | the contract: a reading crosses the seam onto a snapshot field by field, the provider and the namer are handed one rounded pair, a typed failure survives it, an untyped one is translated, the placeholder stands in flagged, the labels round, the permission arms fail without spending a request |
| Named place forecast | `FitCheckTests/NamedPlaceTests.swift` | the wearer's own wording wins over the map; no fix, permission or naming request is spent on a named place; a failed read keeps the previous reading; a success clears the error |
| WeatherSnapshot and reading age | `FitCheckTests/FitCheckTests.swift`, `FitCheckTests/WeatherServiceTests.swift` | the three-hour window at its boundary, the banner's wording, the placeholder flag |

They survive the flip because they test the contract, not the transport: none of them builds a URL, resolves a host, or names a provider. The flip changes who answers, not what a snapshot promises.

**What has to be adjusted in them when the value flips**, read off the code as it stands:

- Nothing in the seam or named-place suites ever takes the default provider: every case passes its own `ScriptedWeatherProvider` through `WeatherService(provider:)`, so `WeatherProviderKind.active` is never consulted and the flip breaks no assertion there. No test names `WeatherProviderKind` at all.
- `WeatherProviderSeamTests.roundingHoldsAtTheSeam` and `WeatherProviderSeamTests.namerSeesTheRoundedCoordinate`, plus the `forecastAt` rows of `NamedPlaceTests.pickedPlaces`, pin the two-decimal coordinate. They are the three that §5's decision lands on — not the flip — and §5 says what happens to them in that commit.
- `SeamFixture.reading` and `SampleForecast.reading` carry `condition: "Overcast"` as a literal reading rather than a provider answer, so they stay valid, and `labelsRoundTheReading`'s "14°C overcast" keeps passing.

## 5. The coordinate

Today the gate rounds, in `FitCheck/Services/WeatherService.swift`: `CoordinatePrecision.decimalPlaces = 2`, with `CoordinatePrecision.rounded(_:)` behind it, reduces the position to two decimals — a little over a kilometre. The gate is `readingPlace()`, the one place that produces the coordinate the app is about to describe, so both things that leave the device get the same coarse pair — the coordinate handed to the forecast provider, and the `CLLocation` handed to the map that names the place:

```swift
let coordinate = CoordinatePrecision.rounded(fix.coordinate)
let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
return (coordinate, await naming.name(for: location))
```

`fetch()` hands what the gate returned to the provider unchanged:

```swift
let reading = try await provider.current(at: place.coordinate)
```

The rule sits at the gate rather than inside a provider or the namer on purpose: whoever is asked must not decide how much of a position it sees, and a second implementation added to either seam inherits the rule for free. `OpenMeteoProvider` formats its request with the same `CoordinatePrecision.decimalPlaces`, so the wire format cannot drift from the rule.

That reasoning is about a third party, and WeatherKit is not one. The coordinate stays inside Apple's stack, and Apple already holds the precise fix — CoreLocation produced it, on the same device, moments earlier — so rounding the forecast request buys no privacy at all. What it buys instead is silent approximation: a reading taken from the middle of a kilometre cell rather than from where the wearer is standing, which on a coastline or in a valley can be the next microclimate over. The same holds for the map lookup, which runs on Apple's stack too.

**Decision at cutover:** once WeatherKit is the only provider the build asks, the gate stops rounding and the pair the fix or the picked place carries goes out as it arrived — to the provider, and to the namer with it. `readingPlace()` stops calling `CoordinatePrecision`, which leaves the enum with no caller, so it is deleted along with the comment on the gate that explains a rule that no longer exists. `OpenMeteoProvider`, if §4 has not removed it yet, takes its own two-decimal format back in the same commit: a shared constant with no rule behind it is only a second place to edit.

**What that commit also carries.** The change goes red in three tests, all of which pin the coordinate one of the seams is handed, and all are rewritten rather than deleted:

- `WeatherProviderSeamTests.roundingHoldsAtTheSeam`, with `SeamFixture.roundedLatitude` / `roundedLongitude` and its regression message about a position finer than a kilometre leaving the device, becomes a test that the coordinate reaches the provider **unchanged** — the fix's own latitude and longitude, unaltered.
- `WeatherProviderSeamTests.namerSeesTheRoundedCoordinate`, which pins the `CLLocation` the place namer is handed to that same pair and its regression message about a raw fix reaching MapKit, becomes a test that the raw fix reaches the namer too — unchanged, the fix's own latitude and longitude.
- `NamedPlaceTests.pickedPlaces`, whose `forecastAt` rows are the two-decimal point, asserts the picked point exactly instead. The `coordinateTolerance` helper in that file stays, and its doc comment — "Two decimals is the promise about what leaves the device" — is rewritten with it, because the promise it describes is the one this commit retires.

Rewritten rather than removed because the seam's guarantee inverts instead of disappearing: the promise changes from "never finer than a kilometre" to "exactly the point the fix or the pick carries", and a promise still needs a test — this one is what would catch rounding coming back, or a coordinate coarsened on its way through. A deleted test is a silent licence for either. Alongside them, the comment in `FitCheck/Services/WeatherKitProvider.swift` that reads *"The seam has already rounded this coordinate to two decimals…"* goes in the same commit — after it, that sentence is false.

**This is recorded, not taken.** §2's flip leaves the rounding in place: the cutover changes one value first, and only after §3 is ticked does the coordinate change land, as its own commit. It is the one step that needs verification of its own (a reading at the wearer's actual position, and a named place's own point), and a rollback is cheaper while the two are separate.

## 6. Licence

Open-Meteo's free tier is for non-commercial use only. A paid app, or one that carries advertising, is commercial use: shipping Fit Check on the free tier would put it in breach of the licence from the day it went live. WeatherKit is covered by the Developer Program membership, within Apple's monthly call allowance — which a once-per-launch, once-per-gesture read never approaches.

This is the second, independent reason the flip precedes release, and the one that does not depend on anything a wearer can see. The privacy argument is about how much of a position leaves the device and could in principle be argued either way; the licence cannot.

## 7. Rollback

The cutover is reversible while `OpenMeteoProvider` and its tests are still in the tree — and they are, at the cutover point: the flip is one value and one entitlement block, and §4's removal lands as a later commit, after §3 passes.

Revert in reverse order of the commits:

1. **The removal commit**, if it landed: `OpenMeteoProvider`, `OpenMeteo.Sky`, `OpenMeteoProviderTests` and the `SkyCodeTests` block in `FitCheckTests.swift` come back together, because they went in one commit.
2. **§5's coordinate change**, if it landed: the gate rounding returns, and the three tests it rewrote revert to their rounding form with it.
3. **The value**, back to `.openMeteo` (step 3), then `xcodegen generate`.
4. **The `entitlements:` block** out of `project.yml`, and the regenerated `FitCheck/FitCheck.entitlements` deleted with it. This is not optional: a free profile cannot carry the entitlement, so leaving the block in would make every build on a free account fail to sign — including the ones that worked before the window.
5. **WeatherKit unticked** on the App ID, if that identifier is going back to a free account.

**What it costs.** The app is back on a provider whose free tier is non-commercial only (§6), so a rollback keeps the app testable and installable on your own phone, and does not make it shippable. The privacy position reverts too: a coordinate leaves the device again, rounded to two decimals. `OpenMeteoProvider` keeps formatting its request coarse on its own, so the request stays coarse even in the window between reverting the value and restoring the gate's rule — which is part of why the two changes were separate commits.

**What is preserved.** The WMO table and its tests are recoverable from history in full, and the seam, named-place and snapshot suites never moved at all: the rollback is a revert of two commits, not a rewrite.
