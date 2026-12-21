import AppKit
import SwiftUI

struct PreferencesView: View {
  @Bindable var state: MacWimState

  var body: some View {
    TabView(selection: $state.preferencesTab) {
      Tab("General", systemImage: "gearshape", value: MacWimState.PreferencesTab.general) {
        general
      }
      Tab("Applications", systemImage: "macwindow", value: MacWimState.PreferencesTab.applications) {
        ApplicationsView(state: state)
      }
      Tab("Spaces", systemImage: "rectangle.split.3x1", value: MacWimState.PreferencesTab.spaces) {
        spaces
      }
    }
    .alert(
      "macWim",
      isPresented: Binding(
        get: { state.message != nil }, set: { if !$0 { state.message = nil } })
    ) {
      Button("OK", role: .cancel) { state.message = nil }
    } message: {
      Text(state.message ?? "")
    }
  }

  private var general: some View {
    Form {
      Section("Controls") {
        if state.access.needsSetup {
          WindowAccessGuide(state: state)
        } else if state.access.allApplications == true {
          LabeledContent("Window control") {
            Label("All apps", systemImage: "checkmark.circle.fill")
          }
        } else if state.access.allApplications == false {
          DisclosureGroup("Window control · Selected apps") {
            WindowAccessGuide(state: state)
          }
        }
        Toggle(
          "Enable app and Space shortcuts",
          isOn: Binding(
            get: { state.access.granted ? state.running : state.settings.enabled },
            set: { state.setEnabled($0) }))
        Picker(
          "Target display for app shortcuts",
          selection: Binding(
            get: { state.settings.displayTarget },
            set: { target in state.update { $0.displayTarget = target } })
        ) {
          Text("Mouse pointer").tag(DisplayTarget.mousePointer)
          Text("Focused window, then mouse pointer").tag(DisplayTarget.focusedWindow)
        }
      }
      Section {
        Picker(
          "Extra shortcut modifier",
          selection: Binding(
            get: { state.settings.pointerModifier },
            set: { modifier in state.update { $0.pointerModifier = modifier } })
        ) {
          Text("Off").tag(nil as ShortcutModifier?)
          ForEach(ShortcutModifier.allCases, id: \.self) { modifier in
            Text(modifier.rawValue.capitalized).tag(Optional(modifier))
          }
        }
        if !state.unavailablePointerShortcuts.isEmpty {
          Text("Override unavailable for \(state.unavailablePointerShortcuts.joined(separator: ", ")).")
            .foregroundStyle(.secondary)
        }
      } header: {
        Text("Pointer display override")
      } footer: {
        Text("Add the modifier to an app shortcut to show its window on the display under the pointer. Existing shortcuts take priority.")
      }
      terminalShortcuts
      Section("Menu Bar & Login") {
        Toggle(
          "Show in menu bar",
          isOn: Binding(
            get: { state.settings.showsMenuBar },
            set: { visible in state.update { $0.showsMenuBar = visible } }))
        Toggle(
          "Open at login", isOn: Binding(get: { state.loginEnabled }, set: { state.setLogin($0) }))
        if !state.settings.showsMenuBar {
          Text("Open macWim from Spotlight or Applications to return to these settings.")
            .foregroundStyle(.secondary)
        }
      }
      Section("Preferences") {
        LabeledContent("Tinycast") {
          Button("Import Desktop Settings") { state.importTinycast() }
        }
        LabeledContent("settings.json") {
          HStack {
            Button("Show in Finder") { state.revealSettingsFile() }
            Button("Reload") { state.reloadSettings() }
          }
        }
      }
    }
    .formStyle(.grouped)
  }

