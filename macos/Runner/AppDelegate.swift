import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  /// Files opened with SEGUI from Finder or dropped on its Dock icon.
  override func application(_ application: NSApplication, open urls: [URL]) {
    OpenWithPlugin.shared.open(urls)
  }
}
