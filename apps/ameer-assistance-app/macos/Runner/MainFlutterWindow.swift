import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  /// Microphone permission and quit-during-call bridge (see DesktopBridge.swift).
  private(set) var desktop: DesktopBridge?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    desktop = DesktopBridge(window: self, controller: flutterViewController)

    super.awakeFromNib()
  }
}
