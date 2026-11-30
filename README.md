# KMshot

A tiny menu-bar screenshot tool for macOS 14+ (Shottr-like, far fewer features):

1. Select an area, either by clicking KMshot in the Dock or by pressing **⌘⇧2**.
2. You get **5 seconds** to open the menu or hover state you want captured.
3. The area is captured and **copied to the clipboard**.
4. An editor opens with **fat red arrows**, **freehand** and **text**.
5. **Closing the editor copies the annotated image**, ready to paste.

<p align="center"><img src="docs/sample.png" width="480" alt="Sample annotations"></p>

- [Requirements](#requirements)
- [Install](#install)
  - [Option 1: Homebrew (recommended)](#option-1-homebrew-recommended)
  - [Option 2: Clone and build](#option-2-clone-and-build)
  - [Option 3: Source tarball, no git](#option-3-source-tarball-no-git)
  - [Option 4: Copy a built app to another Mac](#option-4-copy-a-built-app-to-another-mac)
- [After installing](#after-installing)
- [Updating](#updating)
- [Uninstalling](#uninstalling)
- [Use](#use)
- [Privacy](#privacy) · [Support](#support) · [License](#license)

## Requirements

- **macOS 14 Sonoma or later.** Built for Apple Silicon. Intel Macs should work since
  the build targets the local architecture, but this is untested.
- **Xcode Command Line Tools** for every install method that builds from source:
  ```bash
  xcode-select --install
  ```
- **Screen Recording permission**, which macOS asks for on the first capture. See
  [After installing](#after-installing).

No prebuilt download is provided. The app is not signed or notarized by Apple (that
requires a paid Developer ID), so a downloaded copy would be blocked by Gatekeeper.
An app built on the Mac it runs on is not blocked, so every method below builds locally.

## Install

### Option 1: Homebrew (recommended)

```bash
brew install sheikh-0/tap/kmshot && kmshot-setup
```

Homebrew fetches the tagged source, builds `KMshot.app` and keeps it in
`$(brew --prefix)/opt/kmshot/KMshot.app`. That path stays the same across upgrades.
`kmshot-setup` then:

1. links the app to `~/Applications/KMshot.app` and registers it with macOS, so
   Spotlight and Launchpad find it,
2. pins it in the Dock, right after Screenshot if that's in your Dock, otherwise at the end,
3. starts it at login with `brew services`, and (re)starts it now.

It's safe to run again, and you should rerun it after `brew upgrade`; steps already done
are skipped. Use `kmshot-setup --no-dock` or
`--no-login` to skip a step, and `kmshot-setup --undo` to reverse all three. Before each
change to the Dock it saves a backup to `~/Library/Application Support/KMshot/`.
Homebrew can't do these steps during `brew install`, because installs run in a sandbox
and never start services on their own, so they're a separate command.

To do the same steps by hand:

```bash
ln -sfn "$(brew --prefix)/opt/kmshot/KMshot.app" ~/Applications/KMshot.app
brew services start kmshot
# then drag ~/Applications/KMshot.app to the Dock
```

If you tap first (`brew tap sheikh-0/tap`, then `brew install kmshot`), recent Homebrew
versions may refuse to load the formula from an "untrusted tap". Run
`brew trust sheikh-0/tap` once, or install with the full name `sheikh-0/tap/kmshot`.

### Option 2: Clone and build

```bash
git clone https://github.com/sheikh-0/kmshot.git
cd kmshot
./build.sh --install           # builds build/KMshot.app and copies it to ~/Applications
open ~/Applications/KMshot.app
```

- `./build.sh` without `--install` builds `build/KMshot.app` only. You can run it from
  there or move it anywhere.
- `./test.sh` runs the geometry and render tests.
- To build a specific release, run `git checkout v1.0.0` before building.

### Option 3: Source tarball, no git

```bash
curl -L https://github.com/sheikh-0/kmshot/archive/refs/tags/v1.0.2.tar.gz | tar xz
cd kmshot-1.0.2
./build.sh --install
open ~/Applications/KMshot.app
```

Replace `v1.0.2` with any tag listed on the [tags page](https://github.com/sheikh-0/kmshot/tags).

### Option 4: Copy a built app to another Mac

You can build once (Option 2 or 3) and copy `KMshot.app` to another Mac running macOS 14+
on the same CPU architecture. Copies that arrive by AirDrop, download, or a messaging or
cloud app get quarantined, and macOS blocks the first launch. To allow it, either:

- open **System Settings → Privacy & Security**, scroll to the KMshot message and click
  **Open Anyway**, or
- remove the quarantine flag yourself, if you trust the copy:
  `xattr -dr com.apple.quarantine /path/to/KMshot.app`

Copies made with `cp`/`rsync` over SSH or from a USB disk usually aren't quarantined.

## After installing

**1. Grant Screen Recording.** On the first capture, macOS asks for permission. Allow it
under **System Settings → Privacy & Security → Screen & System Audio Recording**, then
quit KMshot (menu-bar icon → *Quit KMshot*) and launch it again.

**2. Put it in the Dock (optional).** For Homebrew installs, `kmshot-setup` already did
this. Otherwise, drag `KMshot.app` from `~/Applications` to the Dock. Clicking the Dock
icon starts a capture, like macOS's Screenshot app. Clicking it again while it's running
starts another.

**3. Start at login (optional).** For Homebrew installs, `kmshot-setup` already did this.
Otherwise, pick one of these:

| Install method | How |
|---|---|
| Homebrew | `brew services start kmshot` (done by `kmshot-setup`) |
| Any | System Settings → General → **Login Items** → **+** → choose `KMshot.app` |
| Any, from Terminal | `osascript -e 'tell application "System Events" to make login item at end with properties {path:"'"$HOME"'/Applications/KMshot.app", hidden:false}'` |

When KMshot starts at login it stays quiet in the menu bar and doesn't begin a capture.
Opening it any other way (Dock, Finder, Spotlight, `open`) starts one. To launch it
quietly by hand, run `open KMshot.app --args --background`.

**Keeping the permission across rebuilds (optional).** Builds are ad-hoc signed. Each
new build has a different signature, so macOS asks for Screen Recording permission again
after every rebuild or `brew upgrade`. To avoid this when building from source, sign with
a stable identity:

1. In **Keychain Access → Certificate Assistant → Create a Certificate…**, name it, for
   example, `KMshot Local`, set Identity Type to *Self-Signed Root* and Certificate Type
   to *Code Signing*.
2. Build with `KMSHOT_SIGN_IDENTITY="KMshot Local" ./build.sh --install`. If `codesign`
   reports the identity isn't trusted, open the certificate in Keychain Access and set
   **Trust → Code Signing** to *Always Trust*.

Homebrew builds always use ad-hoc signing.

## Updating

| Install method | How |
|---|---|
| Homebrew | `brew update && brew upgrade kmshot && kmshot-setup`. Rerunning `kmshot-setup` registers the new build and restarts the running app |
| Clone | `git pull && ./build.sh --install` (or `git checkout <tag>` first) |
| Tarball | Download the new tag's tarball and repeat Option 3 |

Unless you sign with a stable identity, grant Screen Recording again after updating.

## Uninstalling

```bash
# Homebrew
kmshot-setup --undo              # stops the login service, unpins from the Dock, removes the link
brew uninstall kmshot
brew untap sheikh-0/tap          # optional

# Clone / tarball / copied app
pkill -x KMshot; rm -rf ~/Applications/KMshot.app

# Any method: remove the permission entry, then unpin it from the Dock and Login Items
tccutil reset ScreenCapture io.github.sheikh-0.kmshot
```

## Use

| Step | How |
|---|---|
| Start | Click KMshot in the Dock / Launchpad / Spotlight, press **⌘⇧2**, or use the menu-bar icon → *Capture Area* |
| Select | Drag. Esc / right-click / plain click cancels |
| Wait | Dashed red frame and a 5 s countdown. Focus goes back to your app, so you can open menus or hover. Press ⌘⇧2 again to capture immediately, or choose *Cancel Pending Capture* from the menu |
| Capture | Copied to the clipboard right away; the editor opens |
| Annotate | **A** arrow · **D** freehand · **T** text (click, type, Enter; Esc cancels) · **⌘Z** undo · **⌘C** copy without closing |
| Finish | Close it any way (red button, ⌘W, Esc, Return, *Copy & Close*). The annotated image goes to the clipboard and focus returns to your previous app |

The delay, hotkey, colours and sizes are constants in `Sources/Config.swift`; rebuild to
apply changes. A selection is limited to one display. If another app already uses ⌘⇧2,
KMshot says so at launch. You can still capture from the Dock or the menu bar.

## Privacy

KMshot has no network code, telemetry or accounts. Captures exist only in memory and on
your clipboard.

## Support

None. I built this for myself and share it as-is. Issues are disabled. Fork it if you
want changes.

## License

[MIT](LICENSE)