  private var terminalShortcuts: some View {
    Section {
      Picker(
        "Pass through to terminal",
        selection: Binding(
          get: { state.settings.terminalExceptions.mode },
          set: { mode in state.update { $0.terminalExceptions.mode = mode } })
      ) {
        Text("None").tag(TerminalShortcuts.Mode.none)
        Text("Selected shortcuts").tag(TerminalShortcuts.Mode.selected)
        Text("All Ctrl+letter shortcuts").tag(TerminalShortcuts.Mode.all)
      }
      if state.settings.terminalExceptions.mode == .selected {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 13), spacing: 6) {
          ForEach(TerminalShortcuts.letters, id: \.name) { letter in
            Toggle(isOn: terminalLetter(letter.name)) {
              Text(letter.name)
                .monospaced()
                .fontWeight(state.settings.terminalExceptions.selected.contains(letter.name) ? .bold : .regular)
                .frame(maxWidth: .infinity)
            }
            .toggleStyle(.button)
            .accessibilityLabel("Control \(letter.name)")
            .help("Pass Ctrl+\(letter.name) through to terminal apps")
          }
        }
        .padding(.vertical, 4)
      }
    } header: {
      Text("Terminal shortcut exceptions")
    } footer: {
      switch state.settings.terminalExceptions.mode {
      case .none:
        Text("All macWim shortcuts stay active in terminal apps.")
      case .selected:
        Text("The focused terminal receives Ctrl plus any highlighted letter. Shortcuts with extra modifiers stay active in macWim.")
      case .all:
        Text("The focused terminal receives Ctrl+A through Ctrl+Z. Shortcuts with extra modifiers stay active in macWim.")
      }
    }
  }

  private func terminalLetter(_ letter: String) -> Binding<Bool> {
    Binding(
      get: { state.settings.terminalExceptions.selected.contains(letter) },
      set: { selected in
        state.update { settings in
          if selected {
            settings.terminalExceptions.selected.insert(letter)
          } else {
            settings.terminalExceptions.selected.remove(letter)
          }
        }
      })
  }

  private var spaces: some View {
    Form {
      Section {
        Toggle(
          "Instant trackpad swipes",
          isOn: Binding(
            get: { state.settings.instantSwipes },
            set: { enabled in state.update { $0.instantSwipes = enabled } }))
      } footer: {
        Text("Space shortcuts act on the display under the pointer.")
      }
      Section("Shortcuts") {
        ForEach(Configuration.spaceCommands, id: \.self) { command in
          LabeledContent(MacWimState.spaceTitle(command)) {
            ShortcutButton(
              state: state, action: "space:" + command, chord: state.settings.spaces[command])
          }
        }
      }
    }
    .formStyle(.grouped)
    .onDisappear { state.finishRecording() }
  }
}

struct ShortcutButton: View {
  let state: MacWimState
  let action: String
  let chord: Chord?

  var body: some View {
    Button(state.recording == action ? "Press shortcut…" : chord?.title ?? "Record…") {
      if state.recording == action { state.finishRecording() } else { state.beginRecording(action) }
    }
    .font(.system(.body, design: .monospaced))
    .help("Press Delete to clear the shortcut or Escape to cancel recording.")
  }
}

private struct WindowAccessGuide: View {
  let state: MacWimState

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        if #available(macOS 27.3, *) {
          Label("Control all apps", systemImage: "macwindow").font(.headline)
        } else {
          Label("Set up window control", systemImage: "macwindow").font(.headline)
        }
        Spacer()
        Button("Check Again") { state.refreshPermission() }
        Button("Grant Access…") { state.requestPermission(for: .allApplications) }
          .buttonStyle(.borderedProminent)
          .help("Open \(MacWimState.permissionPane) in System Settings.")
      }
      if #available(macOS 27.3, *) {
        steps
      } else {
        Text("Allow macWim in Accessibility or Device Control and Data Access. If it’s missing, click **+** and select **macWim**.")
      }
      if !state.access.granted {
        Text(state.settings.enabled
          ? "Shortcuts will start automatically when macOS reports access."
          : "After approval, turn on Enable app and Space shortcuts below.")
          .foregroundStyle(.secondary)
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    .padding(.vertical, 4)
  }

  private var steps: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("One approval covers current and future apps. This gives macWim control of your entire Mac, including access to personal data and keystrokes.")
      step(1, "In **System & App Protection Override**, click **+** at the bottom left and select **macWim.app**.")
      step(2, "Click **Override System Protections** on the left. Review each warning and click **OK** for each permission you accept.")
      step(3, "If you agree to all permissions, click **Allow System & App Protection Override** and authenticate.")
      if state.access.granted && !state.access.missing.isEmpty { missingApps }
      DisclosureGroup("Prefer to control only selected apps?") {
        VStack(alignment: .leading, spacing: 6) {
          Text("Select **Choose Apps**, or click **ⓘ** beside an existing macWim entry. Use **+** below the list and Command-click to select multiple apps.")
          Text("For ongoing access, change **Ask First** to **Always** beside each app. Check the list before clicking **Done**.")
          if !state.access.missing.isEmpty {
            if !state.access.granted { missingApps }
            Button("Set Up Selected Apps…") {
              state.requestPermission(for: .selected(state.access.missing))
            }
          }
        }
        .padding(.top, 4)
      }
    }
  }

  private var missingApps: some View {
    Text("**Waiting for access** · \(state.missingAppNames.joined(separator: ", "))")
      .textSelection(.enabled)
  }

  private func step(_ number: Int, _ instruction: LocalizedStringKey) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      Image(systemName: "\(number).circle.fill")
        .foregroundStyle(.tint)
        .frame(width: 18)
        .accessibilityLabel("Step \(number)")
      Text(instruction)
    }
  }
}
