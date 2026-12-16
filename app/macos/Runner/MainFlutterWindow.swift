import Cocoa
import FlutterMacOS

final class MainFlutterWindow: NSWindow, NSWindowDelegate, NSDraggingDestination {
  private var composer: FlutterMethodChannel!

  private var chrome: FlutterMethodChannel!
  private var desktop: FlutterMethodChannel!
  private var mouseDownEvent: NSEvent?

  func attach(_ messenger: FlutterBinaryMessenger, desktop: FlutterMethodChannel) {
    self.desktop = desktop
    titleVisibility = .hidden
    titlebarAppearsTransparent = true
    titlebarSeparatorStyle = .none
    toolbarStyle = .unified
    let bar = NSToolbar(identifier: "Mochi")
    bar.showsBaselineSeparator = false
    toolbar = bar
    isOpaque = false
    backgroundColor = .clear
    // Keep Flutter as the only content view. A sibling in AppKit’s frame can intercept clicks.
    isMovableByWindowBackground = false
    chrome = FlutterMethodChannel(name: "modori/window", binaryMessenger: messenger)
    chrome.setMethodCallHandler { [weak self] call, result in
      if call.method == "isKey" { return result(self?.isKeyWindow ?? false) }
      guard call.method == "drag" else { return result(FlutterMethodNotImplemented) }
      result(nil)
      guard let self, let event = self.mouseDownEvent, !self.styleMask.contains(.fullScreen) else { return }
      if event.clickCount == 2 { self.performZoom(nil) }
      else { self.performDrag(with: event) }
    }
    composer = FlutterMethodChannel(name: "modori/composer", binaryMessenger: messenger)
    composer.setMethodCallHandler(MacFiles.handle)
    delegate = self
    registerForDraggedTypes([.fileURL])
  }

  override func sendEvent(_ event: NSEvent) {
    if event.type == .leftMouseDown { mouseDownEvent = event }
    if event.type == .leftMouseUp { mouseDownEvent = nil }
    super.sendEvent(event)
  }

  func windowDidMiniaturize(_ notification: Notification) {
    chrome.invokeMethod("minimized", arguments: true)
  }

  func windowDidDeminiaturize(_ notification: Notification) {
    chrome.invokeMethod("minimized", arguments: false)
  }

  func windowDidBecomeKey(_ notification: Notification) {
    chrome.invokeMethod("keyChanged", arguments: true)
  }

  func windowDidResignKey(_ notification: Notification) {
    chrome.invokeMethod("keyChanged", arguments: false)
  }

  func windowDidEnterFullScreen(_ notification: Notification) {
    desktop.invokeMethod("fullScreen", arguments: true)
  }

  func windowDidExitFullScreen(_ notification: Notification) {
    desktop.invokeMethod("fullScreen", arguments: false)
  }

  func reveal() {
    NSApp.activate(ignoringOtherApps: true)
    if isMiniaturized { deminiaturize(nil) }
    makeKeyAndOrderFront(nil)
  }

  func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) ? .copy : []
  }

  func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    let paths = MacFiles.urls(sender.draggingPasteboard).map(\.path)
    guard !paths.isEmpty else { return false }
    composer.invokeMethod("drop", arguments: paths)
    return true
  }
}
