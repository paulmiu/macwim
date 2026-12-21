# Troubleshooting

**Settings disappeared.** Open macWim from Applications again, or rerun the Homebrew open command. Re-enable the menu bar icon under General.

**A shortcut opens the wrong app.** Check the shortcut in Applications and in other launchers. Only one utility should own a combination. In a terminal, also check General → Terminal shortcut exceptions. The letter grid uses physical ANSI key positions, which can differ on other keyboard layouts.

## Set up window control

In macWim → **General**, click **Grant Access…**. On macOS 27.3 or later, the two **+** buttons have different jobs.

1. **Add macWim.** In **Privacy & Security → System & App Protection Override**, click **+** at the bottom left. Select **macWim.app** under **Recently Requested**, or use **Choose App…** to locate your installed copy. If macWim is already listed, click its **ⓘ**.
2. **Add the apps macWim can control.** Select **Choose Apps** if prompted. Click the **second +** under **No Items** or the existing list. Add one app you assigned a shortcut to. Start with just that app to test it. **Override System Protections** grants much broader control of your Mac and access to your data.
3. **Check the list.** Make sure your target app appears and allow control for it. Click **Done** and confirm the grant if prompted. If macOS asks to **Remove** macWim, cancel. An empty list grants access to no apps.
4. **Test a shortcut outside your terminal.** In General, check **Enable app and Space shortcuts**. macWim checks access for two minutes and when you return. Click **Check Again** to refresh. Repeat step 2 for additional apps. If you chose **Ask First**, approve the temporary request when prompted and retry the shortcut.

On earlier versions of macOS, allow macWim in **Accessibility** or **Device Control and Data Access**. Builds made with an SDK older than 27.3 can only check general access.

**The permission prompt repeats.** Quit extra instances and check which copy you launched. Remove the obsolete entry in Privacy & Security, add the current app, authorize it and reopen macWim. Ad hoc signatures change with rebuilt code. Avoid sharing the same settings directory between development and installed copies at the same time.

**A different display changes.** Space navigation follows the mouse pointer. App shortcuts have their own target in General. For independent Spaces, check the macOS Mission Control option for separate Spaces per display. Auto-hide and Toggle visibility both hide an entire process. Use them carefully for apps with multiple windows.

**A Space jump or swipe fails.** Test numbered desktop Spaces with macOS gestures first. Check for another Space utility. Turn off instant swipes to isolate the gesture feature. Private APIs can change with a macOS update. Full-screen Spaces, modal dialogs and apps with custom window handling may behave differently.

**Back up or restore.** General → Preferences → Show in Finder reveals settings.json. Keep a private copy. Reload accepts supported settings and preserves the current enabled state. Import Desktop Settings replaces compatible shortcut settings with values from Tinycast.

**Uninstall.** Disable Open at login, restore the menu bar icon if necessary, then quit macWim. Remove the app or run `brew uninstall --formula paulmiu/macwim/macwim` for the Homebrew installation. Remove its Accessibility entry. To reset preferences, move the app's Application Support folder to a private backup while the app is closed.
