import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private var desktop: DesktopBridge? { (mainFlutterWindow as? MainFlutterWindow)?.desktop }

  /// ameer://wake from the wake helper (also at launch).
  override func application(_ application: NSApplication, open urls: [URL]) {
    for url in urls { desktop?.open(url) }
    super.application(application, open: urls)
  }

  /// Closing the main window quits AMEER (the wake helper keeps running),
  /// except while the island shows a conversation.
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return !(desktop?.islandVisible ?? false)
  }

  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    if !flag { desktop?.showMainWindow(activate: true) }
    return true
  }

  /// A quit during a call closes the call's server session first, or the
  /// next call is refused (`voice_session_active`).
  override func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard let desktop, desktop.callActive else { return super.applicationShouldTerminate(sender) }
    desktop.prepareToQuit { NSApp.reply(toApplicationShouldTerminate: true) }
    return .terminateLater
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
