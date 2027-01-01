# Catalog and Steam image reads — 25 December 2026

Three repeated readings are removed from the core. The counts below come from the same tests, on the same synthetic data, run before each change and on the change itself. The first two start from `79084fbd`, the achievement icons from `7b08837f`.

| What is counted | Before | After | Test |
|---|---|---|---|
| Whole catalogs decoded for one favourite, 500 games | 6 | 4 | `CatalogDecodeCountTests` |
| Images encoded for 100 requests of a Steam image already in the cache | 100 | 0 | `SteamImageCacheTests` |
| Images encoded for 100 requests of an achievement icon already in the cache | 100 | 0 | `SteamImageCacheTests` |

## Catalog

`CatalogStore.currentCatalog` decoded `catalog.json.bak` on every reading, only to fill `invalidCatalog(backupAvailable:)`. A favourite reads the catalog twice (the load, then the save), so its backup was decoded twice for nothing.

The backup is still read each time, because a missing or unsafe one changes the answer. It is decoded only when the main file is missing or unreadable, and the error is the same as before.

The four remaining readings are the load, the save's own reading, the encoded bytes and the staged file. The last three protect the write and stay.

## Steam images

`SteamMetadataService.image` resized and encoded the cached file as PNG to learn whether it was an image, then dropped the result. It now reads the header with `ImageHeader`. The cached file was decoded when it was downloaded, and is written whole or not at all.

The rest is unchanged: a file older than a week is asked again, the old one is kept while offline, and bytes that are not an image are downloaded again.

## Achievement icons

`SteamMetadataService.achievementIcon` did the same with its cached icon, at each request. A second change, compared with the first one (`7b08837f`), makes it read the header too.

An icon differs from the other images: it is kept as Steam sent it, not rewritten as PNG. If `ImageHeader` does not know its format, the icon is still decoded, as before. Without that, it would be downloaded at each request and missing offline.

## Limits

- These are counts, not times. No duration was measured in the app, on a real library or on Windows and Linux.
- A cached PNG whose header is sound but whose pixels are damaged is no longer noticed before its week is over.
- An achievement icon has no age limit, so one damaged that way stays until its file is removed.
