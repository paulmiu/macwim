import Carbon.HIToolbox
import CoreGraphics
import Foundation

@main
enum ModelTests {
  static func main() throws {
    let sample = #"{"combo":{"_0":{"carbonKeyCode":40,"carbonModifiers":4096}}}"#
    let migrated = TinycastImport.configuration(from: [
      "boundAppBundleIDs": ["com.apple.finder", "com.example.untouched"],
      "hotkey.app.com.apple.finder": sample,
      "hotkey.windowCommand.space-5": sample,
      "hotkey.clipboardHistory": sample,
      "autoHideAppsOnSpaceChange": ["com.example.automatic"],
      "toggleAppVisibility": ["com.apple.finder"],
      "moveAppsToCurrentDisplay": ["com.apple.finder"],
      "appShortcutDisplayTarget": "focusedWindow",
      "instantSpaceSwipes": true,
    ])
    precondition(migrated.shortcutCount == 2)
    testWindowAccess(migrated)
    precondition(migrated.applications["com.apple.finder"]?.toggle == true)
    precondition(migrated.applications["com.apple.finder"]?.move == true)
    precondition(migrated.applications["com.apple.finder"]?.placement == nil)
    let legacy = try JSONDecoder().decode(
      ApplicationRule.self, from: Data(#"{"toggle":true,"move":false,"autoHide":true}"#.utf8))
    precondition(!legacy.switchesSpaces && legacy.toggle && legacy.autoHide)
    precondition(migrated.pointerModifier == nil && migrated.pointerShortcuts.isEmpty)
    precondition(migrated.applications["com.example.automatic"]?.autoHide == true)
    precondition(migrated.applications["com.example.automatic"]?.toggle == false)
    precondition(
      migrated.displayTarget == .focusedWindow && migrated.instantSwipes && !migrated.enabled)
    let root = URL.temporaryDirectory.appending(path: "macwim-tests-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let storage = Storage(directory: root)
    try storage.write(migrated, to: storage.settings)
    let reloaded = try storage.load(Configuration.self, from: storage.settings)
    precondition(migrated == reloaded)
    let finder = "com.apple.finder"
    let finderChord = Chord(carbonKeyCode: 40, carbonModifiers: 4096)
    let shiftedFinder = Chord(carbonKeyCode: 40, carbonModifiers: 4608)
    for id in ["com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty"] {
      precondition(TerminalShortcuts.isTerminal(id))
    }
    precondition(!TerminalShortcuts.isTerminal("com.microsoft.VSCode"))
    precondition(!TerminalShortcuts.isTerminal("com.example.Terminal"))
    precondition(!TerminalShortcuts.isTerminal(nil))
    try testTerminalExceptions(reloaded)
    var customized = migrated
    customized.pointerModifier = .shift
    customized.applications[finder]?.placement = .leftHalf
    customized.applications[finder]?.switchesSpaces = true
    precondition(customized.pointerShortcuts == [finder: shiftedFinder])
    customized.spaces["next-space"] = shiftedFinder
    precondition(customized.pointerShortcuts.isEmpty)
    customized.spaces.removeValue(forKey: "next-space")
    customized.applications["com.example.colliding"] = ApplicationRule(shortcut: shiftedFinder)
    precondition(customized.pointerShortcuts.isEmpty)
    precondition(finderChord.adding(.control) == nil)
    try storage.write(customized, to: storage.settings)
    let restored = try storage.load(Configuration.self, from: storage.settings)
    precondition(restored == customized && restored.applications[finder]?.switchesSpaces == true)
    var cleared = ApplicationRule()
    cleared.switchesSpaces = true
    cleared.switchesSpaces = false
    precondition(cleared == ApplicationRule())

    let left = Display(
      id: 1, frame: CGRect(x: 0, y: 0, width: 1400, height: 900),
      usable: CGRect(x: 0, y: 32, width: 1400, height: 848))
    let right = Display(
      id: 2, frame: CGRect(x: 1400, y: 0, width: 1920, height: 1080),
      usable: CGRect(x: 1400, y: 32, width: 1920, height: 1020))
    let window = CGRect(x: 1250, y: 200, width: 740, height: 500)
    precondition(DesktopGeometry.display(for: window, in: [left, right])?.id == right.id)
    let fitted = DesktopGeometry.fitted(CGSize(width: 2400, height: 1400), to: left)
    precondition(left.usable.contains(fitted) && fitted.width <= 1400)
    precondition(
      DesktopGeometry.frame(for: .rightHalf, on: right)
        == CGRect(x: 2360, y: 32, width: 960, height: 1020))
    let top = DesktopGeometry.frame(for: .topHalf, on: right)
    let bottom = DesktopGeometry.frame(for: .bottomHalf, on: right)
    precondition(top.minY == right.usable.minY && top.maxY == bottom.minY)
    precondition(top.union(bottom) == right.usable)
    precondition(DesktopGeometry.frame(for: .maximized, on: right) == right.usable)
    let stack = [
      ServerWindow(id: 1, pid: 10, frame: left.usable, rank: 0),
      ServerWindow(id: 2, pid: 20, frame: right.usable, rank: 1),
      ServerWindow(id: 3, pid: 30, frame: left.usable, rank: 2),
      ServerWindow(id: 4, pid: 10, frame: left.usable, rank: 3),
      ServerWindow(id: 5, pid: 40, frame: left.usable, rank: 4),
      ServerWindow(id: 6, pid: 50, frame: left.usable, rank: 5),
      ServerWindow(id: 7, pid: 60, frame: left.usable, rank: 6),
    ]
    func handoff(on display: Display, owners: Set<pid_t>) -> AccessoryHandoff? {
      AccessoryHandoff(
        in: stack, hiding: 10, on: display.id, displays: [left, right],
        isAccessory: owners.contains)
    }
    let pair = handoff(on: left, owners: [30, 40, 60])
    precondition(pair?.front.id == 3 && pair?.menuOwner?.id == 6)
    precondition(handoff(on: left, owners: [40]) == nil)
    let single = handoff(on: left, owners: [30])
    precondition(single?.front.id == 3 && single?.menuOwner?.id == 5)
    let isolated = handoff(on: right, owners: [20, 30])
    precondition(isolated?.front.id == 2 && isolated?.menuOwner == nil)
    var history = WindowHistory()
    func location(_ index: Int, _ display: Display, _ space: UInt64, current: Bool = false)
      -> WindowLocation
    {
      WindowLocation(window: stack[index], display: display, space: space, isCurrent: current)
    }
    let away = [location(0, left, 55), location(3, left, 22), location(1, right, 11)]
    precondition(history.preferred(in: [], target: left.id) == nil)
    precondition(history.preferred(in: away, target: left.id)?.space == 55)
    history.record(pid: 10, id: 4)
    history.record(pid: 20, id: 2)
    precondition(history.preferred(in: away, target: left.id)?.space == 11)
    precondition(history.preferred(in: Array(away.prefix(2)), target: left.id)?.space == 22)
    history.record(pid: 90, id: 1)
    let local = away + [location(0, left, 77, current: true)]
    precondition(history.preferred(in: local, target: left.id)?.space == 77)
    print("Window access, settings, terminal shortcuts, shortcut overrides, placement, accessory stacking and Auto-switch passed.")
  }

  private static func testTerminalExceptions(_ existing: Configuration) throws {
    let terminal = "com.apple.Terminal"
    func control(_ code: Int) -> Chord {
      Chord(carbonKeyCode: UInt32(code), carbonModifiers: UInt32(controlKey))
    }

    var config = existing
    let defaults = config.terminalExceptions
    precondition(defaults.mode == .selected)
    let initial = [kVK_ANSI_H, kVK_ANSI_I, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L, kVK_ANSI_M,
                   kVK_ANSI_N, kVK_ANSI_U].map(control)
    precondition(defaults.chords(for: terminal) == Set(initial))
    config.terminalExceptions.selected = ["A", "R"]
    let custom = config.terminalExceptions.chords(for: "com.googlecode.iterm2")
    precondition(custom == [control(kVK_ANSI_A), control(kVK_ANSI_R)])
    config.terminalExceptions.mode = .none
    precondition(config.terminalExceptions.chords(for: terminal).isEmpty)
    config.terminalExceptions.mode = .all
    let all = config.terminalExceptions.chords(for: terminal)
    precondition(all.count == 26 && all.isSuperset(of: initial) && all.isSuperset(of: custom))
    precondition(config.terminalExceptions.chords(for: "com.microsoft.VSCode").isEmpty)
    precondition(config.terminalExceptions.chords(for: nil).isEmpty)
    for code in [kVK_ANSI_Semicolon, kVK_ANSI_1, kVK_LeftArrow, kVK_Return] {
      precondition(!all.contains(control(code)))
    }
    for chord in all {
      precondition(chord.carbonModifiers == UInt32(controlKey))
      for modifier in [ShortcutModifier.shift, .command, .option] {
        precondition(!all.contains(chord.adding(modifier)!))
      }
    }
    let data = try JSONEncoder().encode(config)
    var restored = try JSONDecoder().decode(Configuration.self, from: data)
    precondition(restored == config)
    restored.terminalExceptions.mode = .selected
    precondition(restored.terminalExceptions.chords(for: terminal) == custom)
    restored.terminalExceptions.selected.removeAll()
    precondition(restored.terminalExceptions.chords(for: terminal).isEmpty)
  }

  static func testWindowAccess(_ configuration: Configuration) {
    var config = configuration
    config.applications["com.example.inactive"] = ApplicationRule(toggle: true)
    let targets = config.windowControlTargets
    precondition(targets == ["com.apple.finder", "com.example.automatic"])
    let none = WindowAccess(targets: targets, trusted: false) { _ in false }
    precondition(!none.granted && none.needsSetup && none.missing == targets)
    let some = WindowAccess(targets: targets, trusted: true) { $0 == "com.apple.finder" }
    precondition(some.granted && some.needsSetup && some.missing == ["com.example.automatic"])
    let all = WindowAccess(targets: targets, trusted: true, allApplications: false) { _ in true }
    precondition(all.granted && !all.needsSetup && all.allApplications == false)
    let broader = targets.union(["com.example.future"])
    let scoped = WindowAccess(targets: broader, trusted: true, allApplications: false) {
      targets.contains($0)
    }
    precondition(scoped.needsSetup && scoped.missing == ["com.example.future"])
    let full = WindowAccess(targets: broader, trusted: true, allApplications: true) { _ in
      preconditionFailure("An all-apps grant covers new targets.")
    }
    precondition(full.granted && full.allApplications == true && !full.needsSetup)
    precondition(none.allApplications == nil)
    let empty = WindowAccess(targets: [], trusted: false) { _ in true }
    precondition(!empty.granted && empty.needsSetup)
  }
}
