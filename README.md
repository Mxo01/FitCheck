# Fit Check 👕✨

**Fit Check** is your private personal stylist for iOS. A native app designed to eliminate the stress of choosing a daily outfit by suggesting the perfect combination of clothes based on the local weather, your style, and the items you already have in your wardrobe.

Every judgement in the app is made by **Apple Intelligence, running on your iPhone**: no login, no account, no server deciding what you wear.

---

### ⚡️ Requirements

Fit Check has no hand-written styling rules to fall back on, so **Apple Intelligence is required, not optional**. Without it the app still opens, shows your closet and your saved looks, but it cannot add a garment or build an outfit — and it says so plainly instead of failing quietly.

* An iPhone that supports Apple Intelligence, with it switched on in **Settings › Apple Intelligence & Siri**
* **iOS 26.0** or later

---

### 🌟 Key Features

* **Outfits chosen by Apple Intelligence:** Describe your day in your own words — any language — or just tap `Style Me`. The model reads your whole closet, the live forecast and your preferences, and picks the look. `Skip` asks it for another.
* **Garments that describe themselves:** Photograph a garment and *Vision* lifts it off its background, then Apple Intelligence reads the cut-out and fills in its category, warmth, colours and a name. Every field is a guess you can correct before saving.
* **On-device and private:** Your photos, your closet and every decision stay on the iPhone. The one exception is the forecast — see below.
* **Favourites & history:** Save the looks you like, and mark garments as worn so the model knows what you've had on recently.

---

### 📱 App Structure

1. **Fit Check:** The daily control center. Shows the current weather, the recommended outfit of the day as a collage, and two actions: `Skip` for another look and the heart to save it. Wears are recorded from a garment's detail sheet ("Wore it today") or by swiping a saved look in Outfits.
2. **Closet:** Your garments as a grid or a list, with category filters and details. Press and hold one to start selecting, drag on to pick more.
3. **Outfits:** The looks you saved. Swipe a card left to delete it.
4. **Settings:** Customize themes (Light/Dark), morning reminder notifications, and AI settings (e.g. cold sensitivity).

---

### 🧠 How the AI fits together

Three on-device models, each doing the thing it is actually good at:

| Step | Model | What it decides |
| --- | --- | --- |
| Cut the garment out of the photo | Vision — `VNGenerateForegroundInstanceMaskRequest` | Which pixels are the garment |
| Read the cut-out | Vision — `VNClassifyImageRequest` | Raw, noisy labels describing the image |
| Describe the garment | Apple Intelligence | Category, warmth, colour names, and what to call it |
| Build the outfit | Apple Intelligence | Which garments to wear, whether the day wants a layer, which accessories belong, what your request meant |

The model cannot suggest a garment you do not own. The schema for each request is built from the ids actually in your closet, so an id that isn't yours is not a rule it has been asked to respect — it is a token it cannot produce.

---

### 🛠️ Tech Stack

* **Platform:** iOS 26+ (iPhone only)
* **Language & UI:** Swift 6 / SwiftUI
* **AI & Machine Learning:** Apple Intelligence via the Foundation Models framework (required) / Vision
* **Data Storage:** SwiftData (Local)
* **Weather Data:** Open-Meteo (rounded coordinates, no account)

The forecast is the only thing that leaves the device. Fit Check sends a coordinate rounded to two decimals — a little over a kilometre — and nothing else. No key, no account, nothing cached off-device.

---

### 🚀 Getting Started

This project uses [XcodeGen](https://github.com/yonaskolb/XcodeGen) — `FitCheck.xcodeproj` is generated from [`project.yml`](project.yml) and is not committed to version control.

```bash
brew install xcodegen   # first time only
xcodegen generate
open FitCheck.xcodeproj
```

Regenerate the project (`xcodegen generate`) any time `project.yml` changes or after pulling changes that touch it.

#### Running in the Simulator

Two things behave differently there, and both look like bugs the first time:

* **Apple Intelligence is generally not reachable in the Simulator**, so `Style Me` lands on "Couldn't style a look" and adding a garment stops at the review step. This is the app working as designed on a machine that has no model. Use a device with Apple Intelligence to exercise either path.
* **There is no location until you set one**, so the weather pill reads "No weather". Give the Simulator a fix and it resolves:

  ```bash
  xcrun simctl location booted set 43.7228,10.4017
  ```

  The forecast is never a prerequisite for generating a look — without one the app assumes a mild day and says so.

#### Demo content

```bash
xcrun simctl launch booted com.mxo01.FitCheck -uiTesting -seedDemo
```

Fills the closet from [`Mocks/`](Mocks/README.md) — 39 garments across every category — for screenshots and renders. Read only under that flag.

---

### 🔒 Secret Scanning

This repo uses [gitleaks](https://github.com/gitleaks/gitleaks) to catch API keys, tokens, and other secrets before they get committed or pushed.

* **Local pre-commit hook:** enable it once per clone with:
  ```bash
  git config core.hooksPath .githooks
  ```
  Requires `gitleaks` installed locally (`brew install gitleaks`).
* **CI check:** every push and pull request is also scanned automatically via the [gitleaks GitHub Action](.github/workflows/gitleaks.yml), so secrets are caught even if the local hook is skipped.

Config lives in [`.gitleaks.toml`](.gitleaks.toml); add allowlist entries there for confirmed false positives.
