# KMshot

A tiny menu-bar screenshot and screen-recording tool for macOS 14+ (Shottr-like, far fewer features).

**Screenshots**

1. Select an area, either by clicking KMshot in the Dock or by pressing **⇧⌘2**.
2. You get **5 seconds** (configurable) to open the menu or hover state you want captured.
3. The area is captured and **copied to the clipboard**.
4. An editor opens with **fat red arrows**, **freehand** and **text**.
5. **Closing the editor copies the annotated image**, ready to paste.

**Recordings** (to show a sequence of steps)

1. Press **⇧⌘1** (or right-click KMshot in the Dock → *Record Area*) and select an area.
2. After the same countdown, the area is recorded until you press **⇧⌘1** again, click
   **Stop**, or click KMshot in the Dock or menu bar.
3. The editor opens with a **clickable timeline**. Scrub to a moment and draw. Each
   annotation shows from that moment on, and you can drag its bar to change when it shows.
4. **Closing the editor saves it as GIF, MP4 or MOV** (your choice in Settings) and
   copies the file, ready to paste into Slack, Mail or Finder.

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
- [Settings](#settings)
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
curl -L https://github.com/sheikh-0/kmshot/archive/refs/tags/v2.0.1.tar.gz | tar xz
cd kmshot-2.0.0
./build.sh --install
open ~/Applications/KMshot.app
```

Replace `v2.0.1` with any tag listed on the [tags page](https://github.com/sheikh-0/kmshot/tags).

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
quit KMshot (menu-bar icon → *Quit KMshot*) and launch it again. Recording uses the same
permission.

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

### Screenshots

| Step | How |
|---|---|
| Start | Click KMshot in the Dock / Launchpad / Spotlight, press **⇧⌘2**, or use the menu-bar icon → *Capture Area* |
| Select | Drag. Esc / right-click / plain click cancels |
| Wait | Dashed red frame and a 5 s countdown. Focus goes back to your app, so you can open menus or hover. Press ⇧⌘2 again to capture immediately, or choose *Cancel Pending Capture* from the menu |
| Capture | Copied to the clipboard right away; the editor opens |
| Annotate | **A** arrow · **D** freehand · **T** text (click, type, Enter; Esc cancels) · **⌘Z** undo · **⌘C** copy without closing |
| Finish | Close it any way (red button, ⌘W, Esc, Return, *Copy & Close*). The annotated image goes to the clipboard and focus returns to your previous app |

### Recordings

| Step | How |
|---|---|
| Start | Press **⇧⌘1**, use the menu-bar icon → *Record Area*, or right-click KMshot in the Dock → *Record Area* |
| Select & wait | Same as screenshots. Press ⇧⌘1 during the countdown to start right away |
| Record | A red frame marks the area, with a **Stop** button and timer next to it. The mouse pointer is recorded; sound isn't. Recordings stop on their own after 10 minutes |
| Stop | Press ⇧⌘1 again, click **Stop**, click the red menu-bar icon, or click KMshot in the Dock |
| Annotate | Same tools as screenshots. **Space** plays/pauses, **← →** step one frame, click or drag the filmstrip to seek. An annotation starts at the playhead and lasts to the end. Its red bar under the filmstrip sets when it shows: drag the ends to trim it, drag the middle to move it, click it and press **⌫** to delete it |
| Finish | Close it any way (red button, ⌘W, Esc, Return, *Save … & Copy*). The recording is saved to the recordings folder and the file is copied, so it pastes as an attachment. **Discard** (⌘⌫) closes without saving |

GIFs are saved at 1× (normal, non-Retina) size and 12 fps, and stretches where nothing
changes are merged, so they stay small. MP4 and MOV keep full Retina resolution.

A selection is limited to one display. If another app already uses one of the shortcuts,
KMshot says so at launch. You can pick another in Settings or use the Dock or menu bar.

If you leave an editor open in the background and start a new capture, KMshot first
finishes that editor as if you'd closed it. Screenshots are copied, recordings saved.

## Settings

Open them from the menu-bar icon → *Settings…* (or right-click the Dock icon).

| Setting | Default |
|---|---|
| Delay before capture (screenshots and recordings), 0–30 s | 5 s |
| Screenshot shortcut | ⇧⌘2 |
| Recording shortcut | ⇧⌘1 (⇧⌘3/4/5 are macOS's own screenshot shortcuts) |
| Save recordings as | GIF |
| Save recordings to | `~/Movies/KMshot`. Unlike Desktop or Documents, this folder needs no extra macOS permission |

Colours, sizes, frame rates and limits are constants in `Sources/Config.swift`; rebuild
to change them.

## Privacy

KMshot has no network code, telemetry or accounts. Screenshots exist only in memory and
on your clipboard. Recordings are written to a temporary file while you edit, then saved
only to the folder you chose; discarded recordings are deleted.

## Security

- **No third-party code.** KMshot uses only Apple's system frameworks (AppKit,
  ScreenCaptureKit, AVFoundation, VideoToolbox, ImageIO, Carbon hotkeys). There are no
  packages, libraries or downloads at build or run time, so there are no dependencies to
  track for vulnerabilities. Apple patches the frameworks through macOS updates.
- **No network access.** No networking code, no telemetry, no update checks, no
  accounts. The only link it opens is System Settings, for the permission prompt.
- **Nothing exposed to other apps.** It registers no URL schemes, file types, services
  or AppleScript support. It never reads the clipboard; it only writes your capture to it.
- **Private temporary files.** While you edit, a recording lives in your per-user
  temporary folder, which other users on the Mac can't read. It is deleted when you save
  or discard, or at the next launch if KMshot crashed.
- **Hardened runtime.** The app is signed with the hardened runtime, so other software
  can't inject code into it to borrow its Screen Recording permission. The signature is
  ad hoc, not an Apple Developer ID, which is why macOS asks for the permission again
  after each upgrade.
- **Verified builds.** The Homebrew formula builds from the tagged source archive and
  checks it against a pinned SHA-256. `kmshot-setup` needs no `sudo` and only creates or
  removes its own symlink and Dock entry.
- **About 3,500 lines of Swift**, small enough to read before you run it.

## Support

None. I built this for myself and share it as-is. Issues are disabled. Fork it if you
want changes.

## License

[MIT](LICENSE)
