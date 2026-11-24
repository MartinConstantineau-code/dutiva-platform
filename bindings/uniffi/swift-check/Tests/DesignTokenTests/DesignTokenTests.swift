// The generated Swift design tokens (packages/dutiva_design/native/swift and
// native/wellness/swift) against their one source, the token JSON: every
// colour in both themes, the scales, and the status colours.

import DutivaDesign
import Foundation
import Testing
import WellnessDesign

/// packages/dutiva_design/tokens, found from this file.
let tokenDir = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()  // this file
    .deletingLastPathComponent()  // DesignTokenTests
    .deletingLastPathComponent()  // Tests
    .deletingLastPathComponent()  // swift-check
    .deletingLastPathComponent()  // uniffi
    .deletingLastPathComponent()  // bindings
    .appendingPathComponent("packages/dutiva_design/tokens")

func tokens(_ product: String) throws -> [String: Any] {
    let data = try Data(contentsOf: tokenDir.appendingPathComponent("\(product).json"))
    let own = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    guard let base = own["base"] as? String else { return own }
    // A product on the shared base (ADR-0017): the base's groups, with the
    // product's own values over them, one level down, as tool/gen_tokens.dart
    // merges them.
    var merged = try tokens(base)
    for (group, value) in own {
        guard let mine = value as? [String: Any] else {
            merged[group] = value
            continue
        }
        var theirs = merged[group] as? [String: Any] ?? [:]
        for (key, v) in mine {
            if let inner = v as? [String: Any], var under = theirs[key] as? [String: Any] {
                under.merge(inner) { _, new in new }
                theirs[key] = under
            } else {
                theirs[key] = v
            }
        }
        merged[group] = theirs
    }
    return merged
}

/// `#RRGGBB` or `#RRGGBB@NN` (NN percent alpha) as 0xAARRGGBB, the
/// generator's rule.
func argb(_ spec: String) throws -> UInt32 {
    let parts = spec.dropFirst().split(separator: "@")
    let rgb = try #require(UInt32(parts[0], radix: 16))
    let alpha: UInt32 =
        parts.count == 2 ? UInt32((try #require(Double(parts[1])) * 255 / 100).rounded()) : 255
    return alpha << 24 | rgb
}

/// Every stored property of a colour set, by name, through reflection.
func colours<C>(_ set: Any, as _: C.Type, argb value: (C) -> UInt32) -> [String: UInt32] {
    Dictionary(
        uniqueKeysWithValues: Mirror(reflecting: set).children.compactMap { child in
            (child.value as? C).map { (child.label!, value($0)) }
        })
}

func expectColours(_ json: [String: Any], _ theme: String, _ actual: [String: UInt32]) throws {
    let color = try #require(json["color"] as? [String: Any])
    // A theme's colours; a `$comment` beside them is not one.
    let expected = try #require(color[theme] as? [String: Any]).compactMapValues { $0 as? String }
    #expect(Set(actual.keys) == Set(expected.keys), "\(theme): the same colour names")
    for (name, spec) in expected {
        #expect(actual[name] == (try argb(spec)), "\(theme).\(name)")
    }
}

func numbers(_ json: [String: Any], _ group: String) throws -> [String: Double] {
    let g = try #require(json[group] as? [String: Any])
    // JSON numbers arrive as Int or Double depending on the platform.
    return g.compactMapValues { ($0 as? Double) ?? ($0 as? Int).map(Double.init) }
}

@Suite struct InvestTokens {
    @Test func everyColourInBothThemesMatchesTheSource() throws {
        let json = try tokens("invest")
        try expectColours(json, "dark", colours(DutivaTokens.dark, as: DutivaColor.self) { $0.argb })
        try expectColours(json, "light", colours(DutivaTokens.light, as: DutivaColor.self) { $0.argb })
    }

    @Test func theScalesMatchTheSource() throws {
        let json = try tokens("invest")
        let radius = try numbers(json, "radius")
        #expect(DutivaTokens.Radius.control == radius["control"])
        #expect(DutivaTokens.Radius.sheet == radius["sheet"])
        #expect(DutivaTokens.Size.hero == (try numbers(json, "size"))["hero"])
        #expect(DutivaTokens.Space.lg == (try numbers(json, "space"))["lg"])
        #expect(DutivaTokens.Layout.wideBreakpoint == (try numbers(json, "layout"))["wide"])
        #expect(DutivaTokens.Motion.fast == .milliseconds(150))
        #expect(DutivaTokens.Font.data == "JetBrains Mono")
    }

    @Test func aStatusHasOneFixedColourAndUnknownOnesReadQuietly() {
        let dark = DutivaTokens.dark
        #expect(dark.status("healthy") == dark.pos)
        #expect(dark.status("broken") == dark.neg)
        #expect(dark.status("pending") == dark.signal)
        #expect(dark.status("something new") == dark.text2)
    }

    @Test func componentsAreSRGBFractions() throws {
        let signal = DutivaTokens.light.signal
        let color = try #require(try tokens("invest")["color"] as? [String: Any])
        let spec = try #require((color["light"] as? [String: Any])?["signal"] as? String)
        let rgb = try argb(spec)
        #expect(signal.alpha == 1)
        #expect(abs(signal.red - Double(rgb >> 16 & 0xFF) / 255) < 1e-9)
        #expect(abs(signal.green - Double(rgb >> 8 & 0xFF) / 255) < 1e-9)
        #expect(abs(signal.blue - Double(rgb & 0xFF) / 255) < 1e-9)
        #expect(DutivaTokens.dark.scrim.alpha < 1)
    }
}

@Suite struct WellnessTokenSet {
    @Test func everyColourInBothThemesMatchesTheSource() throws {
        let json = try tokens("wellness")
        try expectColours(
            json, "dark", colours(WellnessTokens.dark, as: WellnessColor.self) { $0.argb })
        try expectColours(
            json, "light", colours(WellnessTokens.light, as: WellnessColor.self) { $0.argb })
    }

    @Test func theScalesMatchTheSource() throws {
        let json = try tokens("wellness")
        #expect(WellnessTokens.Radius.panel == (try numbers(json, "radius"))["panel"])
        #expect(WellnessTokens.Size.page == (try numbers(json, "size"))["page"])
        #expect(
            WellnessTokens.Layout.readingColumn == (try numbers(json, "layout"))["readingColumn"])
    }
}
