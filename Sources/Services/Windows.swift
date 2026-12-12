import AppKit
@preconcurrency import ApplicationServices
import OSLog

@MainActor
final class Windows {
  private static let finderBundleID = "com.apple.finder"

  private enum Source: String, Codable {
    case shortcut, spaceChange
  }
  private struct Parked: Codable {
    let id: UInt32
    let pid: pid_t
    let bundle: String
    let home: CGRect
    let source: Source
  }
  private struct Choice {
    let app: NSRunningApplication
    let window: WindowIndex.Window
    let home: Parked?
    let display: Display
  }

  private let storage: Storage
  private let spaces: Spaces
  private var parked: [UInt32: Parked]
  private var hiddenDisplays: [NSRunningApplication: CGDirectDisplayID] = [:]
  private var history = WindowHistory()
  private var focusObserver: AXObserver?
  private var visiting: WindowLocation?
  private var pending: Task<Void, Never>?
  private var finderAutoHideCheck: Task<Void, Never>?
  private var revisions: [CGDirectDisplayID: UInt64] = [:]
  private let log = Logger(subsystem: "io.github.paulmiu.macwim", category: "Windows")

  init(storage: Storage, spaces: Spaces) {
    self.storage = storage
    self.spaces = spaces
    parked = (try? storage.load([UInt32: Parked].self, from: storage.parking)) ?? [:]
  }

