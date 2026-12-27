# VaultBoard 🔒

**An offline-first, local-only Kanban board for the desktop.**

VaultBoard is a modern task board inspired by Trello, built with one rule: your
tasks never leave your machine. No account, no cloud — everything is stored
locally and persists across restarts.

Built with Flutter (Material 3, dark theme) for **Linux** and **Windows**.

## Features

- **Multiple boards** with a collapsible sidebar — create, switch, rename,
  delete, each with its own accent color.
- **Unlimited lists per board** — rename, delete, clear completed cards, and
  reorder by dragging the list header or via the *Move left / Move right* menu.
- **Rich cards** — title, description, creation date, color-coded priority
  (High / Medium / Low) and a completion toggle.
- **Full drag-and-drop** — move cards between lists or reorder within a list,
  with live insertion indicators.
- **Instant local search** — filter cards across the whole board as you type;
  non-matching cards dim so drag-and-drop keeps working mid-search.
- **Live stats** — a completion meter in the board header shows done/total and
  percentage at a glance.
- **Responsive workspace** — lists share the available width and wrap into full
  rows in smaller windows. Long lists scroll independently; the sidebar compacts
  automatically. The initial window size follows your display's usable area.
- **Board menu** — right-click a board in the sidebar to rename or delete it, also
  when the sidebar is compact.
- **Built-in updates** — VaultBoard tells you when a new version is out and can
  install it for you.
- **Portable save files** — use **Save file** at the bottom of the sidebar (the
  save icon in compact mode) to export every board to a `.vaultboard` file or
  import one. Imports preview board names and counts, then add independent copies
  without overwriting existing boards. Cards, descriptions, priorities,
  completion, colors, dates, and ordering are preserved. Save files are readable
  JSON, stay local, and support up to 20 MB.

## Install

Prebuilt packages are attached to every [GitHub release](../../releases).

### Debian / Ubuntu / Mint

```bash
sudo apt install ./vaultboard_<version>_amd64.deb
```

### Fedora / RHEL / openSUSE

```bash
sudo dnf install ./vaultboard-<version>-1.x86_64.rpm
```

### Arch / Manjaro / EndeavourOS

```bash
sudo pacman -U ./vaultboard-<version>-1-x86_64.pkg.tar.zst
```

Or build from source with the provided PKGBUILD:

```bash
cd packaging/arch
makepkg -si
```

### Portable Linux (any distro)

```bash
mkdir -p ~/apps/vaultboard
tar -xzf vaultboard-<version>-linux-x86_64.tar.gz -C ~/apps/vaultboard
~/apps/vaultboard/vaultboard
```

All Linux packages install the app to `/usr/lib/vaultboard`, a `vaultboard`
launcher in `/usr/bin`, and desktop integration (`.desktop` entry, icon and
AppStream metadata) so VaultBoard shows up in your application menu.

### Windows

Download `vaultboard-<version>-windows-x64.zip` from the releases page,
extract it anywhere and run `vaultboard.exe`.

## Updates

Published builds ask GitHub for the latest release when they start. This is the
only time VaultBoard uses the network, and nothing about you or your boards is
sent. Turn it off with the version button at the bottom of the sidebar.

- **Windows zip and portable Linux tarball:** choose **Download update**, then
  **Restart and update**. The download is checked against the SHA-256 published
  with the release. If installing fails, the previous version is put back.
- **`.deb`, `.rpm` and pacman packages:** VaultBoard links to the download page.
  Install the new package the same way as the first one.

Builds you compile yourself do not check for updates. Versions released before
this feature need one last manual update.

## Where is my data?

Everything lives in a single local Hive database:

- **Linux:** `~/Documents/VaultBoard/`
- **Windows:** `%USERPROFILE%\Documents\VaultBoard\`

If VaultBoard finds data it cannot read, it keeps the original in that folder and
tells you where.

Back up that folder, or use **Save file → Export save file** to create a portable
backup. Restore it with **Save file → Import save file → Import boards**.

## Development

Requires the [Flutter SDK](https://docs.flutter.dev/get-started/install)
(stable channel) with desktop support enabled.

```bash
flutter pub get
flutter run -d linux      # or -d windows
flutter analyze
flutter test
flutter test integration_test/app_test.dart -d windows  # visible app checks
```

The Windows integration checks use a temporary vault, exercise resizing,
dragging, search, list/card creation, and save-file round-trips, and capture PNGs
in `build/verification/`. File selections are supplied by a test stub; normal
builds use native file dialogs. Your personal vault is not used by the tests.

### Building distro packages locally

The packaging script produces `.deb`, `.rpm`, pacman `.pkg.tar.zst` and a
portable tarball in `dist/`:

```bash
# one-time: gem install fpm   (plus `rpm` for the .rpm target)
bash packaging/linux/build_packages.sh
```

### Project layout

```
lib/
├── main.dart              # Entry point, Hive init, app shell
├── theme.dart             # Dark "vault" theme + desktop scroll behavior
├── models/models.dart     # Board / KanbanList / KanbanCard (+ JSON)
├── data/storage.dart      # Hive persistence layer
├── data/updater.dart      # Finds, verifies and installs new releases
├── providers/providers.dart  # Riverpod state (boards, selection, search, stats)
├── screens/               # Home (sidebar + canvas) and startup error
└── widgets/               # Sidebar, board canvas, columns, cards, dialogs
packaging/
├── linux/                 # .desktop, icon, metainfo, build_packages.sh
└── arch/PKGBUILD          # Source build for Arch Linux
.github/workflows/
├── ci.yml                 # Dev branches & PRs: analyze, test, build artifacts
└── release.yml            # main: build all packages, publish GitHub release
```

## CI / CD

- **`CI`** runs on every push to any branch except `main` (and on PRs to
  `main`): analyze + tests, then uploads Linux and Windows dev bundles as
  workflow artifacts.
- **`Release`** runs on every push to `main`: analyze + tests, then builds the `.deb`, `.rpm`,
  pacman package, portable tarball and Windows zip, then publishes a GitHub
  release tagged `v<version>` from `pubspec.yaml`. Bump `version:` in
  `pubspec.yaml` before merging to main for a clean tag; pushing `main` again
  without a bump releases under `v<version>-build.<run>` so every push still
  gets its own release.

## License

[MIT](LICENSE)
