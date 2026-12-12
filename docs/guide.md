# Troubleshooting

**Settings disappeared.** Open macWim from Applications again, or rerun the Homebrew open command. Re-enable the menu bar icon under General.

**A shortcut opens the wrong app.** Check the shortcut in Applications and in other launchers. Only one utility should own a combination. In a terminal, also check General → Terminal shortcut exceptions. The letter grid uses physical ANSI key positions, which can differ on other keyboard layouts.

**The permission prompt repeats.** Quit extra instances and check which copy you launched. In System Settings → Privacy & Security, locate Accessibility (called Device Control and Data Access on some versions). Remove the obsolete entry, add the current app, authorize it and reopen macWim. Ad hoc signatures change with rebuilt code. Avoid sharing the same settings directory between development and installed copies at the same time.

**A different display changes.** Space navigation follows the mouse pointer. App shortcuts have their own target in General. For independent Spaces, check the macOS Mission Control option for separate Spaces per display. Auto-hide and Toggle visibility both hide an entire process. Use them carefully for apps with multiple windows.

**A Space jump or swipe fails.** Test numbered desktop Spaces with macOS gestures first. Check for another Space utility. Turn off instant swipes to isolate the gesture feature. Private APIs can change with a macOS update. Full-screen Spaces, modal dialogs and apps with custom window handling may behave differently.

**Back up or restore.** General → Preferences → Show in Finder reveals settings.json. Keep a private copy. Reload accepts supported settings and preserves the current enabled state. Import Desktop Settings replaces compatible shortcut settings with values from Tinycast.

**Uninstall.** Disable Open at login, restore the menu bar icon if necessary, then quit macWim. Remove the app or run `brew uninstall --formula paulmiu/macwim/macwim` for the Homebrew installation. Remove its Accessibility entry. To reset preferences, move the app's Application Support folder to a private backup while the app is closed.
