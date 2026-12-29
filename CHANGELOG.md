# Changelog

## 2026-12-29 - Syncing leaves a checkout on master alone

- **Fixed:** if another worktree had `master` checked out, publishing moved `master` underneath it, so `catalogue.json` showed there as a change that would undo the update. Publishing now leaves local `master` alone in that case. Run `git pull` there to catch up.

## 2026-12-29 - Album track listings

- **Added:** tap the "N tracks" badge on an album to see its tracks, with disc headings and durations, so you can check an album is complete. Lists are built when opened, so search speed isn't affected.
- Tracks in disc subfolders (`Album\Disc 1\`) are included. If a track has no disc tag, the number comes from the subfolder name.
- **Fixed:** accented letters and curly quotes in names and summaries were garbled, because sqlite's UTF-8 output was read in the wrong code page.
- Only `export-catalogue.ps1` (used by the scheduled task) exports tracks so far. The API exporter and the plugin don't, and their albums simply show no badge.
- `catalogue.json` grows from about 2 MB to 8 MB (0.3 MB to 0.6 MB compressed for download).

## 2026-12-29 - Scheduled export no longer depends on the checked-out branch

- **Fixed:** the live site had shown 2026-10-04 data. The scheduled task ran the copy of `export-catalogue.ps1` in the development checkout, which was still on `feature/music-track-listings` without the 2026-10-04 publish fix, so updates kept landing on that unpushed branch.
- **Added:** `scheduled-export.ps1`, run from a dedicated worktree. It updates to `origin/master`, runs the exporter, logs to `%LOCALAPPDATA%\JFCatalogue\export.log` and passes on the exit code.
- **Added:** `tests/scheduled-export.tests.ps1`, covering the feature-branch case, self-update and failures.

## 2026-11-08 - Jellyfin plugin

- **Added:** `plugin/`, the **JF Catalogue** Jellyfin plugin. The server itself serves the offline catalogue app at a private link (`/JFCatalogue/<secret>/`). There is no GitHub, PowerShell or scheduled task to set up, so other people can use it.
- **Settings page** in the Jellyfin dashboard: title, content types, which libraries, whether to include plot summaries and cast, link on/off, new link (revokes the old one), and Save and rebuild with item counts.
- Rebuilds daily through a Jellyfin scheduled task ("Rebuild JF Catalogue"), so failures show in Scheduled Tasks and the server log. If nothing is selected, the rebuild fails with a clear message instead of publishing an empty catalogue. The timestamp is kept when nothing changed. `catalogue.json` is served with an ETag, so phones revalidate cheaply (304).
- The page, service worker, manifest and icons are embedded from the repo's own site files, so there's one copy of the web app.
- **Distribution:** `plugin/manifest.json` is a Jellyfin plugin repository. `.github/workflows/plugin.yml` builds for Jellyfin 12.x (.NET 10) and 10.11 (.NET 9) on every change, and on a `plugin-v*` tag publishes a release and updates the manifest.
- **Tested against real Jellyfin servers in Docker (12.4.0 and 10.11.11)** with a generated test library (real H.264/MP3 files, NFO metadata):
  - plugin loads and builds the catalogue
  - all endpoints work: trailing-slash redirect, 404 for a wrong key or unknown file, 401 for rebuild without admin, ETag gives 304
  - library filter and content-type toggles work, and the title is HTML/JSON-escaped
  - the dashboard settings page works end to end in Chromium
  - with the Jellyfin server stopped, the installed app still opens and searches from the saved copy
  - installing from a plugin repository gave each server the right build
  - the output is identical to `export-catalogue-api.ps1`, which was also run against the real 12.4 server for the first time
- Not supported: Jellyfin 10.10 and older (different scheduled-task API).

## 2026-11-08 - Offline, installable phone app

- **Added:** the site is now an installable web app that works with no signal. `sw.js` (service worker) keeps the page and `catalogue.json` on the phone. The catalogue is network-first with a 4-second timeout, falling back to the saved copy, so weak shop signal doesn't leave a blank screen. A yellow banner shows when the saved copy is in use and when it was exported.
- Added `manifest.webmanifest` and icons (`icons/`, PNGs whitelisted in `.gitignore`), with an **Install app** button on Android/Chrome and **Use offline** instructions on iPhone.
- The app is now called **JF Catalogue** (page title, header, home-screen name), with "for Jellyfin" used only to describe what it works with, and an unaffiliated note in the README. This avoids looking like an official Jellyfin product.
- `qr.html` now builds the QR code for whatever URL it's served from, instead of a hardcoded GitHub Pages address, so copies of the site work too.
- Tested in Chromium with phone emulation, served under `/jellyfin-catalogue/` as on GitHub Pages: installable (no installability errors). With the network offline, all 1217 movies render and search works. A 9-second catalogue response falls back to the saved copy at about 4.5s. Not yet tried on a real phone.

## 2026-11-08 - API-based exporter (works on any Jellyfin install)

- **Added:** `export-catalogue-api.ps1` reads the library over the Jellyfin REST API with an API key, instead of querying the server's SQLite database. Jellyfin upgrades that change the internal schema (as 10.9 did on 2026-07-28) no longer break the export. It runs on Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux/macOS), against local, Docker, NAS or remote servers, with no `sqlite3.exe` or DB file access.
- Configured by parameter, environment variable (`JELLYFIN_URL`, `JELLYFIN_API_KEY`) or a gitignored `catalogue.config.json`. Optional `-UserId` and `-Library` filters.
- **Fails loudly:** exits 1 on any error with a specific message (bad key, server unreachable, unknown library, git failure). Exits 2 and leaves `catalogue.json` untouched if any category drops by more than 20% (`-MaxDropPercent`, override with `-Force`). Writes via a temp file.
- When nothing changed, the previous `updated` timestamp is kept so the file is byte-identical and no commit is made. Previously every run committed, because the timestamp always changed.
- TV episode counts now exclude missing (virtual) episodes, so they count files you actually have.
- Extracted the git plumbing publish step into `publish-catalogue.ps1`, shared by both exporters (`-Publish` on the API exporter). Behaviour unchanged.
- Tested against a mock Jellyfin server generated from the current `catalogue.json`: output matched the existing catalogue item-for-item (1217 movies, 99 series, 1497 albums), with paging, null-field omission, virtual items and library filters exercised. Publishing tested in a throwaway repo with a feature branch checked out. Not yet run against the real server, and not yet run on Windows PowerShell 5.1.
- README updated for the new setup, and library counts refreshed.

## 2026-10-04 - Catalogue updates reach the live site again

- **Fixed:** the GitHub Pages site had shown the 2026-07-28 catalogue ever since. `export-catalogue.ps1` committed `catalogue.json` on whatever branch was checked out, then ran `git push origin master`. With `feature/music-track-listings` checked out, every daily update (30+ commits) landed on that unpushed branch, and the push sent nothing.
- The export now commits `catalogue.json` straight onto master with git plumbing (temporary index, `commit-tree`, push of the new commit to `refs/heads/master`), whichever branch is checked out. The working tree and real index are left alone. It builds on the newer of local/remote master. Local master is fast-forwarded only if it has no commits of its own. Fetch or push failures now throw instead of passing silently.
- Tested in a throwaway repo: with a feature branch checked out, the commit lands on master and the feature branch and its uncommitted changes are untouched. An unchanged catalogue makes no commit. With master checked out, the working tree stays clean.

## 2026-03-01 — Initial release

- Created `export-catalogue.ps1` — reads Jellyfin `library.db` via bundled `sqlite3.exe`
- Extracts 800 movies, 76 TV series, 1295 music albums
- Created `index.html` — mobile-first dark-themed catalogue with:
  - Movies / TV / Music tabs with counts
  - Instant search (title, artist, genre)
  - A-Z and Year sort toggle
  - Card layout with cert, rating, runtime, resolution, episode count badges
  - Truncated overview text for movies and TV
- Added `qr.html` — QR code page for quick phone access
- Set up Windows Scheduled Task `JellyfinCatalogueExport` — runs daily at 06:00
- Enabled GitHub Pages on `master` branch
- Fixed PS5.1 single-element array collapse for genres (`,@()` trick + JS `Array.isArray()` guard)
- Filtered blank-name music albums; cleaned pipe-separated `AlbumArtists` to first artist
