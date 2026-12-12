import CoreGraphics

struct Display: Equatable {
  let id: CGDirectDisplayID
  let frame: CGRect
  let usable: CGRect
}

enum DesktopGeometry {
  static func display(for window: CGRect, in displays: [Display]) -> Display? {
    var best: Display?
    var overlap = CGFloat.zero
    for display in displays {
      let area = area(of: window, on: display.frame)
      if area > overlap {
        best = display
        overlap = area
      }
    }
    return best
  }

  static func area(of frame: CGRect, on display: CGRect) -> CGFloat {
    let shared = frame.intersection(display)
    return shared.isNull ? 0 : shared.width * shared.height
  }

  static func fitted(_ size: CGSize, to display: Display) -> CGRect {
    let bounds = display.usable
    let ratio = min(1, bounds.width / size.width, bounds.height / size.height)
    let width = (size.width * ratio).rounded(.down)
    let height = (size.height * ratio).rounded(.down)
    return CGRect(
      x: (bounds.midX - width / 2).rounded(), y: (bounds.midY - height / 2).rounded(),
      width: width, height: height)
  }

  static func frame(for placement: WindowPlacement, on display: Display) -> CGRect {
    let bounds = display.usable
    let halfWidth = (bounds.width / 2).rounded(.down)
    let halfHeight = (bounds.height / 2).rounded(.down)
    switch placement {
    case .leftHalf: return bounds.divided(atDistance: halfWidth, from: .minXEdge).slice
    case .rightHalf: return bounds.divided(atDistance: halfWidth, from: .minXEdge).remainder
    case .topHalf: return bounds.divided(atDistance: halfHeight, from: .minYEdge).slice
    case .bottomHalf: return bounds.divided(atDistance: halfHeight, from: .minYEdge).remainder
    case .maximized: return bounds
    }
  }
}

struct ServerWindow {
  let id: UInt32
  let pid: pid_t
  let frame: CGRect
  let rank: Int
}

struct AccessoryHandoff {
  let front: ServerWindow
  let menuOwner: ServerWindow?

  init?(
    in stack: [ServerWindow], hiding pid: pid_t, on display: CGDirectDisplayID, displays: [Display],
    isAccessory: (pid_t) -> Bool
  ) {
    var first: ServerWindow?
    var owner: ServerWindow?
    for window in stack where window.pid != pid {
      guard DesktopGeometry.display(for: window.frame, in: displays)?.id == display else { continue }
      if !isAccessory(window.pid) {
        owner = window
        break
      }
      if first == nil { first = window }
    }
    guard let first else { return nil }
    front = first
    menuOwner = owner
  }
}

struct WindowLocation {
  let window: ServerWindow
  let display: Display
  let space: UInt64
  let isCurrent: Bool
}

struct WindowHistory {
  private struct Key: Equatable {
    let pid: pid_t
    let id: UInt32
  }

  private var recent: [Key] = []

  mutating func record(pid: pid_t, id: UInt32) {
    let key = Key(pid: pid, id: id)
    guard recent.first != key else { return }
    recent.removeAll { $0 == key }
    recent.insert(key, at: 0)
    if recent.count > 128 { recent.removeLast() }
  }

  func preferred(in locations: [WindowLocation], target: CGDirectDisplayID) -> WindowLocation? {
    func priority(_ location: WindowLocation) -> (Int, Int, Int) {
      let window = location.window
      let index = recent.firstIndex(of: Key(pid: window.pid, id: window.id))
      let locality = location.isCurrent ? (location.display.id == target ? 0 : 1) : 2
      return (locality, index ?? Int.max, window.rank)
    }
    return locations.min { priority($0) < priority($1) }
  }
}
