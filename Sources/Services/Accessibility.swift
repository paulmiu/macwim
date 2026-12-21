import AppKit
@preconcurrency import ApplicationServices

enum Accessibility {
  static var trusted: Bool { AXIsProcessTrusted() }

  enum Request {
    case allApplications
    case selected(Set<String>)
  }

  static func windowAccess(for targets: Set<String>) -> WindowAccess {
    let generalTrust = trusted
    guard let key = MacWimAccessTargetKey(), let all = MacWimAllApplicationsTarget() else {
      return WindowAccess(targets: targets, trusted: generalTrust) { _ in generalTrust }
    }
    let unrestricted = AXIsProcessTrustedWithOptions([key as String: all] as CFDictionary)
    return WindowAccess(targets: targets, trusted: generalTrust, allApplications: unrestricted) {
      AXIsProcessTrustedWithOptions([key as String: $0] as CFDictionary)
    }
  }

  static func request(_ scope: Request) -> Bool {
    let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
    var options: [String: Any] = [prompt: true]
    if let key = MacWimAccessTargetKey() {
      switch scope {
      case .allApplications:
        options[key as String] = MacWimAllApplicationsTarget()
      case .selected(let targets):
        guard !targets.isEmpty else { return false }
        options[key as String] = targets.sorted()
      }
    }
    return AXIsProcessTrustedWithOptions(options as CFDictionary)
  }

  @MainActor
  static func openPrivacySettings(for scope: Request) -> Bool {
    // Register the request so macWim appears in the Add menu even when macOS omits the alert.
    _ = request(scope)
    guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    else { return false }
    return NSWorkspace.shared.open(url)
  }

  static func app(_ pid: pid_t) -> AXUIElement {
    let element = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(element, 0.2)
    return element
  }

  static func value(_ object: AXUIElement, _ name: String) -> CFTypeRef? {
    var result: CFTypeRef?
    return AXUIElementCopyAttributeValue(object, name as CFString, &result) == .success
      ? result : nil
  }

  static func element(_ object: AXUIElement, _ name: String) -> AXUIElement? {
    guard let result = value(object, name), CFGetTypeID(result) == AXUIElementGetTypeID() else {
      return nil
    }
    return unsafeDowncast(result, to: AXUIElement.self)
  }

  static func elements(_ object: AXUIElement, _ name: String) -> [AXUIElement]? {
    value(object, name) as? [AXUIElement]
  }

  static func windows(_ application: AXUIElement, exposeElectronWindows: Bool = false)
    -> [AXUIElement]?
  {
    let windows = elements(application, kAXWindowsAttribute)
    guard exposeElectronWindows, windows?.isEmpty != false else { return windows }
    let attribute = "AXManualAccessibility" as CFString
    guard AXUIElementSetAttributeValue(application, attribute, kCFBooleanTrue) == .success else {
      return windows
    }
    defer { _ = AXUIElementSetAttributeValue(application, attribute, kCFBooleanFalse) }
    return elements(application, kAXWindowsAttribute) ?? windows
  }

  static func frame(_ window: AXUIElement) -> CGRect? {
    var position = CGPoint.zero
    var size = CGSize.zero
    guard let pointValue = axValue(window, kAXPositionAttribute),
      let sizeValue = axValue(window, kAXSizeAttribute),
      AXValueGetValue(pointValue, .cgPoint, &position),
      AXValueGetValue(sizeValue, .cgSize, &size)
    else { return nil }
    return CGRect(origin: position, size: size)
  }

  static func move(_ window: AXUIElement, to newPosition: CGPoint) -> Bool {
    var position = newPosition
    guard let value = AXValueCreate(.cgPoint, &position) else { return false }
    return AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value) == .success
  }

  static func resize(_ window: AXUIElement, to newSize: CGSize) {
    var size = newSize
    if let value = AXValueCreate(.cgSize, &size) {
      _ = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value)
    }
  }

  @MainActor
  static func whileMoving<Value>(_ app: AXUIElement, _ operation: () -> Value) -> Value {
    let name = "AXEnhancedUserInterface"
    let suppress = !NSWorkspace.shared.isVoiceOverEnabled && value(app, name) as? Bool == true
    if suppress { _ = AXUIElementSetAttributeValue(app, name as CFString, kCFBooleanFalse) }
    defer {
      if suppress { _ = AXUIElementSetAttributeValue(app, name as CFString, kCFBooleanTrue) }
    }
    return operation()
  }

  private static func axValue(_ window: AXUIElement, _ attribute: String) -> AXValue? {
    guard let result = value(window, attribute), CFGetTypeID(result) == AXValueGetTypeID() else {
      return nil
    }
    return unsafeDowncast(result, to: AXValue.self)
  }

  private typealias WindowNumber =
    @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
  private static let readWindowNumber: WindowNumber? = {
    guard let address = dlsym(dlopen(nil, RTLD_LAZY), "_AXUIElementGetWindow") else { return nil }
    return unsafeBitCast(address, to: WindowNumber.self)
  }()

  static func id(_ window: AXUIElement) -> CGWindowID? {
    var id: CGWindowID = 0
    return readWindowNumber?(window, &id) == .success && id != 0 ? id : nil
  }

  static func isMinimized(_ element: AXUIElement) -> Bool {
    value(element, kAXMinimizedAttribute) as? Bool == true
  }

  static func isOrdinary(_ element: AXUIElement) -> Bool {
    value(element, kAXRoleAttribute) as? String == kAXWindowRole as String
      && value(element, "AXFullScreen") as? Bool != true
      && (value(element, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole as String
        || self.element(element, kAXMinimizeButtonAttribute) != nil)
  }
}
