# Troubleshooting

**Settings disappeared.** Open macWim from Applications again, or rerun the Homebrew open command. Re-enable the menu bar icon under General.

**A shortcut opens the wrong app.** Check the shortcut in Applications and in other launchers. Only one utility should own a combination. In a terminal, also check General → Terminal shortcut exceptions. The letter grid uses physical ANSI key positions, which can differ on other keyboard layouts.

**Shortcuts are off and no permission prompt appears.** In macWim → General, click **Open System Settings…**. On macOS 27.3, go to **Privacy & Security → System & App Protection Override**. Click **+** and select **macWim.app**. If it’s missing, select **Choose App…** and locate your installed copy. Approve access for the apps you want to control. On earlier versions, look for **Accessibility** or **Device Control and Data Access**. Return to macWim and check **Enable app and Space shortcuts**. macWim checks for approval for two minutes and again when you return.

**The permission prompt repeats.** Quit extra instances and check which copy you launched. Remove the obsolete entry in Privacy & Security, add the current app, authorize it and reopen macWim. Ad hoc signatures change with rebuilt code. Avoid sharing the same settings directory between development and installed copies at the same time.

**A different display changes.** Space navigation follows the mouse pointer. App shortcuts have their own target in General. For independent Spaces, check the macOS Mission Control option for separate Spaces per display. Auto-hide and Toggle visibility both hide an entire process. Use them carefully for apps with multiple windows.

**A Space jump or swipe fails.** Test numbered desktop Spaces with macOS gestures first. Check for another Space utility. Turn off instant swipes to isolate the gesture feature. Private APIs can change with a macOS update. Full-screen Spaces, modal dialogs and apps with custom window handling may behave differently.

**Back up or restore.** General → Preferences → Show in Finder reveals settings.json. Keep a private copy. Reload accepts supported settings and preserves the current enabled state. Import Desktop Settings replaces compatible shortcut settings with values from Tinycast.

**Uninstall.** Disable Open at login, restore the menu bar icon if necessary, then quit macWim. Remove the app or run `brew uninstall --formula paulmiu/macwim/macwim` for the Homebrew installation. Remove its Accessibility entry. To reset preferences, move the app's Application Support folder to a private backup while the app is closed.
