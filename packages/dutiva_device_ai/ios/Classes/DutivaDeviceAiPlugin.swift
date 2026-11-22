import Flutter
import UIKit
#if canImport(FoundationModels)
import FoundationModels
#endif

/// A model on this iPhone or iPad for an app's assistant (ADR-0015):
/// Apple Foundation Models, on iOS 26 with Apple Intelligence turned on.
/// Gemma isn't run on iOS yet: `gemma` is false. It holds no rule: the
/// app's core builds every turn and files the reply.
public class DutivaDeviceAiPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "dutiva_device_ai", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(DutivaDeviceAiPlugin(), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "status":
      result(Self.status())
    case "prepareBuiltIn":
      // The system keeps Apple's model ready; there is nothing to fetch.
      result(nil)
    case "askBuiltIn":
      let system = args["system"] as? String ?? ""
      let prompt = args["prompt"] as? String ?? ""
      Task {
        do {
          let text = try await Self.ask(system: system, prompt: prompt)
          await MainActor.run { result(text) }
        } catch {
          await MainActor.run {
            result(FlutterError(code: "device_ai", message: "\(error)", details: nil))
          }
        }
      }
    case "askGemma", "releaseGemma":
      result(FlutterError(code: "device_ai", message: "gemma_unsupported", details: nil))
    default:
      result(FlutterMethodNotImplemented)
    }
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

  private static func ask(system: String, prompt: String) async throws -> String {
    #if canImport(FoundationModels)
    if #available(iOS 26.0, *) {
      let session = LanguageModelSession(instructions: system)
      let response = try await session.respond(to: prompt)
      return response.content
    }
    #endif
    throw NSError(
      domain: "dutiva_device_ai", code: 1,
      userInfo: [NSLocalizedDescriptionKey: "unavailable"])
  }
}
