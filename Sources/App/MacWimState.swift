import AppKit
import OSLog
import Observation
import ServiceManagement

@MainActor
@Observable
final class MacWimState {
  private(set) var settings: Configuration
  private(set) var access = WindowAccess.unchecked
  enum PreferencesTab { case general, applications, spaces }
  var preferencesTab = PreferencesTab.general
  var missingAppNames: [String] {
    access.missing.map { displayName("app:" + $0) }.sorted {
      $0.localizedStandardCompare($1) == .orderedAscending
    }
  }
  private(set) var running = false
  private(set) var loginEnabled = false
  private(set) var recording: String?
  private(set) var unavailablePointerShortcuts: [String] = []
  var message: String?
  @ObservationIgnored var onAccessNeeded: (() -> Void)?
  @ObservationIgnored var onMenuBarChange: ((Bool) -> Void)?

  private let storage: Storage
  private let hotkeys = GlobalHotkeys()
  private let spaces: Spaces
  private let windows: Windows
  @ObservationIgnored private var permissionCheck: Task<Void, Never>?
  private var keyMonitor: Any?
  private var activation: NotificationCenter.ObservationToken?
  private let log = Logger(subsystem: "io.github.paulmiu.macwim", category: "Lifecycle")

  init(storage: Storage = Storage()) {
    self.storage = storage
    let spaces = Spaces()
    self.spaces = spaces
    windows = Windows(storage: storage, spaces: spaces)
    if let existing = try? storage.load(Configuration.self, from: storage.settings) {
      settings = existing
    } else {
      settings = TinycastImport.configuration(from: Self.tinycastPreferences())
      try? storage.write(settings, to: storage.settings)
    }
    spaces.onChange = { [weak self] changed in
      guard let self, running else { return }
      windows.spacesChanged(changed, rules: settings.applications)
    }
    spaces.onWillSwitch = { [weak self] display, destination in
      guard let self, running else { return nil }
      return windows.prepareSpaceSwitch(to: destination, on: display, rules: settings.applications)
    }
    hotkeys.onPress = { [weak self] id in self?.press(id) }
  }

  func start() {
    activation = NSWorkspace.shared.notificationCenter.addObserver(
      of: NSWorkspace.shared, for: .didActivateApplication
    ) { [weak self] event in
      guard let self, running else { return }
      hotkeys.setSuspended(settings.terminalExceptions.chords(for: event.application.bundleIdentifier))
      windows.trackFocus(event.application, rules: settings.applications)
    }
    windows.recover()
    refreshPermission()
  }

  func refreshPermission() {
    updateAccess()
    loginEnabled = SMAppService.mainApp.status == .enabled
    if running != (access.granted && settings.enabled) { configureHotkeys() }
  }

  private func updateAccess() {
    access = Accessibility.windowAccess(for: settings.windowControlTargets)
  }

  func requestPermission(for scope: Accessibility.Request) {
    refreshPermission()
    guard access.allApplications != true else { return }
    guard Accessibility.openPrivacySettings(for: scope) else {
      message = "Open System Settings → Privacy & Security → " + Self.permissionPane + "."
      return
    }
    watchPermission(for: scope)
  }

  private func watchPermission(for scope: Accessibility.Request) {
    // A menu bar app may never become active again after the user approves access.
    permissionCheck?.cancel()
    permissionCheck = Task { [weak self] in
      for _ in 0..<120 {
        do { try await Task.sleep(for: .seconds(1)) } catch { return }
        guard !Task.isCancelled, let self else { return }
        let previous = access.granted
        updateAccess()
        if previous != access.granted { configureHotkeys() }
        switch scope {
        case .allApplications:
          if access.allApplications ?? access.granted { return }
        case .selected(let targets):
          if access.granted && targets.isDisjoint(with: access.missing) { return }
        }
      }
    }
  }

  static var permissionPane: String {
    if #available(macOS 27.3, *) { return "System & App Protection Override" }
    return "Accessibility or Device Control and Data Access"
  }

