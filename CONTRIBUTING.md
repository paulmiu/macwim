# Contributing to macWim

Build with full Xcode and its macOS SDK. The deployment target is macOS 26. The Swift targets use Swift 6 with complete concurrency checking. The included project is generated from project.yml with XcodeGen.

```sh
./script/test.sh
./script/build_and_run.sh --build
```

The first command runs the standalone model tests. The second compiles without launching. To try the app, quit any installed copy and run `./script/build_and_run.sh --verify`. The run script stops processes named macWim and launches the local build. Local builds share the installed app's preferences. Use a separate macOS account for isolated testing.

After changing project structure, run `xcodegen generate` and include the generated project. Keep the two license notices in the built app. Test the smallest relevant scenario, then check the following for changes that touch window handling.

- Test one and two displays, a hidden app and a running app with a closed window.
- Check keyboard focus, the window behind the target and the other display.
- Exercise shortcut registration at startup, after editing a binding and after switching to a terminal.
- Check native Space changes separately from macWim shortcuts and trackpad gestures.

Use a sample configuration for screenshots and reports. Remove names, home paths, window titles, signing details, workspaces and other identifying details before sharing. Never attach a real settings file. Inspect your commit author, committer and signature before pushing. [GitHub email privacy](https://docs.github.com/en/account-and-profile/how-tos/email-preferences/setting-your-commit-email-address) explains how to use a no-reply address.

For a suspected vulnerability, use private vulnerability reporting if available. Keep sensitive details out of public issues.
