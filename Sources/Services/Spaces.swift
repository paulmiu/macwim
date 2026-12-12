import AppKit
import CoreGraphics

@MainActor
final class Spaces {
  private struct DisplaySpaces {
    let active: UInt64
    let order: [UInt64]
    let desktops: Set<UInt64>
  }
  private struct Jump {
    let destination: UInt64
    let expires: ContinuousClock.Instant
  }
  private typealias Connection = @convention(c) () -> UInt32
  private typealias ListDisplays = @convention(c) (UInt32) -> Unmanaged<CFArray>?
  private typealias ListWindows =
    @convention(c) (UInt32, UInt32, CFArray, UInt32, UnsafeMutablePointer<UInt64>,
      UnsafeMutablePointer<UInt64>) -> Unmanaged<CFArray>?

  private struct Driver {
    let connect: Connection
    let displays: ListDisplays
    let windows: ListWindows?
  }

  private static let driver: Driver? = {
    guard
      let image = dlopen(
        "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
      let connection = dlsym(image, "SLSMainConnectionID"),
      let list = dlsym(image, "SLSCopyManagedDisplaySpaces")
    else { return nil }
    let windows = dlsym(image, "SLSCopyWindowsWithOptionsAndTags")
    return Driver(
      connect: unsafeBitCast(connection, to: Connection.self),
      displays: unsafeBitCast(list, to: ListDisplays.self),
      windows: windows.map { unsafeBitCast($0, to: ListWindows.self) })
  }()

  private var current: [CGDirectDisplayID: UInt64] = [:]
  private var previous: [CGDirectDisplayID: UInt64] = [:]
  private var jumps: [CGDirectDisplayID: Jump] = [:]
  private var timer: Task<Void, Never>?
  private var waitingForFinder: Task<Void, Never>?
  private var observation: NotificationCenter.ObservationToken?
  private var swipesActive = false
  var onChange: ((Set<CGDirectDisplayID>) -> Void)?
  var onWillSwitch: ((Display, UInt64) -> NSRunningApplication?)?

  func start() {
    guard observation == nil else { return }
    current = snapshot().mapValues(\.active)
    observation = NSWorkspace.shared.notificationCenter.addObserver(
      of: NSWorkspace.shared, for: .activeSpaceDidChange
    ) { [weak self] _ in await self?.observe() }
  }

  func stop() {
    observation = nil
    timer?.cancel()
    timer = nil
    waitingForFinder?.cancel()
    waitingForFinder = nil
    jumps.removeAll()
    setSwipes(false)
  }

  func setSwipes(_ value: Bool) {
    if value && !swipesActive {
      swipesActive = iss_init()
      iss_set_overlay_detection_enabled(true)
      if swipesActive {
        macwim_set_will_swipe({ index, direction, context in
          guard let context else { return false }
          return MainActor.assumeIsolated {
            Unmanaged<Spaces>.fromOpaque(context).takeUnretainedValue()
              .prepareSwipe(to: Int(index), direction: direction)
          }
        }, Unmanaged.passUnretained(self).toOpaque())
      }
      iss_set_swipe_override(swipesActive)
    } else if !value && swipesActive {
      iss_set_swipe_override(false)
      macwim_set_will_swipe(nil, nil)
      iss_destroy()
      swipesActive = false
    }
  }

  func activeSpace(on id: CGDirectDisplayID) -> UInt64? { snapshot()[id]?.active }

  func visibleWindowIDs(in space: UInt64, includeHidden: Bool = false) -> Set<UInt32> {
    guard let driver = Self.driver, let windows = driver.windows else { return [] }
    let options: UInt32 = 0x2 | (includeHidden ? 0x1 : 0)
    var requiredTags: UInt64 = 0
    var excludedTags: UInt64 = 0
    let result = windows(
      driver.connect(), 0, [NSNumber(value: space)] as CFArray, options,
      &requiredTags, &excludedTags)
    let ids = result?.takeRetainedValue() as? [NSNumber] ?? []
    return Set(ids.map(\.uint32Value))
  }

  func locations(
    of windows: [ServerWindow], hiddenIDs: Set<UInt32>, displays: [Display]
  ) -> [WindowLocation] {
    guard !windows.isEmpty else { return [] }
    let live = snapshot()
    var locations: [WindowLocation] = []
    for display in displays {
      guard let screen = live[display.id] else { continue }
      let local = windows.filter {
        DesktopGeometry.display(for: $0.frame, in: displays)?.id == display.id
      }
      guard !local.isEmpty else { continue }
      for space in screen.order where screen.desktops.contains(space) {
        var ids = visibleWindowIDs(in: space)
        // The hidden list also contains helper panels. Only admit known app windows.
        if !hiddenIDs.isEmpty {
          ids.formUnion(visibleWindowIDs(in: space, includeHidden: true).intersection(hiddenIDs))
        }
        for item in local where ids.contains(item.id) {
          locations.append(WindowLocation(
            window: item, display: display, space: space, isCurrent: space == screen.active))
        }
      }
    }
    return locations
  }

  func visit(_ location: WindowLocation) async -> Bool {
    let display = location.display
    let id = display.id
    let destination = location.space
    guard !Task.isCancelled, waitingForFinder == nil, jumps[id] == nil,
      let live = snapshot()[id], let index = live.order.firstIndex(of: live.active),
      let target = live.order.firstIndex(of: destination), live.desktops.contains(destination)
    else { return false }
    if live.active == destination { return true }
    guard !location.isCurrent, abs(target - index) <= 32 else { return false }
    if let finder = onWillSwitch?(display, destination) {
      await waitForFinder(finder)
      guard !Task.isCancelled, activeSpace(on: id) == live.active, jumps[id] == nil else {
        return false
      }
    }
    let direction = target > index ? ISSDirectionRight : ISSDirectionLeft
    postJump(to: destination, on: id, direction: direction, steps: UInt32(abs(target - index)))
    guard let jump = jumps[id] else { return false }
    while !Task.isCancelled, ContinuousClock.now < jump.expires {
      if activeSpace(on: id) == destination {
        observe()
        return current[id] == destination
      }
      guard jumps[id]?.destination == destination else { return false }
      do { try await Task.sleep(for: .milliseconds(12)) } catch { return false }
    }
    return false
  }

  func screenConfigurationChanged() {
    let live = snapshot()
    guard !live.isEmpty else { return }
    current = live.mapValues(\.active).merging(current.filter { live[$0.key] != nil }) {
      _, tracked in tracked
    }
    previous = previous.filter { live[$0.key] != nil }
  }

  // A shortcut can arrive before the notification for a completed jump.
  func reconcileJump() {
    if !jumps.isEmpty { observe() }
  }

  func switchTo(_ command: String) {
    reconcileJump()
    guard waitingForFinder == nil, let pointer = CGEvent(source: nil)?.location,
      let screen = WindowIndex.displays().first(where: { $0.frame.contains(pointer) }),
      let live = snapshot()[screen.id], let index = live.order.firstIndex(of: live.active),
      jumps[screen.id] == nil
    else { return }
    let target: Int
    switch command {
    case "previous-space": target = index - 1
    case "next-space": target = index + 1
    case "last-space":
      guard let last = previous[screen.id], let position = live.order.firstIndex(of: last) else {
        return
      }
      target = position
    default:
      guard command.hasPrefix("space-"), let number = Int(command.dropFirst(6)), number > 0
      else { return }
      target = number - 1
    }
    guard live.order.indices.contains(target), target != index else { return }
    let steps = abs(target - index)
    guard steps <= 32 else { return }
    let destination = live.order[target]
    let direction = target > index ? ISSDirectionRight : ISSDirectionLeft
    if live.desktops.contains(destination), let finder = onWillSwitch?(screen, destination) {
      switchAfterFinderHides(finder, from: live.active, on: screen.id) { [weak self] in
        self?.postJump(to: destination, on: screen.id, direction: direction, steps: UInt32(steps))
      }
    } else {
      postJump(to: destination, on: screen.id, direction: direction, steps: UInt32(steps))
    }
  }

  private func postJump(
    to destination: UInt64, on display: CGDirectDisplayID, direction: ISSDirection, steps: UInt32
  ) {
    let bounds = CGDisplayBounds(display)
    guard !bounds.isEmpty else { return }
    let pointer = CGEvent(source: nil)?.location
    let location = pointer.flatMap { bounds.contains($0) ? $0 : nil }
      ?? CGPoint(x: bounds.midX, y: bounds.midY)
    if macwim_move_spaces(direction, steps, location) {
      jumps[display] = Jump(
        destination: destination, expires: .now.advanced(by: .milliseconds(800)))
      timer?.cancel()
      timer = Task { [weak self] in
        try? await Task.sleep(for: .milliseconds(820))
        guard !Task.isCancelled else { return }
        self?.observe()
      }
    }
  }

  private func prepareSwipe(to index: Int, direction: ISSDirection) -> Bool {
    guard waitingForFinder == nil else { return true }
    guard let pointer = CGEvent(source: nil)?.location,
      let screen = WindowIndex.displays().first(where: { $0.frame.contains(pointer) }),
      let live = snapshot()[screen.id], live.order.indices.contains(index)
    else { return false }
    let destination = live.order[index]
    guard live.desktops.contains(destination), let finder = onWillSwitch?(screen, destination)
    else { return false }
    switchAfterFinderHides(finder, from: live.active, on: screen.id) { _ = iss_switch(direction) }
    return true
  }

  private func switchAfterFinderHides(
    _ finder: NSRunningApplication, from origin: UInt64, on display: CGDirectDisplayID,
    performSwitch: @escaping () -> Void
  ) {
    waitingForFinder = Task { [weak self] in
      await self?.waitForFinder(finder)
      guard let self, !Task.isCancelled else { return }
      waitingForFinder = nil
      guard activeSpace(on: display) == origin,
        let pointer = CGEvent(source: nil)?.location, CGDisplayBounds(display).contains(pointer)
      else { return }
      performSwitch()
    }
  }

  private func waitForFinder(_ finder: NSRunningApplication) async {
    let deadline = ContinuousClock.now.advanced(by: .milliseconds(120))
    while !finder.isTerminated, (!finder.isHidden || finder.isActive),
      ContinuousClock.now < deadline
    {
      do { try await Task.sleep(for: .milliseconds(8)) } catch { return }
    }
  }

  private func observe() {
    let live = snapshot()
    guard !live.isEmpty else { return }
    var changed = Set<CGDirectDisplayID>()
    for (id, spaces) in live {
      if let jump = jumps[id], jump.destination != spaces.active, jump.expires > .now { continue }
      jumps[id] = nil
      if let old = current[id], old != spaces.active {
        previous[id] = old
        changed.insert(id)
      }
      current[id] = spaces.active
    }
    iss_reset_predictions()
    if !changed.isEmpty { onChange?(changed) }
  }

  private func snapshot() -> [CGDirectDisplayID: DisplaySpaces] {
    guard let driver = Self.driver,
      let records = driver.displays(driver.connect())?.takeRetainedValue() as? [[String: Any]]
    else { return [:] }
    let displays = WindowIndex.displays()
    var result: [CGDirectDisplayID: DisplaySpaces] = [:]
    for display in displays {
      let uuid = CGDisplayCreateUUIDFromDisplayID(display.id)?.takeRetainedValue()
      let name = uuid.map { CFUUIDCreateString(nil, $0) as String }
      let record = records.first {
        guard let id = $0["Display Identifier"] as? String else { return false }
        return name.map { $0.caseInsensitiveCompare(id) == .orderedSame } == true
          || (id == "Main" && display.id == CGMainDisplayID())
      }
      guard let record,
        let active = (record["Current Space"] as? [String: Any])?["id64"] as? NSNumber,
        let spaces = record["Spaces"] as? [[String: Any]]
      else { continue }
      let order = spaces.compactMap { ($0["id64"] as? NSNumber)?.uint64Value }
      guard order.contains(active.uint64Value) else { continue }
      let desktops = spaces.compactMap { space -> UInt64? in
        guard space["type"] as? Int == 0 else { return nil }
        return (space["id64"] as? NSNumber)?.uint64Value
      }
      result[display.id] = DisplaySpaces(
        active: active.uint64Value, order: order, desktops: Set(desktops))
    }
    return result
  }
}
