# MoleUI — native macOS interface for Mole CLI

MoleUI is an unofficial SwiftUI interface for the open-source
[Mole](https://github.com/tw93/Mole) command line tool. It does not replace the
official Mole Mac app and does not ship any of its code or branding.

The UI lives entirely in `macos/`; the upstream CLI files stay untouched. That
keeps `git merge upstream/main` (or a stable release tag) as small as possible.

## Requirements

- macOS 14 or newer
- Xcode command line tools (Swift 5.10 / SwiftUI)
- Go 1.26+ (only needed while building the bundled CLI helpers)

## Build and open

```sh
./macos/scripts/build-app.sh
open macos/build/MoleUI.app
```

The script builds Mole's existing Go helpers (`status-go`, `analyze-go`), builds
the SwiftUI target, embeds the CLI files under
`Contents/Resources/MoleCLI`, and ad-hoc signs the result for local use.

For distribution, provide your Developer ID identity:

```sh
MOLEUI_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
  ./macos/scripts/build-app.sh
```

The build uses hardened runtime in that case. Notarization and a Developer ID
certificate are still required for distribution outside your own Mac.

## What works

- **System overview** — live `mo status --watch --interval 2s` JSON stream:
  health score, CPU, memory, disk, network, battery and top processes.
- **Disk space** — `mo analyze --json <folder>` with size bars, folder drill-down
  and large-file list. Double-click behaviour is provided by row clicks.
- **Activity** — `mo history --json --limit 100` sessions plus recent Trash
  entries.
- **Clean and tools** — runs the read-only previews (`clean --dry-run`,
  `optimize --dry-run`, `purge --dry-run`, `installer --dry-run`,
  `slim --dry-run`) in a native log console. Actual write operations open a
  `.command` in Terminal so Mole's own confirmation and sudo flow stay intact.

The app never calls `mo update` and never tries to replace the user's Mole
installation. The bundled CLI is the fork's own copy.

## Upstream sync

This fork keeps `main` as a clean mirror of `tw93/Mole`; all MoleUI work lives
on the `moleui` branch. That lets the fork pull upstream updates without mixing
them with UI commits. Keep new UI files in `macos/`.

If the `upstream` remote is not configured yet:

```sh
git remote add upstream https://github.com/tw93/Mole.git
git fetch upstream --tags
```

Sync `main`, replay the UI commits on top of it, and rebuild:

```sh
git switch main
git merge --ff-only upstream/main
git push origin main
git switch moleui
git rebase main
git push --force-with-lease origin moleui
./macos/scripts/build-app.sh
```

To pin a reviewed upstream release, replace `upstream/main` with that release
tag. Resolve any rebase conflicts on `moleui` before pushing. The lease-protected
force push applies only to `moleui`; never force-push `main`.

The integration reads only these existing machine-readable interfaces:

- `mo status --watch --interval 2s` (NDJSON)
- `mo analyze --json -- <folder>`
- `mo history --json --limit 100`

If upstream changes one of those fields, update the corresponding small
`Decodable` model in `Sources/MoleUI/Models/`. Missing JSON fields are optional
and are shown as `—`; unknown fields are ignored by `Codable`.

## Design boundaries

- Non-sandboxed, like any tool that needs to inspect arbitrary user folders.
  The app does not request Full Disk Access itself; grant it in System Settings
  if the bundled CLI needs to scan protected locations.
- `status --watch` is a single long-lived child process. Quit the app to stop it.
- Write commands intentionally stay in Terminal. A future GUI write flow should
  add a structured CLI plan/approval protocol instead of parsing ANSI text.
- This is not the official Mole Mac app. See the root `TRADEMARK.md`; use a
  distinct product name and logo for any public distribution.
