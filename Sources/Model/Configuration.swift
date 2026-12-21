import Carbon.HIToolbox
import Foundation

struct Chord: Codable, Hashable {
  let carbonKeyCode: UInt32
  let carbonModifiers: UInt32

  func adding(_ modifier: ShortcutModifier) -> Chord? {
    let mask = modifier.carbonMask
    guard carbonModifiers & mask == 0 else { return nil }
    return Chord(carbonKeyCode: carbonKeyCode, carbonModifiers: carbonModifiers | mask)
  }
}

struct TerminalShortcuts: Codable, Equatable {
  enum Mode: String, Codable {
    case none, selected, all
  }

  var mode: Mode = .selected
  var selected: Set<String> = ["H", "I", "J", "K", "L", "M", "N", "U"]

  static let letters: [(name: String, code: Int)] = [
    ("A", kVK_ANSI_A), ("B", kVK_ANSI_B), ("C", kVK_ANSI_C), ("D", kVK_ANSI_D),
    ("E", kVK_ANSI_E), ("F", kVK_ANSI_F), ("G", kVK_ANSI_G), ("H", kVK_ANSI_H),
    ("I", kVK_ANSI_I), ("J", kVK_ANSI_J), ("K", kVK_ANSI_K), ("L", kVK_ANSI_L),
    ("M", kVK_ANSI_M), ("N", kVK_ANSI_N), ("O", kVK_ANSI_O), ("P", kVK_ANSI_P),
    ("Q", kVK_ANSI_Q), ("R", kVK_ANSI_R), ("S", kVK_ANSI_S), ("T", kVK_ANSI_T),
    ("U", kVK_ANSI_U), ("V", kVK_ANSI_V), ("W", kVK_ANSI_W), ("X", kVK_ANSI_X),
    ("Y", kVK_ANSI_Y), ("Z", kVK_ANSI_Z),
  ]

  private static let terminals: Set<String> = [
    "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty",
    "dev.warp.Warp-Stable", "net.kovidgoyal.kitty", "com.github.wez.wezterm",
    "org.alacritty", "co.zeit.hyper", "org.tabby", "com.cmuxterm.app",
  ]

  static func isTerminal(_ bundleID: String?) -> Bool {
    guard let bundleID else { return false }
    return terminals.contains(bundleID)
  }

  func chords(for bundleID: String?) -> Set<Chord> {
    guard mode != .none, Self.isTerminal(bundleID) else { return [] }
    return Set(Self.letters.compactMap { letter in
      guard mode == .all || selected.contains(letter.name) else { return nil }
      return Chord(carbonKeyCode: UInt32(letter.code), carbonModifiers: UInt32(controlKey))
    })
  }
}

enum ShortcutModifier: String, CaseIterable, Codable {
  case shift, option, control, command

  var carbonMask: UInt32 {
    switch self {
    case .shift: UInt32(shiftKey)
    case .option: UInt32(optionKey)
    case .control: UInt32(controlKey)
    case .command: UInt32(cmdKey)
    }
  }
}

enum WindowPlacement: String, CaseIterable, Codable {
  case leftHalf, rightHalf, topHalf, bottomHalf, maximized

  var title: String {
    switch self {
    case .leftHalf: "Left half"
    case .rightHalf: "Right half"
    case .topHalf: "Top half"
    case .bottomHalf: "Bottom half"
    case .maximized: "Maximized"
    }
  }
}

struct ApplicationRule: Codable, Equatable {
  var shortcut: Chord?
  var toggle = false
  var autoHide = false
  var move = false
  var placement: WindowPlacement?
  var autoSwitch: Bool?

  var switchesSpaces: Bool {
    get { autoSwitch == true }
    set { autoSwitch = newValue ? true : nil }
  }
}

enum DisplayTarget: String, CaseIterable, Codable {
  case mousePointer
  case focusedWindow
}

struct Configuration: Codable, Equatable {
  var applications: [String: ApplicationRule] = [:]
  var spaces: [String: Chord] = [:]
  var displayTarget: DisplayTarget = .mousePointer
  var pointerModifier: ShortcutModifier?
  private var terminalShortcuts: TerminalShortcuts?
  var terminalExceptions: TerminalShortcuts {
    get { terminalShortcuts ?? TerminalShortcuts() }
    set { terminalShortcuts = newValue }
  }

  var instantSwipes = false
  var showsMenuBar = true
  var enabled = false

  static let spaceCommands =
    ["previous-space", "next-space", "last-space"] + (1...10).map { "space-\($0)" }

  var shortcutCount: Int { applications.values.filter { $0.shortcut != nil }.count + spaces.count }

  var windowControlTargets: Set<String> {
    Set(applications.compactMap { id, rule in
      rule.shortcut != nil || rule.autoHide ? id : nil
    })
  }

  var pointerShortcuts: [String: Chord] {
    guard let pointerModifier else { return [:] }
    let assigned = Set(spaces.values).union(applications.values.compactMap(\.shortcut))
    var shortcuts: [String: Chord] = [:]
    for (bundle, rule) in applications {
      guard let chord = rule.shortcut?.adding(pointerModifier), !assigned.contains(chord) else {
        continue
      }
      shortcuts[bundle] = chord
    }
    return shortcuts
  }
}

enum TinycastImport {
  private struct Binding: Decodable {
    struct Combo: Decodable {
      let _0: Chord
    }
    let combo: Combo?
  }

  static func configuration(from values: [String: Any]) -> Configuration {
    var configuration = Configuration()
    let toggles = Set(values["toggleAppVisibility"] as? [String] ?? [])
    let auto = Set(values["autoHideAppsOnSpaceChange"] as? [String] ?? [])
    let moves = Set(values["moveAppsToCurrentDisplay"] as? [String] ?? [])
    let bound = Set(values["boundAppBundleIDs"] as? [String] ?? [])
    let appIDs = toggles.union(auto).union(moves).union(bound)
    for id in appIDs {
      configuration.applications[id] = ApplicationRule(
        shortcut: shortcut(values["hotkey.app.\(id)"]),
        toggle: toggles.contains(id), autoHide: auto.contains(id), move: moves.contains(id))
    }
    for command in Configuration.spaceCommands {
      configuration.spaces[command] = shortcut(values["hotkey.windowCommand.\(command)"])
    }
    if let target = values["appShortcutDisplayTarget"] as? String {
      configuration.displayTarget = DisplayTarget(rawValue: target) ?? .mousePointer
    }
    configuration.instantSwipes = values["instantSpaceSwipes"] as? Bool ?? false
    return configuration
  }

  private static func shortcut(_ value: Any?) -> Chord? {
    guard let source = value as? String else { return nil }
    return (try? JSONDecoder().decode(Binding.self, from: Data(source.utf8)))?.combo?._0
  }
}

struct WindowAccess: Equatable {
  static let unchecked = WindowAccess(targets: [], trusted: false) { _ in false }
  let granted: Bool
  let missing: Set<String>
  let allApplications: Bool?

  init(
    targets: Set<String>, trusted: Bool, allApplications: Bool? = nil,
    allows: (String) -> Bool
  ) {
    self.allApplications = allApplications
    missing = allApplications == true ? [] : targets.filter { !allows($0) }
    granted = allApplications == true || trusted || missing.count < targets.count
  }

  var needsSetup: Bool { !granted || !missing.isEmpty }
}
