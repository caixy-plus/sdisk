import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let messenger = engineBridge.applicationRegistrar.messenger()

    FlutterMethodChannel(name: "com.sdisk.sdisk/device", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        if call.method == "getDisplayName" {
          result(UIDevice.current.name)
        } else {
          result(FlutterMethodNotImplemented)
        }
      }

    // iOS 自动化走 flutter run --dart-define=…；此处返回空/false。
    FlutterMethodChannel(name: "com.sdisk.sdisk/debug", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        switch call.method {
        case "getAutoShareIntent":
          result(false)
        case "getAutoAddLanHost", "getAutoCopyFromLan":
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
  }
}
