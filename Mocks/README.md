# Mocks

A wardrobe of test garments, used only when the app is launched with
`-seedDemo`:

```bash
xcrun simctl launch booted com.mxo01.FitCheck -uiTesting -seedDemo
```

Nothing here is read on a normal launch, and none of it is user data — it
exists so screenshots and renders have a full closet to show.

- `closet.json` — the catalogue: 39 garments across all ten categories, plus
  three saved looks that reference garments by name.
- `Garments/` — one transparent PNG per garment, 400px, named by the
  catalogue's `asset` field.

The folder is added to the app target as a folder reference, so its structure
survives into the bundle and `Bundle.main.url(forResource:subdirectory:)` can
find it. Adding a garment means dropping a PNG in `Garments/` and adding an
entry to `closet.json` — no recompiling anything by hand, no Swift to edit.

## Where the photographs come from

Unsplash, whose licence allows free use including commercially. That is why
they are here and a retailer's product shots are not: those would carry
someone else's copyright into whatever the render is used for. Unsplash+
(`plus.unsplash.com`) images are excluded — that tier is a paid licence.

Each photo was cut out with `VNGenerateForegroundInstanceMaskRequest`, the
same Vision request [`GarmentSegmenter`](../FitCheck/Services/GarmentSegmenter.swift)
runs on a real capture, so a seeded garment is indistinguishable from a
photographed one downstream.
