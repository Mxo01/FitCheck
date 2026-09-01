# Fit Check 👕✨

**Fit Check** is your private personal stylist for iOS. A native app designed to eliminate the stress of choosing a daily outfit by suggesting the perfect combination of clothes based on the local weather, your style, and the items you already have in your wardrobe.

The app harnesses the power of on-device APIs and **Apple Intelligence** directly on the device: **no login required, no external server, 100% privacy.**

---

### 🌟 Key Features

* **Smart Outfit of the Day:** Automatic, instant generation of outfit combinations based on temperature, local weather, and personal preferences.
* **Simplified Digital Wardrobe:** Snap a photo of your clothes to have them automatically cut out thanks to iOS's *Vision* framework, and organize them into categories.
* **100% On-Device & Privacy First:** All data, photos, and AI logic reside exclusively on your iPhone.
* **Favorites & History Management:** Save your favorite looks and mark items as "worn today" to avoid repeating them on following days.

---

### 📱 App Structure

1. **Fit Check:** The daily control center. Shows the current weather, the recommended outfit of the day as a collage, and quick actions (`Worn Today`, `Regenerate`, `Save to Favorites`).
2. **Closet:** Your garments as a grid or a list, with category filters and details. Press and hold one to start selecting, drag on to pick more.
3. **Outfits:** The looks you saved. Swipe a card left to delete it.
4. **Settings:** Customize themes (Light/Dark), morning reminder notifications, and AI settings (e.g. cold sensitivity).

---

### 🛠️ Tech Stack

* **Platform:** iOS (iPhone only)
* **Language & UI:** Swift / SwiftUI
* **AI & Machine Learning:** Apple Intelligence (On-Device) / Vision Framework
* **Data Storage:** SwiftData (Local)
* **Weather Data:** Open-Meteo (rounded coordinates, no account)

---

### 🚀 Getting Started

This project uses [XcodeGen](https://github.com/yonaskolb/XcodeGen) — `FitCheck.xcodeproj` is generated from [`project.yml`](project.yml) and is not committed to version control.

```bash
brew install xcodegen   # first time only
xcodegen generate
open FitCheck.xcodeproj
```

Regenerate the project (`xcodegen generate`) any time `project.yml` changes or after pulling changes that touch it. Minimum deployment target: **iOS 26.0**.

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
