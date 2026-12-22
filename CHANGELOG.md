# macWim 1.1.0

## Window control on macOS 27.3

- Open **General → Grant Access…** to go straight to System Settings, even when macOS skips the permission prompt.
- Follow the built-in guide to set up **Override System Protections** for current and future apps, or expand the instructions for **Choose Apps** to limit access.
- Check **Window control** in General to see whether macWim can control all apps or only selected ones. macWim lists configured apps that still need access.
- Previously enabled shortcuts resume when macWim detects approval. It checks for two minutes after a request and again when you return to Settings. Use **Check Again** to refresh manually.

System-wide access gives macWim control of your Mac, including access to personal data and keystrokes. Review the [permission guide](https://github.com/paulmiu/macwim/blob/v1.1.0/docs/guide.md#set-up-window-control) before choosing.

Requires macOS 26 or later and full Xcode to build from source. Build with the macOS 27.3 SDK or later for per-app permission checks. Rebuilding a locally signed app may require renewed approval.

# macWim 1.0.0

- Switch apps with a shortcut, even when the app needs to launch first.
- Jump directly to a numbered Space, return to the last one or follow an app to its most recent window.
- Switch Spaces with instant trackpad swipes.
- Select a display, position windows by halves or maximize them, and override the target with a modifier.
- Configure automatic hiding, monitor movement and terminal shortcut exceptions.
- Find configured apps quickly and inspect settings through column tooltips.

Requires macOS 26 or later and Accessibility permission for window control. Native Hide affects all windows of an app instance. Some features rely on private APIs and may change with macOS updates.
