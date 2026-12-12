@preconcurrency import ApplicationServices
import Foundation

enum NewWindowMenu {
  struct Command: Sendable {
    let menu: String
    let title: String
  }

  @concurrent
  static func find(in pid: pid_t) async -> Command? {
    let app = Accessibility.app(pid)
    guard let menuBar = Accessibility.element(app, kAXMenuBarAttribute) else { return nil }
    let deadline = ContinuousClock.now.advanced(by: .milliseconds(650))
    for section in Accessibility.elements(menuBar, kAXChildrenAttribute) ?? [] {
      if Task.isCancelled || .now >= deadline { return nil }
      AXUIElementSetMessagingTimeout(section, 0.15)
      guard let name = Accessibility.value(section, kAXTitleAttribute) as? String else { continue }
      let children = items(section)
      if children.contains(where: { isCommand($0, letter: "m") }) {
        return command(in: menuBar, windowSection: name, deadline: deadline)
      }
    }
    return nil
  }

  static func press(_ command: Command, in pid: pid_t) -> Bool {
    guard let bar = Accessibility.element(Accessibility.app(pid), kAXMenuBarAttribute),
      let section = (Accessibility.elements(bar, kAXChildrenAttribute) ?? []).first(where: {
        Accessibility.value($0, kAXTitleAttribute) as? String == command.menu
      }),
      let leaf = items(section).first(where: {
        Accessibility.value($0, kAXTitleAttribute) as? String == command.title
          && isCommand($0, letter: "n")
      })
    else { return false }
    return AXUIElementPerformAction(leaf, kAXPressAction as CFString) == .success
  }

  private static func command(
    in menuBar: AXUIElement, windowSection: String, deadline: ContinuousClock.Instant
  ) -> Command? {
    for section in Accessibility.elements(menuBar, kAXChildrenAttribute) ?? [] {
      guard !Task.isCancelled, .now < deadline else { return nil }
      guard let sectionTitle = Accessibility.value(section, kAXTitleAttribute) as? String else {
        continue
      }
      for entry in items(section) {
        guard .now < deadline, isCommand(entry, letter: "n"),
          let title = Accessibility.value(entry, kAXTitleAttribute) as? String
        else { continue }
        guard
          sectionTitle == windowSection
            || title.range(of: windowSection, options: [.caseInsensitive, .diacriticInsensitive])
              != nil
        else { continue }
        return Command(menu: sectionTitle, title: title)
      }
    }
    return nil
  }

  private static func items(_ section: AXUIElement) -> [AXUIElement] {
    (Accessibility.elements(section, kAXChildrenAttribute) ?? []).flatMap { menu in
      AXUIElementSetMessagingTimeout(menu, 0.15)
      return Accessibility.elements(menu, kAXChildrenAttribute) ?? []
    }
  }

  private static func isCommand(_ element: AXUIElement, letter: String) -> Bool {
    AXUIElementSetMessagingTimeout(element, 0.15)
    return (Accessibility.value(element, kAXMenuItemCmdCharAttribute) as? String)?.lowercased()
      == letter
      && (Accessibility.value(element, kAXMenuItemCmdModifiersAttribute) as? NSNumber)?.intValue
        == 0
      && Accessibility.value(element, kAXEnabledAttribute) as? Bool != false
      && Accessibility.value(element, kAXHiddenAttribute) as? Bool != true
  }
}
