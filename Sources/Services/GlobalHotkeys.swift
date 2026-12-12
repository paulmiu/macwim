import AppKit
import Carbon.HIToolbox
import OSLog

@MainActor
final class GlobalHotkeys {
  private static let signature: OSType = 0x4D57_4D31
  private var dispatcher: EventHandlerRef?
  private struct Binding {
    let action: String
    let chord: Chord
    let options: UInt32
    var reference: EventHotKeyRef?
  }

  private let log = Logger(subsystem: "io.github.paulmiu.macwim", category: "Hotkeys")
  private var bindings: [UInt32: Binding] = [:]
  private var suspended: Set<Chord> = []
  var registeredCount: Int { bindings.values.count { $0.reference != nil } }
  var onPress: ((String) -> Void)?

  func install(_ bindings: [String: Chord], suspending exceptions: Set<Chord>) -> [String] {
    clear()
    suspended = exceptions
    guard !bindings.isEmpty else { return [] }
    guard installHandler() else { return bindings.keys.sorted() }
    return register(bindings, options: 0)
  }

  func installOverrides(_ bindings: [String: Chord]) -> [String] {
    guard !bindings.isEmpty else { return [] }
    guard installHandler() else { return bindings.keys.sorted() }
    return register(bindings, options: UInt32(kEventHotKeyExclusive))
  }

  private func register(_ shortcuts: [String: Chord], options: UInt32) -> [String] {
    var failed: [String] = []
    for (action, chord) in shortcuts.sorted(by: { $0.key < $1.key }) {
      let number = UInt32(bindings.count + 1)
      var binding = Binding(action: action, chord: chord, options: options)
      if !suspended.contains(chord) {
        guard register(&binding, number: number) else {
          failed.append(action)
          continue
        }
      }
      bindings[number] = binding
    }
    return failed
  }

  private func register(_ binding: inout Binding, number: UInt32) -> Bool {
    let id = EventHotKeyID(signature: Self.signature, id: number)
    let result = RegisterEventHotKey(
      binding.chord.carbonKeyCode, binding.chord.carbonModifiers, id,
      GetEventDispatcherTarget(), binding.options, &binding.reference)
    return result == noErr && binding.reference != nil
  }

  // Carbon consumes a registered shortcut before the terminal can receive it.
  func setSuspended(_ exceptions: Set<Chord>) {
    guard suspended != exceptions else { return }
    suspended = exceptions
    for (number, var binding) in bindings {
      if suspended.contains(binding.chord) {
        guard let reference = binding.reference else { continue }
        guard UnregisterEventHotKey(reference) == noErr else {
          log.error("Could not release terminal shortcut \(number)")
          continue
        }
        binding.reference = nil
      } else {
        guard binding.reference == nil else { continue }
        guard register(&binding, number: number) else {
          log.error("Could not restore terminal shortcut \(number)")
          continue
        }
      }
      bindings[number] = binding
    }
    log.debug("Registered \(self.registeredCount) shortcuts after terminal exceptions changed")
  }

  func clear() {
    for binding in bindings.values {
      if let reference = binding.reference { UnregisterEventHotKey(reference) }
    }
    bindings.removeAll()
    suspended.removeAll()
  }

  func tearDown() {
    clear()
    if let dispatcher { RemoveEventHandler(dispatcher) }
    dispatcher = nil
  }

  private func installHandler() -> Bool {
    if dispatcher != nil { return true }
    var event = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    let result = InstallEventHandler(
      GetEventDispatcherTarget(),
      { _, event, context in
        guard let event, let context else { return OSStatus(eventNotHandledErr) }
        return MainActor.assumeIsolated {
          Unmanaged<GlobalHotkeys>.fromOpaque(context).takeUnretainedValue().receive(event)
        }
      }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &dispatcher)
    return result == noErr
  }

  private func receive(_ event: EventRef) -> OSStatus {
    var id = EventHotKeyID()
    guard
      GetEventParameter(
        event, UInt32(kEventParamDirectObject), UInt32(typeEventHotKeyID), nil,
        MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
      id.signature == Self.signature, let binding = bindings[id.id], binding.reference != nil
    else { return OSStatus(eventNotHandledErr) }
    onPress?(binding.action)
    return noErr
  }
}

extension Chord {
  private static let functionKeys: Set<Int> = [
    kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
    kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
  ]

  init?(event: NSEvent) {
    let flags = event.modifierFlags
    let mapping: [(NSEvent.ModifierFlags, Int)] = [
      (.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey),
    ]
    let modifiers = mapping.reduce(0) { $0 | (flags.contains($1.0) ? $1.1 : 0) }
    guard
      modifiers & (controlKey | optionKey | cmdKey) != 0
        || Self.functionKeys.contains(Int(event.keyCode))
    else { return nil }
    self.init(carbonKeyCode: UInt32(event.keyCode), carbonModifiers: UInt32(modifiers))
  }

  @MainActor
  var title: String {
    let symbols: [(Int, String)] = [
      (controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘"),
    ]
    let modifierText = symbols.compactMap { carbonModifiers & UInt32($0.0) != 0 ? $0.1 : nil }
      .joined()
    let fixed: [Int: String] = [
      kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
      kVK_Return: "↵", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Escape: "Esc", kVK_Delete: "⌫",
      kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5",
      kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10",
      kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15",
      kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
    ]
    if let label = fixed[Int(carbonKeyCode)] { return modifierText + label }
    let name = character() ?? "#\(carbonKeyCode)"
    return modifierText + name
  }

  @MainActor
  private func character() -> String? {
    guard let input = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
      let property = TISGetInputSourceProperty(input, kTISPropertyUnicodeKeyLayoutData)
    else { return nil }
    let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
    guard let bytes = CFDataGetBytePtr(data) else { return nil }
    let keyboard = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
    var deadKey: UInt32 = 0
    var length = 0
    var output = [UniChar](repeating: 0, count: 8)
    let result = UCKeyTranslate(
      keyboard, UInt16(truncatingIfNeeded: carbonKeyCode), UInt16(kUCKeyActionDisplay), 0,
      UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask),
      &deadKey, output.count, &length, &output)
    return result == noErr && length > 0
      ? String(decoding: output.prefix(length), as: UTF16.self).uppercased() : nil
  }
}
