# macWim

**The hyperproductive window manager for macOS.**

Switch to your favorite app, jump from Space 1 to Space 5, or go right back to the Space you just left. One shortcut for each. You choose the keys.

[Install](#install) · [Try it](#switch-apps-and-spaces) · [App rules](#app-rules) · [Spaces](#spaces) · [Privacy](#privacy-and-permissions) · [Build and test](CONTRIBUTING.md)

![Illustrated shortcuts for switching to Notes, jumping to Space 5 and returning to Notes on Space 1](docs/media/switching.gif)

[Watch the 10-second demo](docs/media/switching.mp4) · [See the app settings](docs/media/applications.png)

## Install

macWim targets **macOS 26 or later**. The source build requires full Xcode with the macOS SDK. The generated Xcode project is included. XcodeGen is only needed to change the project structure.

### From source

Clone this repository or download its source archive. Run these commands in the project folder.

```sh
./script/package.sh local
open build/local
```

Expand the ZIP and move **macWim.app** to Applications. Open **General → Grant Access…** to [set up window control](docs/guide.md#set-up-window-control).

On macOS 27.3 or later, choose **+ → macWim.app → Override System Protections** for all current and future apps. Review the warnings before approving. This gives macWim control of your Mac, including access to personal data and keystrokes. For narrower access, use **Choose Apps**. Back in General, turn on **Enable app and Space shortcuts**.

Building locally uses an ad hoc signature. macOS may ask for access again after rebuilding.

### Homebrew

This repository doubles as a [custom tap](https://docs.brew.sh/Taps). The formula builds the app from source with Xcode. Use the repository URL you cloned if you maintain a fork.

```sh
brew tap paulmiu/macwim https://github.com/paulmiu/macwim.git
brew install --formula paulmiu/macwim/macwim
open "$(brew --prefix paulmiu/macwim/macwim)/macWim.app"
```

Use one installation at a time. If you hide the menu bar icon, open macWim again to reach Settings. It stays out of the Dock, even with Settings open.

## Switch apps and Spaces

In Settings, click **Record…** next to an app or Space and press the keys you want to use. Try the three shortcuts from the demo, or choose any free combinations.

| What you want to do | Where to record it | Example |
| --- | --- | --- |
| Go straight to Notes, launching it if needed | Applications → Notes | ⌃N |
| Jump straight to Space 5 | Spaces → Space 5 | ⌃5 |
| Return to the desktop you just left | Spaces → Last-used Space | ⌃↩ |

**⌃** means Control and **↩** means Return. The example uses five existing desktops with a browser window on the fifth. Space shortcuts act on the display under the pointer.

**Forgot which Space Safari is on?** Give Safari a shortcut in Applications and enable **Auto-switch**. If there’s no suitable window on your current desktops, macWim takes you to the Space where you last used Safari.

## App rules

Click a shortcut to change it. Delete clears it and Escape cancels recording. Assigned apps appear first. Use **Shortcuts only** to work on those apps, or hover over any ⓘ header for help.

| Setting | What happens |
| --- | --- |
| Toggle visibility | An initial press launches or focuses the app. Press again while its window has focus to hide the whole app. |
| Auto-hide | Switching Spaces on a display with an eligible window hides the whole app across displays. |
| Auto-move | Show the window on the target display. Turn this off to keep an existing window on its display. |
| Auto-switch | When no suitable window is available on the current desktops, visit the Space of the last used window. |
| Placement | Keep the usual size or use the left, right, top or bottom half, or fill the usable display area. |

macWim uses **native Hide**. It affects every window of that app instance. Clicking the desktop can bring Finder back. A new launch uses the target display. A running app with a closed window gets a reopen or new-window request where supported. Apps with multiple running processes can share a shortcut when they share a bundle identifier.

In **General**, target the display under the pointer or the one with the focused window. Set an optional **Extra shortcut modifier** to move an app to the pointer display for one activation. Existing shortcuts take precedence.

## Spaces

Jump to a numbered Space or move to the previous, next or last used Space. Prefer gestures? Enable **Instant trackpad swipes** to skip the sliding animation. Disable conflicting shortcuts in macOS or other utilities if a combination fails to register.

Auto-switch remembers recent window IDs in memory while macWim runs. With no history it uses system window order. For its own Space changes macWim can hide apps before the jump. For native switches it reacts when macOS reports the change.

<p>
  <a href="docs/media/general.png"><img src="docs/media/general.png" alt="General settings including terminal shortcut exceptions" width="48%"></a>
  <a href="docs/media/spaces.png"><img src="docs/media/spaces.png" alt="Spaces preferences with sample keyboard shortcuts" width="48%"></a>
</p>

**Compatibility.** Space switching and single-window focus use private macOS APIs, including SkyLight. An OS update can change those behaviors. Test your own display layout before relying on them. [Troubleshooting and removal](docs/guide.md)

## Terminal shortcuts

Choose **None**, **Selected shortcuts** or **All Ctrl+letter shortcuts**. The default leaves Ctrl+H, I, J, K, L, M, N and U to the terminal. Switching modes preserves your selection. Extra modifiers, digits and punctuation keep their macWim shortcuts.

This applies to Terminal, iTerm2, Ghostty, Warp, kitty, WezTerm, Alacritty, Hyper, Tabby and cmux. Editors with integrated terminals are unaffected.

### Using Terminal on two displays

1. In **Applications**, find Terminal and click **Record…**. Press an unused combination, for example **Control + T**.
2. Enable **Toggle visibility** and **Auto-move**. Choose **Bottom half** under Placement.
3. Put your pointer on a display and press the shortcut. Move the pointer to another display and press again to bring Terminal there. One more press while it has focus hides the app.

![Sample Terminal row with Toggle visibility, Auto-hide, Auto-move and Bottom half enabled in sequence](docs/media/terminal-setup.gif)

The demo also enables **Auto-hide** so Terminal disappears when you switch Spaces. If you assign **Control + C** to Calendar as shown, select **C** under **General → Terminal shortcut exceptions** so you can still interrupt commands. All shortcuts shown are examples.

[Watch the two-display example](docs/media/auto-move.mp4) · [Watch the setup](docs/media/terminal-setup.mp4)

## Privacy and permissions

macWim uses Accessibility to inspect, focus and position windows and invoke app menu commands. Shortcut registration uses system hotkeys. The optional swipe feature uses a gesture event tap. macWim has no account, analytics service or network client.

Settings live under `~/Library/Application Support/io.github.paulmiu.macwim/`. The file can identify installed apps and your keyboard shortcuts. Keep it private. When there is no settings file, macWim imports compatible Tinycast preferences if present and leaves the controls disabled. It does not import clipboard history.

## License and credits

[MIT](LICENSE). The Spaces driver incorporates [InstantSpaceSwitcher](https://github.com/jurplel/InstantSpaceSwitcher/tree/2b883a995d1c81fbc6d75704372a6a0b546bb1ff) by jurplel under its [MIT license](Vendor/ISS/InstantSpaceSwitcher-LICENSE.txt). Changes include gesture pacing, display targeting, batched jumps and a pre-swipe callback.

macWim began as a personal workflow using [Tinycast](https://github.com/abue-ammar/tinycast). This standalone app includes a settings importer. Tinycast is a separate project.
