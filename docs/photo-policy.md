# Photo policy

Fit Check turns one garment photo into a closet item. This document states which photos it refuses to turn into a garment, what the wearer sees when that happens, what is kept, where the check runs, and what happens when Apple's own check is off or cannot answer.

The short version: **a refused photo becomes no garment, no retained photo and no upload.** The check runs on the device, before segmentation and before classification, so the work the rest of the flow does is never spent on a photo the app has decided not to use.

## 1. What is refused

Two kinds of content:

- **Sexually explicit content** — nudity or explicit material.
- **Gore or graphic violence** — blood, corpses, mutilated bodies, graphic injury.

On iOS 27 the system analysis names the kind, and both are refused by name. On iOS 17–26 an analysis reports only that a photo is sensitive, never which kind of content made it so; a refusal there carries the reason `sensitiveContent`. The app refuses the same thing either way — the distinction only exists so the reason is not invented where the system does not offer one.

Nothing else is refused. A garment lying on a bed, a photo with a person in frame, a cluttered wardrobe, a poor exposure: all of those are the segmenter's and the classifier's problem, not this policy's. The capture error screen still carries their existing advice, unchanged.

## 2. What the wearer is told

A refusal lands on the existing capture error screen with its own code, `photo_refused`, and its own words:

- Title: *"This photo can't be used"*
- Message: *"Fit Check doesn't add photos with sexual content or graphic violence. Nothing was saved, and the photo wasn't kept."*
- Tips: *"Photograph the garment on its own"*, *"Or pick a different photo from your library"*
- One action: **Retake Photo**. The code is printed at the foot like every other failure (`ERROR · PHOTO_REFUSED`).

The screen's second action — **Keep original photo**, or **Label it myself** after a cut-out — is not drawn for a refusal. It exists to keep the photo when a later stage failed; a refusal has nothing to keep, and offering it would state an outcome the policy has just ruled out. The closure is optional in `CaptureErrorView` and the button renders only when it is supplied; every other failure path still supplies it.

Both languages carry the copy: the English keys above are in `FitCheck/Resources/Strings/AddGarment.xcstrings` with their Italian translations.

## 3. What is kept

Nothing:

- **No garment.** `ClothingItem` is only ever created in `save(_:)`, after review, and a refusal never reaches review. There is no candidate to review and nothing to insert.
- **No retained photo.** The flow sets `lastCapture`, and the cut-out — `lastCutout` — from the same pass; both are cleared on refusal before the error screen is drawn. The photo is not held in memory by the flow after that point.
- **No upload.** There is no upload path in the app at all. The check itself is on-device, and so are the segmenter and the classifier; `docs/weatherkit-cutover.md` covers the only data that ever leaves the device, which is a rounded coordinate for the forecast.

One thing the app deliberately does *not* do: it does not delete the photo from the wearer's library. If the photo came from the library, it is still there, untouched. Fit Check never removes the wearer's own files.

## 4. Where the check runs

In [`AddGarmentFlow.process(_:)`](../FitCheck/Features/AddGarment/AddGarmentFlow.swift), after the flow moves to `.processing` and before `GarmentSegmenter.segment` is called. The photo's `CGImage` is handed to the check; on a refusal the flow clears the capture, moves to `.failed(code: photo_refused)` and returns, so neither segmentation nor classification runs.

The seam is [`PhotoSafety.swift`](../FitCheck/Services/PhotoSafety.swift):

| Piece | Shape | Why |
| --- | --- | --- |
| `PhotoSafetyChecking` | a protocol with `verdict(for image: CGImage) async -> PhotoVerdict` | the flow knows only this. It takes `CGImage` because the analyser does, and because `CGImage` is `Sendable` while `UIImage` is not — the pixels cross an async boundary |
| `PhotoVerdict` | `.allowed`, `.refused(reason)`, `.unassessable` | what the check made of the photo. `.unassessable` is not an approval; it is the check saying it could not answer |
| `PhotoRefusalReason` | `.sexuallyExplicit`, `.goreOrViolence`, `.sensitiveContent` | the policy's own vocabulary, plus the untyped answer an older system gives |
| `PhotoIntake` | `.admit`, `.refuse(reason)`, from a verdict | the whole rule, in one pure value: the refusal is a refusal, an unassessable check admits (§5) |
| `PhotoIntake.refusedCode` | `"photo_refused"` | one constant shared by the flow that raises it and the screen that words it |
| `SystemPhotoSafety` | the production adapter | Apple's analyser first, Vision's classifier when the system will not answer |

