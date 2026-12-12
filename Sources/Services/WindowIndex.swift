import AppKit
@preconcurrency import ApplicationServices

@MainActor
enum WindowIndex {
  struct Window {
    let element: AXUIElement
    let id: UInt32?
    let frame: CGRect
    let rank: Int?
    let minimized: Bool
  }

  static func displays() -> [Display] {
    NSScreen.screens.compactMap { screen in
      let key = NSDeviceDescriptionKey("NSScreenNumber")
      guard let id = (screen.deviceDescription[key] as? NSNumber)?.uint32Value else { return nil }
      let frame = CGDisplayBounds(id)
      let visible = screen.visibleFrame
      let usable = CGRect(
        x: frame.minX + (visible.minX - screen.frame.minX),
        y: frame.minY + (screen.frame.maxY - visible.maxY),
        width: visible.width, height: visible.height)
      return Display(id: id, frame: frame, usable: usable)
    }
  }

  static func stack(_ options: CGWindowListOption = .optionOnScreenOnly) -> [ServerWindow] {
    let raw = CGWindowListCopyWindowInfo(options.union(.excludeDesktopElements), 0)
    return (raw as? [[String: Any]] ?? []).enumerated().compactMap { rank, info in
      guard info[kCGWindowLayer as String] as? Int == 0,
        let id = info[kCGWindowNumber as String] as? UInt32,
        let pid = info[kCGWindowOwnerPID as String] as? pid_t,
        let bounds = info[kCGWindowBounds as String] as? NSDictionary,
        let frame = CGRect(dictionaryRepresentation: bounds), frame.width >= 100, frame.height >= 60
      else { return nil }
      return ServerWindow(id: id, pid: pid, frame: frame, rank: rank)
    }
  }

  static func windows(pid: pid_t, in stack: [ServerWindow], reveal: Bool = true) -> [Window]? {
    let records = stack.filter { $0.pid == pid }
    return Accessibility.windows(Accessibility.app(pid), exposeElectronWindows: reveal)?.compactMap
    { element -> Window? in
      AXUIElementSetMessagingTimeout(element, 0.2)
      guard Accessibility.isOrdinary(element), let frame = Accessibility.frame(element),
        frame.width >= 100, frame.height >= 60
      else { return nil }
      let id = Accessibility.id(element)
      let matching =
        id.map { id in records.filter { $0.id == id } }
        ?? records.filter { match($0.frame, frame) }
      return Window(
        element: element, id: id, frame: frame,
        rank: matching.count == 1 ? matching.first?.rank : nil,
        minimized: Accessibility.isMinimized(element))
    }.sorted { ($0.rank ?? Int.max) < ($1.rank ?? Int.max) }
  }

  static func focused(_ app: NSRunningApplication) -> AXUIElement? {
    guard app.isActive else { return nil }
    return Accessibility.element(
      Accessibility.app(app.processIdentifier), kAXFocusedWindowAttribute)
  }

  private static func match(_ first: CGRect, _ second: CGRect) -> Bool {
    abs(first.minX - second.minX) < 2 && abs(first.minY - second.minY) < 2
      && abs(first.width - second.width) < 2 && abs(first.height - second.height) < 2
  }
}