  func setEnabled(_ enabled: Bool) {
    if enabled { refreshPermission() }
    update { $0.enabled = enabled }
    if #unavailable(macOS 27.3), enabled && !access.granted {
      requestPermission(for: .allApplications)
    }
  }

  func setLogin(_ enabled: Bool) {
    do {
      if enabled {
        try SMAppService.mainApp.register()
      } else {
        try SMAppService.mainApp.unregister()
      }
    } catch { message = error.localizedDescription }
    loginEnabled = SMAppService.mainApp.status == .enabled
  }

  func update(_ change: (inout Configuration) -> Void) {
    var current = settings
    change(&current)
    guard current != settings else { return }
    do { try storage.write(current, to: storage.settings) } catch {
      message = error.localizedDescription
      return
    }
    let previous = settings
    settings = current
    if previous.showsMenuBar != current.showsMenuBar { onMenuBarChange?(current.showsMenuBar) }
    let previousGrant = access.granted
    if previous.windowControlTargets != current.windowControlTargets { updateAccess() }
    if previous.applications != current.applications {
      windows.cancelFinderAutoHideCheck()
      if running { windows.trackFocus(NSWorkspace.shared.frontmostApplication, rules: current.applications) }
    }
    let shortcutsChanged = bindings(previous) != bindings(current)
    if shortcutsChanged || previousGrant != access.granted
      || previous.pointerModifier != current.pointerModifier
      || previous.enabled != current.enabled
      || previous.instantSwipes != current.instantSwipes
    {
      configureHotkeys()
    } else if running, previous.terminalExceptions != current.terminalExceptions {
      hotkeys.setSuspended(terminalExceptions)
    }
  }

  private var terminalExceptions: Set<Chord> {
    settings.terminalExceptions.chords(for: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
  }

  func appRule(_ id: String) -> ApplicationRule { settings.applications[id] ?? ApplicationRule() }

  func updateRule(_ id: String, _ change: (inout ApplicationRule) -> Void) {
    update { config in
      var rule = config.applications[id] ?? ApplicationRule()
      change(&rule)
      config.applications[id] = rule == ApplicationRule() ? nil : rule
    }
  }

  func importTinycast() {
    let imported = TinycastImport.configuration(from: Self.tinycastPreferences())
    let existing = settings.applications
    update {
      $0.applications = imported.applications
      for (bundle, rule) in existing where rule.placement != nil || rule.switchesSpaces {
        $0.applications[bundle, default: ApplicationRule()].placement = rule.placement
        $0.applications[bundle, default: ApplicationRule()].switchesSpaces = rule.switchesSpaces
      }
      $0.spaces = imported.spaces
      $0.instantSwipes = imported.instantSwipes
      $0.displayTarget = imported.displayTarget
    }
    message = "Imported \(imported.shortcutCount) shortcuts from Tinycast."
  }

  func reloadSettings() {
    do {
      var candidate = try storage.load(Configuration.self, from: storage.settings)
      // Editing the file cannot bypass the environment and permission checks.
      candidate.enabled = settings.enabled
      update { $0 = candidate }
    } catch { message = error.localizedDescription }
  }

  func revealSettingsFile() { NSWorkspace.shared.activateFileViewerSelecting([storage.settings]) }

  func beginRecording(_ id: String) {
    finishRecording()
    recording = id
    hotkeys.clear()
    keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      let code = event.keyCode
      let chord = Chord(event: event)
      let consumed = MainActor.assumeIsolated { self?.capture(code: code, chord: chord) ?? false }
      return consumed ? nil : event
    }
  }

  private func capture(code: UInt16, chord: Chord?) -> Bool {
    guard let action = recording else { return false }
    if code == 53 {
      finishRecording()
      return true
    }
    if code == 51 {
      setShortcut(nil, for: action)
      finishRecording()
      return true
    }
    guard let chord else { return true }
    if let conflict = bindings(settings).first(where: { $0.value == chord && $0.key != action }) {
      message = "That shortcut is already assigned to \(displayName(conflict.key))."
      return true
    }
    setShortcut(chord, for: action)
    finishRecording()
    return true
  }

  func finishRecording() {
    guard recording != nil else { return }
    recording = nil
    if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
    keyMonitor = nil
    configureHotkeys()
  }

  func screenConfigurationChanged() { spaces.screenConfigurationChanged() }

  func shutDown() {
    permissionCheck?.cancel()
    if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
    activation = nil
    hotkeys.tearDown()
    spaces.stop()
    windows.stop()
  }

  private func configureHotkeys() {
    unavailablePointerShortcuts = []
    guard access.granted, settings.enabled, recording == nil else {
      hotkeys.clear()
      spaces.stop()
      if running { windows.stop() }
      running = false
      return
    }
    let unavailable = hotkeys.install(bindings(settings), suspending: terminalExceptions)
    guard unavailable.isEmpty else {
      hotkeys.clear()
      spaces.stop()
      if running { windows.stop() }
      running = false
      message =
        "Shortcuts are in use by another app: "
        + unavailable.map(displayName).joined(separator: ", ")
      log.notice("Could not register \(unavailable.count) shortcuts")
      return
    }
    let pointerShortcuts = settings.pointerShortcuts
    let overrides = Dictionary(uniqueKeysWithValues: pointerShortcuts.map { ("pointer:" + $0.key, $0.value) })
    let unavailableOverrides = hotkeys.installOverrides(overrides)
    if settings.pointerModifier != nil {
      let conflicts = settings.applications.compactMap { bundle, rule in
        rule.shortcut != nil && pointerShortcuts[bundle] == nil ? bundle : nil
      }
      let bundles = conflicts + unavailableOverrides.map { String($0.dropFirst("pointer:".count)) }
      unavailablePointerShortcuts = bundles.map { displayName("app:" + $0) }.sorted()
    }
    spaces.start()
    spaces.setSwipes(settings.instantSwipes)
    running = true
    windows.trackFocus(NSWorkspace.shared.frontmostApplication, rules: settings.applications)
    let count = hotkeys.registeredCount
    log.notice("Registered \(count) shortcuts")
  }

  private func press(_ id: String) {
    guard running else { return }
    let pointerOverride = id.hasPrefix("pointer:")
    if pointerOverride || id.hasPrefix("app:"),
      let bundle = id.split(separator: ":", maxSplits: 1).last
    {
      let bundleID = String(bundle)
      // Check again at use time so temporary grants and Ask First work independently.
      let scope = Accessibility.Request.selected([bundleID])
      guard Accessibility.request(scope) else {
        refreshPermission()
        if access.needsSetup {
          watchPermission(for: scope)
          onAccessNeeded?()
        }
        return
      }
      windows.shortcut(
        bundleID, rule: appRule(bundleID),
        target: pointerOverride ? .mousePointer : settings.displayTarget,
        forceMove: pointerOverride)
    } else if id.hasPrefix("space:") {
      spaces.switchTo(String(id.dropFirst(6)))
    }
  }

  private func setShortcut(_ chord: Chord?, for action: String) {
    if action.hasPrefix("app:") {
      updateRule(String(action.dropFirst(4))) { $0.shortcut = chord }
    } else if action.hasPrefix("space:") {
      update { $0.spaces[String(action.dropFirst(6))] = chord }
    }
  }

  private func bindings(_ configuration: Configuration) -> [String: Chord] {
    var result: [String: Chord] = [:]
    for (id, app) in configuration.applications { result["app:" + id] = app.shortcut }
    for (id, key) in configuration.spaces { result["space:" + id] = key }
    return result
  }

  private func displayName(_ action: String) -> String {
    if action.hasPrefix("app:") {
      let id = String(action.dropFirst(4))
      return NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.deletingPathExtension()
        .lastPathComponent ?? id
    }
    return Self.spaceTitle(String(action.dropFirst(6)))
  }

  static func spaceTitle(_ id: String) -> String {
    switch id {
    case "previous-space": "Previous Space"
    case "next-space": "Next Space"
    case "last-space": "Last-used Space"
    default: "Space \(id.dropFirst(6))"
    }
  }

  private static func tinycastPreferences() -> [String: Any] {
    UserDefaults(suiteName: "com.abueammar.tinycast")?.dictionaryRepresentation() ?? [:]
  }
}