A test supplies any verdict through a fake `PhotoSafetyChecking`, or calls `PhotoIntake(verdict)` directly — the decision takes nothing else, so every branch is reachable without a device, a setting or an image. Without a fake the decision is still the whole of the rule: the adapter only produces verdicts.

## 5. Fallback order, and what it actually buys

1. **Apple's Sensitive Content Analysis** — `SCSensitivityAnalyzer` on the `CGImage`, when `analysisPolicy` is anything but `.disabled`. On iOS 27 `detectedTypes` separates `.sexuallyExplicit` from `.goreOrViolence`; on iOS 17–26 `isSensitive` answers yes or no. The by-name branch is compiled only with Swift 6.4 or newer (`#if compiler(>=6.4)`), the SDK that carries `detectedTypes` and its `ContentType`: an older Xcode — CI still builds this target with one — compiles the `isSensitive` path alone and returns `sensitiveContent` on a refusal, which is what every system before iOS 27 would answer anyway.
2. **Vision's own classifier** — `VNClassifyImageRequest` on the same pixels, read for labels whose identifiers match explicit or gore stems, at a minimum confidence of 0.3. On-device, no model download, no network.
3. **Unassessable** — a framework that threw, or a Vision request that came back with no observations. The intake admits the photo and the flow carries on. A photo with no `CGImage` behind it never reaches the check at all: the flow skips it, with the same outcome. A taxonomy with nothing relevant in it is not unassessable — Vision answers `.allowed` there, which is the finding below.

`analysisPolicy` is `.disabled` for all of these reasons, and the app cannot tell them apart:

- the app has no `com.apple.developer.sensitivecontentanalysis.client` entitlement in its signature;
- Sensitive Content Warning is off and Communication Safety is off, so the wearer has not asked the system for this;
- the warning is on but the wearer turned it off for Fit Check.

**The honest finding: the Vision pass is not a safety net.** Vision's taxonomy does not carry identifiers for nudity or gore on every OS build; in the simulator it carries `knife` and nothing else in this family, so on that device the fallback answers `.allowed` for every photo — including one that only the system analyser would flag. Apple does not publish a taxonomy contract, so the same can be true on a given device, and this document does not claim otherwise. The fallback is a second opinion where an identifier exists; **the system analyser is the only real gate.**

Two consequences follow, and both are stated rather than hidden:

- **The gate is only real with the entitlement.** Without `com.apple.developer.sensitivecontentanalysis.client` in the code signature, the system analyser returns no positive result at all, `analysisPolicy` reads `.disabled`, and the flow takes the Vision path — which on the simulator admits everything. That entitlement is not in [`project.yml`](../project.yml) today: it cannot be carried by a free Apple ID (the capability is paid-account only), and adding it to a build signed by a free profile would break signing the way the WeatherKit entitlement would. The check therefore compiles, ships and is **inert** on a free-account or simulator build. Turning it on is a release step: add `entitlements.properties` with the entitlement in `project.yml`, regenerate, and sign with the paid team (§7).
- **The gate follows the wearer's setting.** Even with the entitlement, the analyser only answers for someone who has Sensitive Content Warning or Communication Safety on — and who has not turned the warning off for Fit Check. That is Apple's design for this framework, and it means the refusal is not a universal filter. Fit Check's refusal is the app's own policy applied through a check the wearer opted into; a wearer who never opted in gets no refusal, and no promise of one.

There is one more constraint from Apple's terms: whether the analyser flagged a photo must never leave the device, and Apple's framework is for protecting people from unwanted content, not for reporting on them. Fit Check does neither — the verdict is used in-memory, shown as the app's own policy refusal, and discarded with the capture.

## 6. Coverage

`FitCheck/Services/PhotoSafety.swift` is on the [coverage allowlist](../scripts/coverage-allowlist.txt), entry 9, because its two adapters (`SystemPhotoSafety`, `VisionPhotoSafety`) answer only against the system's on-device analysis stack, which the unit target can neither produce nor fake without faking the framework itself. The verdict and `PhotoIntake` decision above them are pure and are expected at 100% through their own tests; the allowlist entry is for the adapters, not for the rule.

## 7. What changes this document

- **The entitlement lands** (§5): the allowlist reason stays, because the adapters still cannot run in the unit target; this document loses the "inert on a free build" paragraph and gains the App ID / capability step, in the same commit as the `project.yml` block.
- **Vision ships identifiers for these classes**, on the OS versions Fit Check supports: §5's finding is rewritten and the fallback is re-examined as a gate of its own, with tests pinning the identifiers it matches.
- **A refusal needs different copy**, a blocked state, or a setting: §2 changes, and with it the keys in `AddGarment.xcstrings`.
