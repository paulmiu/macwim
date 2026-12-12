import AppKit
@preconcurrency import ApplicationServices

@MainActor
enum WindowFocus {
  private typealias Lookup =
    @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus
  private typealias Select =
    @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UInt32, UInt32) -> CGError
  private typealias Post =
    @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) ->
    CGError

  private struct Functions {
    let lookup: Lookup
    let select: Select
    let post: Post
  }

  private static let functions: Functions? = {
    guard
      let skyLight = dlopen(
        "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
      let lookup = dlsym(dlopen(nil, RTLD_LAZY), "GetProcessForPID"),
      let select = dlsym(skyLight, "_SLPSSetFrontProcessWithOptions"),
      let post = dlsym(skyLight, "SLPSPostEventRecordTo")
    else { return nil }
    return Functions(
      lookup: unsafeBitCast(lookup, to: Lookup.self),
      select: unsafeBitCast(select, to: Select.self),
      post: unsafeBitCast(post, to: Post.self))
  }()

  // Selecting a specific window transfers menu ownership without raising the app's windows.
  static func selectWithoutRaising(id: UInt32, pid: pid_t) -> ProcessSerialNumber? {
    guard let functions else { return nil }
    var process = ProcessSerialNumber()
    guard functions.lookup(pid, &process) == 0,
      functions.select(&process, id, 0x200) == .success
    else { return nil }
    return process
  }

  static func apply(_ window: AXUIElement, id: UInt32?, pid: pid_t) {
    if NSScreen.screens.count > 1 {
      guard let id, let functions, var process = selectWithoutRaising(id: id, pid: pid)
      else { return }
      var packet = [UInt8](repeating: 0, count: 248)
      packet[4] = 248
      packet[58] = 16
      for offset in 32..<48 { packet[offset] = 255 }
      for byte in 0..<4 { packet[60 + byte] = UInt8(truncatingIfNeeded: id >> (8 * byte)) }
      for event in [UInt8(1), 2] {
        packet[8] = event
        let result = packet.withUnsafeMutableBufferPointer {
          functions.post(&process, $0.baseAddress!)
        }
        if result != .success { return }
      }
    } else {
      _ = AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
      _ = AXUIElementSetAttributeValue(window, kAXFocusedAttribute as CFString, kCFBooleanTrue)
      _ = AXUIElementSetAttributeValue(
        Accessibility.app(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }
    _ = AXUIElementPerformAction(window, kAXRaiseAction as CFString)
  }
}

extension WindowFocus {
  static var clickCount: UInt32 {
    CGEventSource.counterForEventType(.combinedSessionState, eventType: .leftMouseDown)
      &+ CGEventSource.counterForEventType(.combinedSessionState, eventType: .rightMouseDown)
      &+ CGEventSource.counterForEventType(.combinedSessionState, eventType: .otherMouseDown)
  }

  static func focusAccessory(
    _ first: ServerWindow, afterHiding app: NSRunningApplication, on screen: CGDirectDisplayID,
    valid: () -> Bool
  ) async {
    let deadline = ContinuousClock.now.advanced(by: .milliseconds(200))
    while !app.isHidden || app.isActive {
      guard ContinuousClock.now < deadline, !app.isTerminated else { return }
      do { try await Task.sleep(for: .milliseconds(6)) } catch { return }
    }
    guard valid(), let target = NSRunningApplication(processIdentifier: first.pid),
      !target.isHidden, target.activationPolicy == .accessory
    else { return }

    let stack = WindowIndex.stack()
    guard let live = stack.first(where: { $0.id == first.id && $0.pid == first.pid }),
      DesktopGeometry.display(for: live.frame, in: WindowIndex.displays())?.id == screen
    else { return }
    if target == .current {
      guard let window = NSApp.window(withWindowNumber: Int(first.id)), window.canBecomeKey else {
        return
      }
      NSApp.activate()
      window.makeKeyAndOrderFront(nil)
    } else if let window = WindowIndex.windows(pid: first.pid, in: stack, reveal: false)?
      .first(where: { $0.id == first.id && !$0.minimized })
    {
      apply(window.element, id: first.id, pid: first.pid)
    }
  }
}
