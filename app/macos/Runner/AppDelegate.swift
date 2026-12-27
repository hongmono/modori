import Cocoa
import FlutterMacOS
import WebKit

let productName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ProcessInfo.processInfo.processName

@main
enum Modori {
  static func main() {
    if CommandLine.arguments.contains("--verify-alerts") {
      exit(MacAlerts.runSelfTest() ? 0 : 1)
    }
    if CommandLine.arguments.contains(SoundDevices.flag) {
      exit(SoundDevices.open() ? 0 : 1)
    }
    ProcessInfo.processInfo.processName = productName
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    withExtendedLifetime(delegate) { app.run() }
  }
}

final class AppDelegate: FlutterAppDelegate {
  private var window: MainFlutterWindow!
  private var status: NSStatusItem!
  private var desktop: FlutterMethodChannel!
  private var alerts: MacAlerts!
  private var pet: DesktopPet!
  private var microphone: Microphone!
  private var call: CallAccess!

  override func applicationDidFinishLaunching(_ notification: Notification) {
    let controller = FlutterViewController()
    window = MainFlutterWindow(contentViewController: controller)
    window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
    controller.backgroundColor = .clear
    window.isReleasedWhenClosed = false
    window.title = productName
    window.minSize = NSSize(width: 370, height: 420)
    let screen = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1280, height: 840)
    window.setContentSize(NSSize(width: min(1280, screen.width - 36), height: min(800, screen.height - 70)))
    window.center()
    window.setFrameAutosaveName("Mochi")
    RegisterGeneratedPlugins(registry: controller)
    let registrar = controller.registrar(forPlugin: "ModoriDesktop")
    let messenger = registrar.messenger
    registrar.register(HtmlSpaceFactory(messenger), withId: "modori/html")
    desktop = FlutterMethodChannel(name: "modori/desktop", binaryMessenger: messenger)
    window.attach(messenger, desktop: desktop)
    MacUpdate.register(messenger)
    status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    status.button?.image = NSImage(systemSymbolName: "bubble.left.fill", accessibilityDescription: productName)
    status.button?.imagePosition = .imageLeading
    status.button?.target = self
    status.button?.action = #selector(showWindow)
    alerts = MacAlerts(messenger, window, status)
    pet = DesktopPet(messenger, window)
    microphone = Microphone(messenger)
    call = CallAccess(messenger)
    installMenu()
    window.makeKeyAndOrderFront(nil)
  }

  private func installMenu() {
    let bar = NSMenu()
    func menu(_ title: String) -> NSMenu {
      let m = NSMenu(title: title)
      bar.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = m
      return m
    }
    func shortcut(_ menu: NSMenu, _ title: String, _ key: String, _ action: String) {
      let item = menu.addItem(withTitle: title, action: #selector(dispatchShortcut(_:)), keyEquivalent: key)
      item.representedObject = action
      item.target = self
    }
    let app = menu(productName)
    shortcut(app, "설정…", ",", "settings")
    app.addItem(.separator())
    app.addItem(withTitle: "\(productName) 가리기", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    app.addItem(withTitle: "\(productName) 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    let file = menu("파일")
    shortcut(file, "파일 첨부…", "u", "attach")
    let edit = menu("편집")
    for (title, action, key) in [("실행 취소", "undo:", "z"), ("다시 실행", "redo:", "Z"),
                                  ("잘라내기", "cut:", "x"), ("복사", "copy:", "c"),
                                  ("붙여넣기", "paste:", "v"), ("전체 선택", "selectAll:", "a")] {
      edit.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
    }
    shortcut(edit, "명령 열기", "/", "commands")
    shortcut(edit, "메시지 입력", "l", "focusComposer")
    let view = menu("보기")
    shortcut(view, "방 이동…", "k", "rooms")
    shortcut(view, "사이드바 토글", "b", "toggleSidebar")
    shortcut(view, "오른쪽 칸 토글", "b", "toggleProfilePanel")
    view.items.last?.keyEquivalentModifierMask = [.command, .option]
    shortcut(view, "새로고침", "r", "refresh")
    shortcut(view, "대화 맨 위로", String(UnicodeScalar(NSUpArrowFunctionKey)!), "top")
    shortcut(view, "대화 맨 아래로", String(UnicodeScalar(NSDownArrowFunctionKey)!), "bottom")
    let channels = NSMenu()
    view.addItem(withTitle: "사이드바 이동", action: nil, keyEquivalent: "").submenu = channels
    for i in 1...9 { shortcut(channels, "\(i)번째 항목", String(i), "channel\(i)") }
    let windows = menu("창")
    windows.addItem(withTitle: "최소화", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
    windows.addItem(withTitle: "닫기", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    windows.addItem(withTitle: "\(productName) 열기", action: #selector(showWindow), keyEquivalent: "").target = self
    NSApp.mainMenu = bar
  }

  private func isInsideWebView(_ responder: NSResponder?) -> Bool {
    var current = responder as? NSView
    while let view = current {
      if view is WKWebView { return true }
      current = view.superview
    }
    return false
  }

  @objc private func dispatchShortcut(_ sender: NSMenuItem) {
    guard let action = sender.representedObject as? String else { return }
    if let input = window.firstResponder as? NSTextInputClient, input.hasMarkedText() { return }
    if !window.isVisible { showWindow() }
    desktop.invokeMethod(action, arguments: nil) { [weak self] result in
      guard let self, action == "focusComposer", result as? Bool == true else { return }
      if self.isInsideWebView(self.window.firstResponder),
         let flutterView = self.window.contentViewController?.view {
        self.window.makeFirstResponder(flutterView)
        self.desktop.invokeMethod("refocusComposer", arguments: nil)
      }
    }
  }
  @objc private func showWindow() { window.reveal() }

  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    showWindow()
    return true
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
}
