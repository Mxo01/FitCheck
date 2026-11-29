# Demo assets

`Mocks/` is the demo wardrobe Fit Check seeds when it is launched with `-seedDemo`. It is **not committed** to the repository: it holds photographs, not code, and the folder exists only on a machine where someone has rebuilt it. This document says what the folder holds, what the record cannot recover, and how to reconstruct it.

```bash
xcrun simctl launch booted com.mxo01.FitCheck -uiTesting -seedDemo
```

Nothing here is read on a normal launch, and none of it is user data: it exists so screenshots, renders and the classifier benchmark have a full closet to work with. A `-seedDemo` launch without the folder still succeeds — it says the demo closet is unavailable instead of failing.

## What the folder holds

- `closet.json` — the catalogue: 39 garments across all ten categories, plus four saved looks that reference garments by name.
- `Garments/` — one transparent PNG per garment, named by the catalogue's `asset` field, 400 px on its long side.

A `postBuildScripts` phase in `project.yml` copies the folder into the app bundle when it is present, so its structure survives and `Bundle.main.url(forResource:subdirectory:)` can find it; when the folder is absent the same phase removes any stale copy and the launch reports the demo closet as unavailable.

## Why it is not committed

The photographs are Unsplash stock. Unsplash's licence permits free use including commercially, which covers the screenshots and renders this project makes — but it does not make the photographs ours to redistribute, so the repository carries none of them and the licence they arrive under stays theirs. That is also why a retailer's product shot is not a substitute: it would carry someone else's copyright into whatever the render is used for. Unsplash+ (`plus.unsplash.com`) is out of scope entirely — that tier is a paid licence, and none of these assets come from it.

## What the record does not contain

No per-file Unsplash photo id, URL, collection or photographer attribution was ever recorded for these 39 assets. `closet.json` has no source field, no commit message names a photo, and the PNGs carry nothing beyond their pixels — width, height, colour profile and alpha, with no EXIF left over from the download or the cut-out. A credit line per row therefore cannot be printed here, and inventing one would be worse than the gap: a restored folder is the same 39 garments described below, not a byte-identical copy of the photographs the original screenshots were taken with.

## The catalogue

The table was generated from `Mocks/closet.json` rather than retyped, so it cannot drift from the catalogue the app seeds from. The columns are the fields that file carries; the four looks follow it.

| Asset | Garment | Category | Warmth | Season | Body area | Role | Colours | Worn | Last worn (days ago) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `demo-white-tee` | Relaxed Cotton T-Shirt | Tops | Light | Summer | Upper body | Essential | White | 12 | 3 |
| `demo-cotton-tee` | Crew Neck T-Shirt | Tops | Light | Summer | Upper body | Essential | White | 23 | 2 |
| `demo-knit-sweater` | Merino Crew Sweater | Tops | Warm | Autumn | Upper body | Essential | Rust | 7 | 9 |
| `demo-hoodie` | Heavyweight Hoodie | Tops | Mid layer | Autumn | Upper body | Essential | Black | 15 | 5 |
| `demo-blue-jeans` | Slim Fit Jeans | Bottoms | Light | Year-round | Lower body | Essential | Indigo | 18 | 4 |
| `demo-black-jeans` | Straight Fit Jeans | Bottoms | Light | Year-round | Lower body | Essential | Washed black | 9 | 6 |
| `demo-relaxed-jeans` | Relaxed Jeans | Bottoms | Light | Year-round | Lower body | Essential | Black | 4 | 12 |
| `demo-grey-trousers` | Pleated Trousers | Bottoms | Light | Year-round | Lower body | Essential | Grey | 6 | 8 |
| `demo-court-sneakers` | Court Sneakers | Shoes | Light | Year-round | Feet | Essential | Ice blue | 15 | 5 |
| `demo-running-sneakers` | Running Sneakers | Shoes | Light | Year-round | Feet | Essential | White, Orange | 31 | 2 |
| `demo-suede-trainers` | Suede Trainers | Shoes | Light | Year-round | Feet | Essential | Grey | 6 | 13 |
| `demo-leather-brogues` | Leather Brogues | Shoes | Light | Year-round | Feet | Essential | Burgundy | 3 | 22 |
| `demo-leather-jacket` | Leather Biker Jacket | Outerwear | Mid layer | Autumn | Upper body | Layer | Black | 8 | 7 |
| `demo-field-jacket` | Cotton Field Jacket | Outerwear | Mid layer | Autumn | Upper body | Layer | Olive | 4 | 19 |
| `demo-denim-jacket` | Denim Jacket | Outerwear | Mid layer | Autumn | Upper body | Layer | Washed blue | 11 | 6 |
| `demo-blazer` | Linen Blazer | Outerwear | Light | Summer | Upper body | Layer | Off-white | 2 | 30 |
| `demo-beanie` | Cable Knit Beanie | Hats | Warm | Autumn | Head | Accessory | Mustard | 9 | 11 |
| `demo-cap` | Cotton Cap | Hats | Light | Summer | Head | Accessory | Yellow | 5 | 16 |
| `demo-bucket-hat` | Bucket Hat | Hats | Light | Summer | Head | Accessory | Sand | 2 | 40 |
| `demo-silk-scarf` | Silk Scarf | Scarves | Light | Summer | Neck | Accessory | Lilac | 3 | 24 |
| `demo-wool-scarf` | Striped Wool Scarf | Scarves | Warm | Autumn | Neck | Accessory | Red, Black | 14 | 8 |
| `demo-fringed-scarf` | Fringed Scarf | Scarves | Warm | Autumn | Neck | Accessory | Burgundy | 6 | 15 |
| `demo-blanket-scarf` | Blanket Scarf | Scarves | Heavy | Winter | Neck | Accessory | Red, Navy | 4 | 21 |
| `demo-wayfarers` | Wayfarer Sunglasses | Glasses | Light | Summer | Eyes | Accessory | Black | 21 | 3 |
| `demo-round-glasses` | Round Sunglasses | Glasses | Light | Summer | Eyes | Accessory | Tortoise | 7 | 14 |
| `demo-sport-glasses` | Sport Sunglasses | Glasses | Light | Summer | Eyes | Accessory | Black | 12 | 9 |
| `demo-brown-glasses` | Brown Lens Sunglasses | Glasses | Light | Summer | Eyes | Accessory | Brown | 5 | 18 |
| `demo-drop-earrings` | Drop Earrings | Jewellery | Light | Year-round | Head | Accessory | Gold, Blue | 6 | 12 |
| `demo-silver-rings` | Stacking Rings | Jewellery | Light | Year-round | Hands | Accessory | Silver | 18 | 4 |
| `demo-pearl-necklace` | Pearl Necklace | Jewellery | Light | Year-round | Neck | Accessory | Pearl | 3 | 26 |
| `demo-bead-necklace` | Beaded Necklace | Jewellery | Light | Year-round | Neck | Accessory | Coral | 4 | 17 |
| `demo-leather-belt` | Leather Belt | Belts | Light | Year-round | Waist | Accessory | Dark brown | 19 | 3 |
| `demo-woven-belt` | Woven Belt | Belts | Light | Year-round | Waist | Accessory | Brown | 8 | 10 |
| `demo-suede-belt` | Suede Belt | Belts | Light | Year-round | Waist | Accessory | Tan | 5 | 20 |
| `demo-navy-belt` | Navy Belt | Belts | Light | Year-round | Waist | Accessory | Navy | 7 | 13 |
| `demo-ribbed-socks` | Ribbed Socks | Socks | Warm | Autumn | Feet | Accessory | Mustard | 11 | 5 |
| `demo-patterned-socks` | Patterned Socks | Socks | Warm | Autumn | Feet | Accessory | Fair Isle | 6 | 12 |
| `demo-striped-socks` | Striped Socks | Socks | Light | Year-round | Feet | Accessory | Multicolour | 9 | 7 |
| `demo-wool-socks` | Wool Socks | Socks | Warm | Autumn | Feet | Accessory | Grey | 13 | 6 |

