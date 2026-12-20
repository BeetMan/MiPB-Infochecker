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

  private var didResizeWindow = false

  override func applicationDidFinishLaunching(_ notification: Notification) {
    super.applicationDidFinishLaunching(notification)
    NSApp.windows.first?.isRestorable = false
  }

  /// 桌面默认窗口放大到 1200x800：左侧导航栏 + 两列内容才放得开。
  /// 放在成为前台应用之后，此时 macOS 的窗口状态恢复已经把尺寸改回 800x600 了。
  override func applicationDidBecomeActive(_ notification: Notification) {
    super.applicationDidBecomeActive(notification)
    guard !didResizeWindow, let window = NSApp.windows.first else { return }
    didResizeWindow = true
    window.setContentSize(NSSize(width: 1200, height: 800))
    window.center()
  }

}
