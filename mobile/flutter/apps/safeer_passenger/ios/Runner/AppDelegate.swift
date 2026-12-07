import Flutter
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDocumentPickerDelegate {
  private var pendingProof: FlutterResult?
  private static let maxProofBytes = 8 * 1024 * 1024

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(name: "safeer/payment-proof",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "pick" else { result(FlutterMethodNotImplemented); return }
      guard let self else { result(nil); return }
      self.pickProof(result)
    }
  }

  private func pickProof(_ result: @escaping FlutterResult) {
    guard pendingProof == nil,
      let scene = UIApplication.shared.connectedScenes.first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene,
      var presenter = scene.keyWindow?.rootViewController else {
      result(FlutterError(code: "PICKER_UNAVAILABLE", message: nil, details: nil))
      return
    }
    while let presented = presenter.presentedViewController { presenter = presented }
    var types: [UTType] = [.pdf, .png, .jpeg]
    if let webp = UTType(filenameExtension: "webp") { types.append(webp) }
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: types)
    pendingProof = result
    picker.delegate = self
    presenter.present(picker, animated: true)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finishProof(nil)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let url = urls.first else { finishProof(nil); return }
    DispatchQueue.global(qos: .userInitiated).async {
      let access = url.startAccessingSecurityScopedResource()
      defer { if access { url.stopAccessingSecurityScopedResource() } }
      do {
        guard let type = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType,
              ["image/jpeg", "image/png", "image/webp", "application/pdf"].contains(type) else {
          throw CocoaError(.fileReadUnknown)
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var data = Data()
        while let chunk = try handle.read(upToCount: 65536), !chunk.isEmpty {
          guard data.count + chunk.count <= Self.maxProofBytes else { throw CocoaError(.fileReadTooLarge) }
          data.append(chunk)
        }
        guard !data.isEmpty else { throw CocoaError(.fileReadUnknown) }
        let bytes = FlutterStandardTypedData(bytes: data)
        DispatchQueue.main.async { self.finishProof(["type": type, "data": bytes]) }
      } catch {
        DispatchQueue.main.async {
          self.finishProof(FlutterError(code: "INVALID_PROOF", message: nil, details: nil))
        }
      }
    }
  }

  private func finishProof(_ value: Any?) {
    let result = pendingProof
    pendingProof = nil
    result?(value)
  }
}