## The four saved looks

| Look | Weather | Garments |
| --- | --- | --- |
| Office Monday | 16°C overcast | Crew Neck T-Shirt, Pleated Trousers, Leather Brogues, Leather Belt |
| Cold Commute | 8°C clear | Merino Crew Sweater, Slim Fit Jeans, Suede Trainers, Leather Biker Jacket, Striped Wool Scarf |
| Full Kit | 13°C clear | Crew Neck T-Shirt, Merino Crew Sweater, Cotton Field Jacket, Pleated Trousers, Court Sneakers, Cotton Cap, Wayfarer Sunglasses, Leather Belt, Pearl Necklace |
| Saturday Errands | 19°C clear | Heavyweight Hoodie, Relaxed Jeans, Court Sneakers, Cotton Cap |

## Rebuilding the folder

This table plus the cut-out steps below is what rebuilds `Mocks/`: one row per garment, one PNG per row, then the JSON that ties them together. The catalogue is also the classifier benchmark's answer key — a Debug build launched with `-classifierBenchmark` classifies all 39 PNGs against these names, categories, warmth, colours and body areas, and scores the model against them — so a row is not decoration. [`README.md`](../README.md) describes that run and the CSV it produces.

1. **Create the folder.** `Mocks/` and everything below it is gitignored, and must stay that way.

   ```bash
   mkdir -p Mocks/Garments
   ```

2. **Fetch one photo per row, from Unsplash Free only.** Search Unsplash for the row's garment name and category — "pleated trousers", "wayfarer sunglasses", "ribbed socks" — and take the photo from its Unsplash Free page, never from `plus.unsplash.com` or an Unsplash+ result. A garment alone on a plain, uncluttered background cuts out cleanest.

3. **Cut it out with the app's own request.** `VNGenerateForegroundInstanceMaskRequest`, the same Vision request [`GarmentSegmenter`](../FitCheck/Services/GarmentSegmenter.swift) runs on a real capture, so a seeded garment is indistinguishable from a photographed one downstream.

4. **Export the cut-out.** A PNG cut to the garment itself, transparent background, 400 px on its long side, named `<asset>.png` after the row's `asset` field and dropped in `Mocks/Garments/`.

5. **Rebuild `closet.json`.** One object per row, with the fields and values above. `asset` must match the PNG's filename, and each saved look references garments by `name`, so both have to be reproduced exactly or the look points at nothing.

6. **Rebuild the app** — `⌘R` in Xcode, or the `xcodebuild` command below. The build copies the restored folder into the bundle, so no project change is needed:

   ```bash
   xcodebuild -project FitCheck.xcodeproj -scheme FitCheck -destination 'generic/platform=iOS Simulator' build
   ```

7. **Launch with the flag.** The closet fills on an empty store only — a second `-seedDemo` launch adds nothing, so delete the app to seed again:

   ```bash
   xcrun simctl launch booted com.mxo01.FitCheck -uiTesting -seedDemo
   ```
