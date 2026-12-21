# Troubleshooting

**Settings disappeared.** Open macWim from Applications again, or rerun the Homebrew open command. Re-enable the menu bar icon under General.

**A shortcut opens the wrong app.** Check the shortcut in Applications and in other launchers. Only one utility should own a combination. In a terminal, also check General → Terminal shortcut exceptions. The letter grid uses physical ANSI key positions, which can differ on other keyboard layouts.

## Set up window control

On macOS 27.3 or later, **General → Grant Access…** requests access to all apps. One approval covers current and future apps. The override lets macWim control your entire Mac, access personal data and monitor keystrokes. Review [Apple’s explanation of the permission](https://support.apple.com/en-us/149699) before deciding.

1. In **Privacy & Security → System & App Protection Override**, click **+** at the bottom left. Select **macWim.app** under **Recently Requested**, or use **Choose App…** to locate your installed copy.
2. Select **Override System Protections** on the left. Read each warning and click **OK** for each permission you accept.
3. If you agree to all permissions, click **Allow System & App Protection Override** and authenticate. If you already see **Control your entire Mac and all apps** beside macWim, you can skip setup.
4. Return to General and turn on **Enable app and Space shortcuts**. macWim checks for approval for two minutes and when you return. **Window control → All apps** confirms system-wide access.

**Prefer selected apps?** Expand the selected-app instructions in General. In System Settings, choose **Choose Apps** or click **ⓘ** next to an existing macWim entry. Click **+** under the list, Command-click the apps you want and click **Add**. Choose **Always** for ongoing access or **Ask First** for temporary access. Check that the apps are listed before clicking **Done**. If prompted to remove macWim, cancel and check your selections.

On earlier versions of macOS, allow macWim in **Accessibility** or **Device Control and Data Access**. Builds made with an SDK older than 27.3 can only check general access.

**The permission prompt repeats.** Quit extra instances and check which copy you launched. Remove the obsolete entry in Privacy & Security, add the current app, authorize it and reopen macWim. Ad hoc signatures change with rebuilt code. Avoid sharing the same settings directory between development and installed copies at the same time.

**A different display changes.** Space navigation follows the mouse pointer. App shortcuts have their own target in General. For independent Spaces, check the macOS Mission Control option for separate Spaces per display. Auto-hide and Toggle visibility both hide an entire process. Use them carefully for apps with multiple windows.

**A Space jump or swipe fails.** Test numbered desktop Spaces with macOS gestures first. Check for another Space utility. Turn off instant swipes to isolate the gesture feature. Private APIs can change with a macOS update. Full-screen Spaces, modal dialogs and apps with custom window handling may behave differently.

**Back up or restore.** General → Preferences → Show in Finder reveals settings.json. Keep a private copy. Reload accepts supported settings and preserves the current enabled state. Import Desktop Settings replaces compatible shortcut settings with values from Tinycast.

**Uninstall.** Disable Open at login, restore the menu bar icon if necessary, then quit macWim. Remove the app or run `brew uninstall --formula paulmiu/macwim/macwim` for the Homebrew installation. Remove its Accessibility entry. To reset preferences, move the app's Application Support folder to a private backup while the app is closed.
