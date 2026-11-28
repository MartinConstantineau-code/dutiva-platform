@preconcurrency import Flutter
import UIKit
#if canImport(FoundationModels)
import FoundationModels
#endif

/// A model on this iPhone or iPad for an app's assistant (ADR-0018
/// amended, 2026-11-22): Apple Foundation Models, on iOS 26 with Apple
/// Intelligence turned on. No Gemma on iOS: an iPhone without Apple's
/// model offers no `device` choice, and this plugin adds no dependency.
///
/// A hand-off, never a server: the app's core builds every turn (after its
/// crisis check) and files the whole reply; this runs the model and
/// streams its words on the event channel `dutiva_device_ai/generate`.
public class DutivaDeviceAiPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private var task: Task<Void, Never>?

  public static func register(with registrar: FlutterPluginRegistrar) {
    let plugin = DutivaDeviceAiPlugin()
    let channel = FlutterMethodChannel(
      name: "dutiva_device_ai", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(plugin, channel: channel)
    let events = FlutterEventChannel(
      name: "dutiva_device_ai/generate", binaryMessenger: registrar.messenger())
    events.setStreamHandler(plugin)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "status":
      result(Self.status())
    case "prepareBuiltIn":
      // The system keeps Apple's model ready; there is nothing to fetch.
      result(nil)
    case "warmUp":
      // Loads Apple's model ahead of the first turn, when it is ready.
      #if canImport(FoundationModels)
        if #available(iOS 26.0, *), SystemLanguageModel.default.availability == .available {
          LanguageModelSession().prewarm()
        }
      #endif
      result(nil)
    case "gemmaState", "downloadGemma", "removeGemma":
      result(["state": "unsupported", "why": "platform", "done": 0, "total": 0])
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // ── One turn, streamed ──────────────────────────────────────────────

  public func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    let args = arguments as? [String: Any] ?? [:]
    let system = args["system"] as? String ?? ""
    let prompt = args["prompt"] as? String ?? ""
    task?.cancel()
    task = Task {
      do {
        try await Self.stream(system: system, prompt: prompt) { piece in
          await MainActor.run { events(piece) }
        }
        await MainActor.run { events(FlutterEndOfEventStream) }
      } catch is CancellationError {
        // Stopped: what arrived is the reply.
      } catch {
        await MainActor.run {
          events(FlutterError(code: "device_ai", message: "\(error)", details: nil))
        }
      }
    }
    return nil
  }

  public func onCancel(withArguments arguments: Any?) -> FlutterError? {
    task?.cancel()
    task = nil
    return nil
  }

  private static func status() -> [String: Any] {
    var builtIn = "unavailable"
    #if canImport(FoundationModels)
    if #available(iOS 26.0, *) {
      switch SystemLanguageModel.default.availability {
      case .available:
        builtIn = "available"
      case .unavailable(.modelNotReady):
        builtIn = "downloading"
      default:
        builtIn = "unavailable"
      }
    }
    #endif
    return [
      "builtIn": builtIn,
      "builtInName": builtIn == "unavailable" ? "" : "Apple Intelligence",
      "gemma": false,
    ]
  }

  /// Apple's model's reply as it comes: each snapshot is the whole reply
  /// so far, so only what is new goes on.
  private static func stream(
    system: String, prompt: String, send: (String) async -> Void
  ) async throws {
    #if canImport(FoundationModels)
    if #available(iOS 26.0, *) {
      let session = LanguageModelSession(instructions: system)
      var said = ""
      for try await snapshot in session.streamResponse(to: prompt) {
        try Task.checkCancellation()
        let now = snapshot.content
        if now.hasPrefix(said) {
          let piece = String(now.dropFirst(said.count))
          if !piece.isEmpty { await send(piece) }
        }
        said = now
      }
      return
    }
    #endif
    throw NSError(
      domain: "dutiva_device_ai", code: 1,
      userInfo: [NSLocalizedDescriptionKey: "unavailable"])
  }
}
