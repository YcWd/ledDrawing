import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var desktopChannel: FlutterMethodChannel?
  private var mediaAccess: [String: URL] = [:]

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    let channel = FlutterMethodChannel(
      name: "led_structure_studio/desktop",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return result(FlutterMethodNotImplemented) }
      switch call.method {
      case "setAppearance":
        switch call.arguments as? String {
        case "light": self.appearance = NSAppearance(named: .aqua)
        case "dark": self.appearance = NSAppearance(named: .darkAqua)
        default: self.appearance = nil
        }
        result(nil)
      case "createMediaBookmark":
        self.createMediaBookmark(call.arguments as? String, result: result)
      case "openMediaBookmark":
        self.openMediaBookmark(call.arguments as? String, result: result)
      case "closeMediaBookmark":
        if let token = call.arguments as? String {
          self.mediaAccess.removeValue(forKey: token)?.stopAccessingSecurityScopedResource()
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    desktopChannel = channel
    contentMinSize = NSSize(width: 760, height: 520)

    super.awakeFromNib()
  }

  private func mediaBookmark(for url: URL) throws -> String {
    try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess])
      .base64EncodedString()
  }

  private func createMediaBookmark(_ path: String?, result: FlutterResult) {
    guard let path, !path.isEmpty else { return result(nil) }
    result(try? mediaBookmark(for: URL(fileURLWithPath: path)))
  }

  private func openMediaBookmark(_ encoded: String?, result: FlutterResult) {
    guard let encoded, let data = Data(base64Encoded: encoded) else { return result(nil) }
    var stale = false
    guard let url = try? URL(
      resolvingBookmarkData: data,
      options: [.withSecurityScope, .withoutUI],
      relativeTo: nil,
      bookmarkDataIsStale: &stale
    ), url.startAccessingSecurityScopedResource() else { return result(nil) }
    let token = UUID().uuidString
    mediaAccess[token] = url
    var resolved = ["path": url.path, "token": token]
    if stale { resolved["bookmark"] = try? mediaBookmark(for: url) }
    result(resolved)
  }

  @IBAction func showSettings(_ sender: Any?) {
    desktopChannel?.invokeMethod("openSettings", arguments: nil)
  }
}
