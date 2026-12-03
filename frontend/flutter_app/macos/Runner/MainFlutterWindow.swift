import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var desktopChannel: FlutterMethodChannel?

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
      guard call.method == "setAppearance" else {
        result(FlutterMethodNotImplemented)
        return
      }
      switch call.arguments as? String {
      case "light": self?.appearance = NSAppearance(named: .aqua)
      case "dark": self?.appearance = NSAppearance(named: .darkAqua)
      default: self?.appearance = nil
      }
      result(nil)
    }
    desktopChannel = channel
    contentMinSize = NSSize(width: 760, height: 520)

    super.awakeFromNib()
  }

  @IBAction func showSettings(_ sender: Any?) {
    desktopChannel?.invokeMethod("openSettings", arguments: nil)
  }
}
