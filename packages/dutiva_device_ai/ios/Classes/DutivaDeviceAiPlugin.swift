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
///
/// Nearly instant when it can be (ADR-0018, amended 2026-11-28): the last
/// reply's session stays open, and a next turn that starts with exactly
/// what it has read sends only its new words.
public class DutivaDeviceAiPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private var task: Task<Void, Never>?

  /// The last reply's session: [key] its instructions, [talk] what it has
  /// read and said, line by line (role, then words, trimmed).
  private final class Kept: @unchecked Sendable {
    let key: String
    let talk: [[String]]
    let session: AnyObject
    init(key: String, talk: [[String]], session: AnyObject) {
      self.key = key
      self.talk = talk
      self.session = session
    }
  }

  nonisolated(unsafe) private static var kept: Kept?
  private static let keptLock = NSLock()

  /// The kept session when it has read exactly [talk] under [key]; it is
  /// taken either way, so no two turns share one.
  private static func take(key: String, talk: [[String]]) -> AnyObject? {
    keptLock.lock()
    defer { keptLock.unlock() }
    let k = kept
    kept = nil
    guard let k, k.key == key, k.talk == talk else { return nil }
    return k.session
  }

  private static func keep(_ k: Kept?) {
    keptLock.lock()
    kept = k
    keptLock.unlock()
  }

  /// A session longer than this (in characters, about 3,000 tokens) is let
  /// go, well short of the model's room.
  private static let keepChars = 12_000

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
    let words = args["words"] as? String ?? prompt
    let earlier: [[String]] = (args["history"] as? [[String: Any]] ?? []).map {
      [($0["role"] as? String) == "user" ? "user" : "assistant", $0["content"] as? String ?? ""]
    }
    task?.cancel()
    task = Task {
      do {
        try await Self.stream(system: system, prompt: prompt, words: words, earlier: earlier) { piece in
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
  /// so far, so only what is new goes on. The kept session when it has
  /// read all but the words; else a new one, given the turn flattened. A
  /// kept one that fails before a word is said is tried once more, new.
  private static func stream(
    system: String, prompt: String, words: String, earlier: [[String]],
    send: (String) async -> Void
  ) async throws {
    #if canImport(FoundationModels)
    if #available(iOS 26.0, *) {
      let trim = { (s: String) in s.trimmingCharacters(in: .whitespacesAndNewlines) }
      let talk = earlier.map { [$0[0], trim($0[1])] }
      var reused = take(key: system, talk: talk) as? LanguageModelSession
      while true {
        let session = reused ?? LanguageModelSession(instructions: system)
        let ask = reused != nil || earlier.isEmpty ? words : prompt
        var said = ""
        do {
          for try await snapshot in session.streamResponse(to: ask) {
            try Task.checkCancellation()
            let now = snapshot.content
            if now.hasPrefix(said) {
              let piece = String(now.dropFirst(said.count))
              if !piece.isEmpty { await send(piece) }
            }
            said = now
          }
        } catch is CancellationError {
          throw CancellationError()
        } catch {
          if reused != nil && said.isEmpty {
            reused = nil
            continue
          }
          throw error
        }
        let read = talk + [["user", trim(words)], ["assistant", trim(said)]]
        let size = system.count + read.reduce(0) { $0 + $1[1].count }
        keep(size < keepChars ? Kept(key: system, talk: read, session: session) : nil)
        return
      }
    }
    #endif
    throw NSError(
      domain: "dutiva_device_ai", code: 1,
      userInfo: [NSLocalizedDescriptionKey: "unavailable"])
  }
}
