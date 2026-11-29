# KMshot

A tiny menu-bar screenshot tool for macOS 14+ (Shottr-like, far fewer features):

1. Select an area, either by clicking KMshot in the Dock or by pressing **⌘⇧2**.
2. You get **5 seconds** to open the menu or hover state you want captured.
3. The area is captured and **copied to the clipboard**.
4. An editor opens with **fat red arrows**, **freehand** and **text**.
5. **Closing the editor copies the annotated image**, ready to paste.

<p align="center"><img src="docs/sample.png" width="480" alt="Sample annotations"></p>

## Install

```bash
brew install sheikh-0/tap/kmshot
brew services start kmshot     # optional: start at login (quietly, in the menu bar)
ln -sfn "$(brew --prefix)/opt/kmshot/KMshot.app" ~/Applications/KMshot.app   # optional: Spotlight/Launchpad/Dock
open "$(brew --prefix)/opt/kmshot/KMshot.app"
```

Homebrew builds the app from source on your Mac, which needs the Xcode Command Line
Tools. The app is not notarized, and building it locally avoids Gatekeeper prompts.

The first capture asks for **Screen Recording** permission. Grant it, then quit and
relaunch KMshot. Each upgrade produces a new ad-hoc signature, so macOS asks again after
`brew upgrade`. Set `KMSHOT_SIGN_IDENTITY` to a stable signing identity when building
yourself to avoid this.

## Use

| Step | How |
|---|---|
| Start | Click KMshot in the Dock / Launchpad / Spotlight, press **⌘⇧2**, or use the menu-bar icon → *Capture Area* |
| Select | Drag. Esc / right-click / plain click cancels |
| Wait | Dashed red frame and a 5 s countdown. Focus goes back to your app, so you can open menus or hover. Press ⌘⇧2 again to capture immediately, or choose *Cancel Pending Capture* from the menu |
| Capture | Copied to the clipboard right away; the editor opens |
| Annotate | **A** arrow · **D** freehand · **T** text (click, type, Enter; Esc cancels) · **⌘Z** undo · **⌘C** copy without closing |
| Finish | Close it any way (red button, ⌘W, Esc, Return, *Copy & Close*). The annotated image goes to the clipboard and focus returns to your previous app |

The delay, hotkey, colours and sizes are constants in `Sources/Config.swift`. A selection
is limited to one display.

## Privacy

KMshot has no network code, telemetry or accounts. Captures exist only in memory and on
your clipboard.

## Build from source

```bash
./build.sh            # -> build/KMshot.app
./build.sh --install  # also copies to ~/Applications
./test.sh [out.png]   # geometry + render tests; optionally writes a sample render
```

## Support

None. I built this for myself and share it as-is. Issues are disabled. Fork it if you
want changes.

## License

[MIT](LICENSE)
