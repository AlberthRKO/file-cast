import Flutter
import Foundation

public final class EvidenceStoragePlatformPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.fiscalia.file_cast/storage",
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(EvidenceStoragePlatformPlugin(), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "capacity" else {
      result(FlutterMethodNotImplemented)
      return
    }
    do {
      let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
      let values = try directory.resourceValues(forKeys: [
        .volumeTotalCapacityKey,
        .volumeAvailableCapacityForImportantUsageKey,
      ])
      guard let total = values.volumeTotalCapacity,
        let available = values.volumeAvailableCapacityForImportantUsage else {
        throw NSError(domain: "EvidenceStorage", code: 1)
      }
      result(["totalBytes": Int64(total), "availableBytes": available])
    } catch {
      result(FlutterError(
        code: "STORAGE_UNAVAILABLE",
        message: "No se pudo medir el almacenamiento.",
        details: nil
      ))
    }
  }
}