  func trackFocus(_ app: NSRunningApplication?, rules: [String: ApplicationRule]) {
    if let focusObserver {
      CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(focusObserver), .commonModes)
      self.focusObserver = nil
    }
    guard let app, let bundle = app.bundleIdentifier, rules[bundle]?.switchesSpaces == true else {
      return
    }
    recordFocus(app, rules: rules)
    let pid = app.processIdentifier
    var observer: AXObserver?
    let result = AXObserverCreate(pid, { observer, _, _, context in
      guard let context else { return }
      MainActor.assumeIsolated {
        let windows = Unmanaged<Windows>.fromOpaque(context).takeUnretainedValue()
        guard windows.focusObserver === observer, let app = NSWorkspace.shared.frontmostApplication,
          let focused = WindowIndex.focused(app), let id = Accessibility.id(focused)
        else { return }
        windows.history.record(pid: app.processIdentifier, id: id)
      }
    }, &observer)
    guard result == .success, let observer,
      AXObserverAddNotification(observer, Accessibility.app(pid),
        kAXFocusedWindowChangedNotification as CFString, Unmanaged.passUnretained(self).toOpaque()
      ) == .success
    else { return }
    focusObserver = observer
    CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
  }

  func recordFocus(_ app: NSRunningApplication?, rules: [String: ApplicationRule]) {
    guard let app, let bundle = app.bundleIdentifier, rules[bundle]?.switchesSpaces == true,
      let focused = WindowIndex.focused(app), let id = Accessibility.id(focused)
    else { return }
    history.record(pid: app.processIdentifier, id: id)
  }

  func shortcut(
    _ bundle: String, rule: ApplicationRule, target: DisplayTarget, forceMove: Bool = false
  ) {
    pending?.cancel()
    visiting = nil
    spaces.reconcileJump()
    if bundle == Self.finderBundleID { cancelFinderAutoHideCheck() }
    guard Accessibility.trusted else {
      Accessibility.request()
      return
    }
    let displays = WindowIndex.displays()
    guard let screen = preferredScreen(target, displays: displays) else { return }
    let list = WindowIndex.stack()
    let apps = instances(bundle)
    let choice = choose(apps, target: screen, displays: displays, stack: list)
    let visibleFinder = bundle == Self.finderBundleID && choice != nil
    let hidden = (rule.toggle || rule.autoHide) && !visibleFinder
      ? hiddenApp(in: apps, on: screen.id, hasLocalWindow: choice?.display.id == screen.id)
      : nil
    let moves = rule.move || forceMove
    if let choice, hidden == nil {
      let focused = WindowIndex.focused(choice.app)
      let shouldHide =
        rule.toggle && !forceMove && choice.home == nil
        && (!moves || choice.display.id == screen.id)
        && focused.map { CFEqual($0, choice.window.element) } == true
      if shouldHide {
        hideFromShortcut(choice, stack: list, displays: displays)
      } else {
        _ = show(
          choice, target: screen, moves: moves, placement: rule.placement, displays: displays)
      }
      return
    }
    if rule.switchesSpaces, !apps.isEmpty,
      let location = preferredLocation(for: apps, target: screen, displays: displays),
      let owner = apps.first(where: { $0.processIdentifier == location.window.pid })
    {
      visiting = location
      let clicks = WindowFocus.clickCount
      pending = Task { [weak self] in
        guard let self, !Task.isCancelled else { return }
        defer { if !Task.isCancelled { visiting = nil } }
        await visit(location, app: owner, target: screen.id, moves: moves,
          placement: rule.placement, clicks: clicks)
      }
      return
    }
    let revision = revisions[screen.id, default: 0]
    let app = hidden ?? apps.first(where: \.isActive) ?? apps.first
    pending = Task { [weak self] in
      await self?.openOrUnhide(
        bundle, running: app, screen: screen.id, revision: revision, rule: rule, moves: moves)
    }
  }

  private func preferredLocation(
    for apps: [NSRunningApplication], target: Display, displays: [Display]
  ) -> WindowLocation? {
    let pids = Set(apps.map(\.processIdentifier))
    let stack = WindowIndex.stack(.optionAll).filter { pids.contains($0.pid) }
    var hiddenIDs = Set<UInt32>()
    for app in apps {
      let members = WindowIndex.windows(pid: app.processIdentifier, in: stack) ?? []
      for window in members where app.isHidden || window.minimized {
        if let id = window.id { hiddenIDs.insert(id) }
      }
    }
    let locations = spaces.locations(of: stack, hiddenIDs: hiddenIDs, displays: displays)
    return history.preferred(in: locations, target: target.id)
  }

  private func visit(
    _ location: WindowLocation, app: NSRunningApplication, target: CGDirectDisplayID,
    moves: Bool, placement: WindowPlacement?, clicks: UInt32
  ) async {
    let screen = location.display.id
    guard !app.isTerminated, WindowFocus.clickCount == clicks, await spaces.visit(location),
      !Task.isCancelled, !app.isTerminated, WindowFocus.clickCount == clicks
    else { return }
    visiting = nil
    let revision = revisions[screen, default: 0]
    if app.isHidden { _ = app.unhide() }
    let deadline = ContinuousClock.now.advanced(by: .seconds(1))
    var restored = false
    while ContinuousClock.now < deadline {
      guard valid(screen, revision: revision, space: location.space), !app.isTerminated,
        WindowFocus.clickCount == clicks
      else { return }
      let stack = WindowIndex.stack()
      if let window = WindowIndex.windows(pid: app.processIdentifier, in: stack)?
        .first(where: { $0.id == location.window.id })
      {
        if window.minimized && !restored {
          _ = AXUIElementSetAttributeValue(window.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
          restored = true
        } else if !window.minimized, window.rank != nil {
          let displays = WindowIndex.displays()
          guard let host = DesktopGeometry.display(for: window.frame, in: displays),
            host.id == screen, let destination = displays.first(where: { $0.id == target })
          else { return }
          hiddenDisplays[app] = nil
          let choice = Choice(app: app, window: window, home: record(for: window, app: app), display: host)
          _ = show(choice, target: destination, moves: moves, placement: placement, displays: displays)
          return
        }
      }
      do { try await Task.sleep(for: .milliseconds(24)) } catch { return }
    }
  }

  func spacesChanged(_ displays: Set<CGDirectDisplayID>, rules: [String: ApplicationRule]) {
    recordFocus(NSWorkspace.shared.frontmostApplication, rules: rules)
    for id in displays { revisions[id, default: 0] &+= 1 }
    let apps = NSWorkspace.shared.runningApplications.filter { app in
      guard let bundle = app.bundleIdentifier else { return false }
      return app.processIdentifier != visiting?.window.pid && rules[bundle]?.autoHide == true
    }
    autoHide(apps, on: displays)
    cancelFinderAutoHideCheck()
    guard let finder = apps.first(where: { $0.bundleIdentifier == Self.finderBundleID }) else {
      return
    }
    finderAutoHideCheck = Task { [weak self] in
      await self?.checkFinderAfterSwitch(finder, on: displays)
    }
  }

  func prepareSpaceSwitch(
    to destination: UInt64, on display: Display, rules: [String: ApplicationRule]
  ) -> NSRunningApplication? {
    cancelFinderAutoHideCheck()
    recordFocus(NSWorkspace.shared.frontmostApplication, rules: rules)
    let apps = NSWorkspace.shared.runningApplications.filter { app in
      guard let bundle = app.bundleIdentifier else { return false }
      return app.processIdentifier != visiting?.window.pid && rules[bundle]?.autoHide == true && !app.isHidden
    }
    guard !apps.isEmpty, Accessibility.trusted else { return nil }
    let displays = WindowIndex.displays()
    let ids = spaces.visibleWindowIDs(in: destination)
    let stack = ids.isEmpty ? [] : WindowIndex.stack(.optionAll)
    var eligible = Set(stack.compactMap { window -> pid_t? in
      guard ids.contains(window.id), parked[window.id] == nil,
        DesktopGeometry.display(for: window.frame, in: displays)?.id == display.id
      else { return nil }
      return window.pid
    })
    var departingFinder: NSRunningApplication?
    if let finder = apps.first(where: { $0.bundleIdentifier == Self.finderBundleID && $0.isActive }),
      let focused = WindowIndex.focused(finder), Accessibility.isOrdinary(focused),
      let frame = Accessibility.frame(focused),
      DesktopGeometry.display(for: frame, in: displays)?.id == display.id
    {
      departingFinder = finder
      eligible.insert(finder.processIdentifier)
    }
    for app in apps where eligible.contains(app.processIdentifier) {
      hide(app, on: display.id)
    }
    return departingFinder
  }

  func recover() {
    guard Accessibility.trusted, !parked.isEmpty else { return }
    let displays = WindowIndex.displays()
    for entry in Array(parked.values) {
      guard let app = NSRunningApplication(processIdentifier: entry.pid),
        app.bundleIdentifier == entry.bundle, !app.isTerminated
      else {
        forget(entry.id)
        continue
      }
      let axApp = Accessibility.app(entry.pid)
      guard
        let member = Accessibility.windows(axApp)?.first(where: { Accessibility.id($0) == entry.id }
        )
      else { continue }
      let home = recoveryFrame(entry.home, displays: displays)
      let applied = Accessibility.whileMoving(axApp) {
        move(member, to: home, resize: home.size != entry.home.size)
      }
      if applied { forget(entry.id) }
    }
  }

  func stop() {
    trackFocus(nil, rules: [:])
    pending?.cancel()
    visiting = nil
    cancelFinderAutoHideCheck()
    recover()
  }

  func cancelFinderAutoHideCheck() {
    finderAutoHideCheck?.cancel()
    finderAutoHideCheck = nil
  }

  private func preferredScreen(_ mode: DisplayTarget, displays: [Display]) -> Display? {
    if mode == .focusedWindow, let app = NSWorkspace.shared.frontmostApplication,
      let window = WindowIndex.focused(app), let frame = Accessibility.frame(window),
      let display = DesktopGeometry.display(for: frame, in: displays)
    {
      return display
    }
    if let pointer = CGEvent(source: nil)?.location,
      let display = displays.first(where: { $0.frame.contains(pointer) })
    {
      return display
    }
    return displays.first
  }

  private func instances(_ bundle: String) -> [NSRunningApplication] {
    NSRunningApplication.runningApplications(withBundleIdentifier: bundle)
      .filter {
        !$0.isTerminated && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
      }
  }

  private func hiddenApp(
    in apps: [NSRunningApplication], on screen: CGDirectDisplayID, hasLocalWindow: Bool
  ) -> NSRunningApplication? {
    hiddenDisplays = hiddenDisplays.filter { !$0.key.isTerminated && $0.key.isHidden }
    if let local = apps.first(where: { hiddenDisplays[$0] == screen }) { return local }
    return hasLocalWindow ? nil : apps.first { hiddenDisplays[$0] != nil }
  }

  private func hideFromShortcut(_ choice: Choice, stack: [ServerWindow], displays: [Display]) {
    let app = choice.app
    let screen = choice.display.id
    let handoff = AccessoryHandoff(
      in: stack, hiding: app.processIdentifier, on: screen, displays: displays
    ) { NSRunningApplication(processIdentifier: $0)?.activationPolicy == .accessory }
    let rehide = app.bundleIdentifier == Self.finderBundleID && app.isHidden
    // Hide would otherwise activate the next regular app and reorder the windows behind it.
    if app.ownsMenuBar, let owner = handoff?.menuOwner,
      NSRunningApplication(processIdentifier: owner.pid)?.activationPolicy == .regular
    {
      _ = WindowFocus.selectWithoutRaising(id: owner.id, pid: owner.pid)
    }
    if !rehide { hide(app, on: screen) }
    guard rehide || handoff != nil else { return }
    let revision = revisions[screen, default: 0]
    let space = spaces.activeSpace(on: screen)
    let clicks = WindowFocus.clickCount
    pending = Task { [weak self] in
      guard let self, !Task.isCancelled else { return }
      if rehide { await rehideFinder(app, on: screen) }
      guard let handoff else { return }
      await WindowFocus.focusAccessory(handoff.front, afterHiding: app, on: screen) {
        valid(screen, revision: revision, space: space) && WindowFocus.clickCount == clicks
      }
    }
  }

  private func hide(_ app: NSRunningApplication, on display: CGDirectDisplayID) {
    if app.hide() {
      hiddenDisplays = hiddenDisplays.filter { !$0.key.isTerminated }
      hiddenDisplays[app] = display
    } else {
      log.error("Could not hide \(app.bundleIdentifier ?? "", privacy: .private)")
    }
  }

  private func checkFinderAfterSwitch(
    _ finder: NSRunningApplication, on screens: Set<CGDirectDisplayID>
  ) async {
    for interval in [30, 50, 80, 130, 160] {
      do { try await Task.sleep(for: .milliseconds(interval)) } catch { return }
      guard !finder.isTerminated, Accessibility.trusted else { return }
      guard finder.isHidden, finder.isActive,
        let focused = WindowIndex.focused(finder), let id = Accessibility.id(focused),
        WindowIndex.stack().contains(where: { $0.id == id && $0.pid == finder.processIdentifier }),
        let frame = Accessibility.frame(focused),
        let display = DesktopGeometry.display(for: frame, in: WindowIndex.displays()),
        screens.contains(display.id)
      else { continue }
      await rehideFinder(finder, on: display.id)
      return
    }
  }

  private func rehideFinder(_ finder: NSRunningApplication, on display: CGDirectDisplayID) async {
    let element = Accessibility.app(finder.processIdentifier)
    let hidden = kAXHiddenAttribute as CFString
    guard finder.isHidden,
      AXUIElementSetAttributeValue(element, hidden, kCFBooleanFalse) == .success
    else { return }
    let deadline = ContinuousClock.now.advanced(by: .milliseconds(160))
    while finder.isHidden && ContinuousClock.now < deadline {
      do { try await Task.sleep(for: .milliseconds(12)) } catch { return }
    }
    guard !Task.isCancelled, !finder.isTerminated, !finder.isHidden else { return }
    if AXUIElementSetAttributeValue(element, hidden, kCFBooleanTrue) == .success {
      hiddenDisplays[finder] = display
    } else {
      hide(finder, on: display)
    }
  }

  private func choose(
    _ apps: [NSRunningApplication], target: Display, displays: [Display],
    stack: [ServerWindow]
  ) -> Choice? {
    var candidates: [Choice] = []
    for app in apps where !app.isHidden || app.bundleIdentifier == Self.finderBundleID {
      guard let windows = WindowIndex.windows(pid: app.processIdentifier, in: stack) else {
        continue
      }
      for window in windows where window.rank != nil && !window.minimized {
        let home = record(for: window, app: app)
        guard let display = DesktopGeometry.display(for: home?.home ?? window.frame, in: displays)
        else { continue }
        candidates.append(Choice(app: app, window: window, home: home, display: display))
      }
    }
    let local = candidates.filter { $0.display.id == target.id }
    let area = local.isEmpty ? candidates : local
    return area.min { a, b in
      if (a.home != nil) != (b.home != nil) { return a.home != nil }
      return (a.window.rank ?? Int.max) < (b.window.rank ?? Int.max)
    }
  }

  private func show(
    _ choice: Choice, target: Display, moves: Bool, placement: WindowPlacement?, displays: [Display]
  ) -> Bool {
    let window = choice.window
    let transfer = moves && choice.display.id != target.id
    let frame: CGRect?
    if let placement {
      frame = DesktopGeometry.frame(for: placement, on: transfer ? target : choice.display)
    } else if transfer {
      let home = choice.home?.home ?? window.frame
      frame = DesktopGeometry.fitted(home.size, to: target)
    } else {
      frame = choice.home.map { recoveryFrame($0.home, displays: displays) }
    }
    if let frame {
      let resized = window.frame.size != frame.size
      let succeeded = frame == window.frame
        || Accessibility.whileMoving(Accessibility.app(choice.app.processIdentifier)) {
          move(window.element, to: frame, resize: resized)
        }
      if succeeded, let home = choice.home { forget(home.id) }
      if !succeeded, placement == nil { return false }
      if succeeded, placement != nil, transfer,
        let applied = Accessibility.frame(window.element), applied.size != frame.size
      {
        finishPlacement(choice, on: target.id, frame: frame, applied: applied)
      }
    }
    WindowFocus.apply(window.element, id: window.id, pid: choice.app.processIdentifier)
    return true
  }

  private func finishPlacement(
    _ choice: Choice, on screen: CGDirectDisplayID, frame: CGRect, applied: CGRect
  ) {
    let revision = revisions[screen, default: 0]
    let space = spaces.activeSpace(on: screen)
    pending = Task { [weak self] in
      do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
      guard let self, valid(screen, revision: revision, space: space),
        !choice.app.isTerminated, !choice.app.isHidden,
        Accessibility.frame(choice.window.element) == applied
      else { return }
      _ = Accessibility.whileMoving(Accessibility.app(choice.app.processIdentifier)) {
        move(choice.window.element, to: frame, resize: true)
      }
    }
  }

  private func openOrUnhide(
    _ bundle: String, running: NSRunningApplication?, screen: CGDirectDisplayID, revision: UInt64,
    rule: ApplicationRule, moves: Bool
  ) async {
    let initialSpace = spaces.activeSpace(on: screen)
    do {
      let app: NSRunningApplication
      let launched: Bool
      if let running, !running.isTerminated {
        app = running
        launched = false
      } else {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else {
          return
        }
        let options = NSWorkspace.OpenConfiguration()
        options.activates = false
        app = try await NSWorkspace.shared.openApplication(at: url, configuration: options)
        launched = true
      }
      guard valid(screen, revision: revision, space: initialSpace) else {
        if rule.autoHide && !Task.isCancelled { autoHide([app], on: [screen]) }
        return
      }
      if app.isHidden { _ = app.unhide() }
      let moveToTarget = moves || launched
      let began = ContinuousClock.now
      var requested = false
      while ContinuousClock.now - began < .seconds(2) {
        guard valid(screen, revision: revision, space: initialSpace) else { return }
        let displays = WindowIndex.displays()
        guard let target = displays.first(where: { $0.id == screen }) else { return }
        let stack = WindowIndex.stack()
        if let choice = choose([app], target: target, displays: displays, stack: stack) {
          hiddenDisplays[app] = nil
          _ = show(
            choice, target: target, moves: moveToTarget, placement: rule.placement, displays: displays)
          return
        }
        if !app.isHidden, !requested,
          ContinuousClock.now - began > .milliseconds(launched ? 340 : 80),
          let list = Accessibility.windows(
            Accessibility.app(app.processIdentifier), exposeElectronWindows: true)
        {
          let minimized = list.filter {
            Accessibility.isOrdinary($0) && Accessibility.isMinimized($0)
          }
          if list.filter(Accessibility.isOrdinary).count == 1, let window = minimized.first {
            _ = AXUIElementSetAttributeValue(
              window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            requested = true
          } else {
            let command = await NewWindowMenu.find(in: app.processIdentifier)
            guard valid(screen, revision: revision, space: initialSpace) else { return }
            let currentDisplays = WindowIndex.displays()
            if let now = choose(
              [app], target: target, displays: currentDisplays,
              stack: WindowIndex.stack())
            {
              hiddenDisplays[app] = nil
              _ = show(
                now, target: target, moves: moveToTarget, placement: rule.placement,
                displays: currentDisplays)
              return
            }
            if let command {
              requested = NewWindowMenu.press(command, in: app.processIdentifier)
            } else if !list.contains(where: {
              Accessibility.value($0, kAXRoleAttribute) as? String == kAXWindowRole as String
            }),
              let url = app.bundleURL
            {
              let configuration = NSWorkspace.OpenConfiguration()
              configuration.activates = true
              _ = try await NSWorkspace.shared.openApplication(
                at: url, configuration: configuration)
              requested = true
            } else {
              return
            }
          }
        }
        try await Task.sleep(for: .milliseconds(40))
      }
    } catch is CancellationError {
    } catch {
      log.error(
        "Could not open \(bundle, privacy: .private): \(error.localizedDescription, privacy: .private)"
      )
    }
  }

  private func valid(_ screen: CGDirectDisplayID, revision: UInt64, space: UInt64?) -> Bool {
    !Task.isCancelled && revisions[screen, default: 0] == revision
      && spaces.activeSpace(on: screen) == space
  }

  private func autoHide(_ apps: [NSRunningApplication], on screens: Set<CGDirectDisplayID>) {
    guard !screens.isEmpty, !apps.isEmpty, Accessibility.trusted else { return }
    let displays = WindowIndex.displays()
    let stack = WindowIndex.stack()
    let onscreen = Set(
      stack.compactMap { item in
        DesktopGeometry.display(for: item.frame, in: displays).map { screens.contains($0.id) }
          == true ? item.pid : nil
      })
    for app in apps
    where !app.isHidden && onscreen.contains(app.processIdentifier) {
      guard let windows = WindowIndex.windows(pid: app.processIdentifier, in: stack),
        let host = windows.lazy
          .filter({ $0.rank != nil && !$0.minimized && self.record(for: $0, app: app) == nil })
          .compactMap({ DesktopGeometry.display(for: $0.frame, in: displays) })
          .first(where: { screens.contains($0.id) })
      else { continue }
      hide(app, on: host.id)
    }
  }

  private func recoveryFrame(_ frame: CGRect, displays: [Display]) -> CGRect {
    if DesktopGeometry.display(for: frame, in: displays) == nil, let first = displays.first {
      return DesktopGeometry.fitted(frame.size, to: first)
    }
    return frame
  }

  private func move(_ element: AXUIElement, to frame: CGRect, resize: Bool) -> Bool {
    if resize {
      _ = Accessibility.move(element, to: frame.origin)
      Accessibility.resize(element, to: frame.size)
    }
    guard Accessibility.move(element, to: frame.origin), let result = Accessibility.frame(element)
    else { return false }
    return abs(result.minX - frame.minX) <= 2 && abs(result.minY - frame.minY) <= 2
  }

  private func record(for window: WindowIndex.Window, app: NSRunningApplication) -> Parked? {
    guard let record = window.id.flatMap({ parked[$0] }), record.pid == app.processIdentifier,
      record.bundle == app.bundleIdentifier
    else { return nil }
    return record
  }

  private func forget(_ id: UInt32) {
    var entries = parked
    entries[id] = nil
    _ = save(entries)
  }

  private func save(_ entries: [UInt32: Parked]) -> Bool {
    do {
      try storage.write(entries, to: storage.parking)
      parked = entries
      return true
    } catch {
      log.error("Could not save window positions: \(error.localizedDescription, privacy: .private)")
      return false
    }
  }
}
