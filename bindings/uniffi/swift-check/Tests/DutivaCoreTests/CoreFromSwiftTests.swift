import DutivaCore
import Foundation
import Testing

/// The Rust core called from Swift through the UniFFI bindings: the same
/// calls an Apple Watch or Vision Pro client makes. No server is involved.
@Suite struct CoreFromSwift {
    @Test func thePreviewBookRunsEveryLocalRule() throws {
        let core = try DutivaCore.preview()
        let before = try #require(try core.cashTotals().first)
        #expect(before.currency == "CAD" && before.synced == "1250.00" && before.accounts == 2)

        let op = try core.recordCash(accountId: "preview-tfsa", kind: .withdrawal, amount: "100", note: "groceries")
        let after = try #require(try core.cashTotals().first)
        #expect(after.synced == "1250.00", "the synced figure waits for the server")
        #expect(after.projected == "1150.00")
        #expect(after.pendingCount == 1)

        let top = try #require(try core.entries(accountId: "preview-tfsa").first)
        #expect(top.id == op && top.kind == "withdrawal" && top.amount == "100.00" && top.state == "pending")
        #expect(top.note == "groceries" && top.cancellable && top.balanceAfter == nil)

        try core.cancelPending(opId: op)
        #expect(try core.cashTotals().first?.projected == "1250.00")
        #expect(throws: DutivaError.AlreadySent) { try core.cancelPending(opId: op) }
    }

    @Test func theWellnessPreviewVaultHasMemoriesAndNoLedger() throws {
        let core = try DutivaCore.wellnessPreview()
        #expect(try core.accounts().isEmpty)
        let all = try core.memories()
        #expect(all.count == 6)
        #expect(all.filter { !$0.confirmed }.count == 1)
        #expect(try core.memoriesDueForReview().count == 1)
        #expect(throws: DutivaError.SignedOut) { try core.sync() }
    }

    @Test func aCheckinLandsOnTheDeviceWithItsRules() throws {
        let core = try DutivaCore.wellnessPreview()
        let saved = try core.saveCheckin(day: "2026-11-11", mood: 2, energy: nil, note: "  A slow start.  ")
        #expect(saved.mood == 2)
        #expect(saved.energy == nil)
        #expect(saved.note == "A slow start.")
        #expect(saved.pendingSync)
        #expect(try core.checkin(day: "2026-11-11")?.mood == 2)
        #expect(try core.recentCheckins().count == 1)
        #expect(throws: DutivaError.InvalidCheckin) {
            try core.saveCheckin(day: "2026-11-11", mood: 6, energy: nil, note: nil)
        }
        #expect(throws: DutivaError.InvalidCheckin) {
            try core.saveCheckin(day: "2026-11-11", mood: nil, energy: nil, note: " ")
        }
        // Invest has no check-ins.
        #expect(throws: DutivaError.InvalidCheckin) {
            try DutivaCore.preview().saveCheckin(day: "2026-11-11", mood: 3, energy: nil, note: nil)
        }
    }

    @Test func miraNeedsASignedInWellnessMemberAndAWordsMessage() throws {
        final class Collect: MiraListener, @unchecked Sendable {
            var events: [MiraEvent] = []
            func onEvent(event: MiraEvent) -> Bool { events.append(event); return true }
        }
        let wellness = try DutivaCore.wellnessPreview()
        #expect(throws: DutivaError.SignedOut) { try wellness.miraThread() }
        #expect(throws: DutivaError.InvalidMessage) {
            try wellness.miraSend(threadId: "t1", message: "   ", lang: "en", listener: Collect())
        }
        #expect(throws: DutivaError.InvalidMessage) { try DutivaCore.preview().miraThread() }
    }

    @Test func liveUpdatesEditsAndTheKnowledgeCentreAreWellnesss() throws {
        final class Ignore: LiveListener, @unchecked Sendable {
            func onEvent(event: LiveEvent) -> Bool { false }
        }
        let wellness = try DutivaCore.wellnessPreview()
        #expect(throws: DutivaError.SignedOut) {
            try wellness.liveWatch(topic: "space", id: "s1", listener: Ignore())
        }
        #expect(throws: DutivaError.InvalidPost) {
            try wellness.liveWatch(topic: "space", id: "s1;x", listener: Ignore())
        }
        #expect(throws: DutivaError.InvalidPost) { try wellness.editPost(postId: "c1", body: "   ") }
        #expect(throws: DutivaError.InvalidPost) { try wellness.appeal(kind: "thing", id: "c1", note: nil) }
        #expect(throws: DutivaError.SignedOut) { try wellness.knowledgeTopics() }
        let invest = try DutivaCore.preview()
        #expect(throws: DutivaError.InvalidPost) {
            try invest.liveWatch(topic: "member", id: nil, listener: Ignore())
        }
        #expect(throws: DutivaError.InvalidPractice) { try invest.knowledgeTopics() }
    }

    @Test func gentleChecksThePulseAndMirasConversationsComeFromTheCore() throws {
        let g = guideGentleChecks(body: "I should rest, and I take my meds", kind: "move")
        #expect(g.kinder == "I’d like to rest, and I take my meds")
        #expect(g.namesLabel)
        let link = guideSuggestLink(body: "Some box breathing", habitIds: [], habitNames: [], exerciseSlugs: ["box"], exerciseTitles: ["Box breathing"])
        #expect(link?.linkType == "exercise")
        let wellness = try DutivaCore.wellnessPreview()
        #expect(throws: DutivaError.SignedOut) { try wellness.communityPulse() }
        #expect(throws: DutivaError.SignedOut) { try wellness.miraThreads() }
        #expect(throws: DutivaError.InvalidMessage) { try wellness.miraFeedback(messageId: "m1", signal: "love") }
        #expect(try wellness.hideBots() == false)
        let walk = try wellness.addHabit(name: "Walk")
        try wellness.setHabitDone(id: walk, day: "2026-11-11", done: true)
        #expect(try wellness.habits(day: "2026-11-11").first?.done == true)
        #expect(try wellness.glance(today: "2026-11-11").keeps == 1)
        #expect(try wellness.providerNote(today: "2026-11-11", days: 30).habits.first?.days == 1)
        let page = try wellness.addJournalEntry(body: "  A page  ")
        try wellness.shareJournalEntry(id: page, shared: true)
        let day = try wellness.yourDays(today: "2099-01-01", count: 7, offsetMinutes: -300)
        #expect(day.first?.entries.first?.body == "A page")
        #expect(day.first?.entries.first?.sharedWithMira == true)
        #expect(throws: DutivaError.InvalidCheckin) { try wellness.addJournalEntry(body: " ") }
        _ = try wellness.addRecordItem(kind: "medication", title: "Sertraline", note: nil, occurredOn: "2026-10-01")
        #expect(try wellness.recordItems().first?.miraShared == false)
        #expect(try wellness.providerNote(today: "2026-11-11", days: 30).record.first?.kind == "medication")
        #expect(throws: DutivaError.InvalidCheckin) { try wellness.addRecordItem(kind: "diagnosis", title: "A", note: nil, occurredOn: nil) }
        #expect(try wellness.sundayLetter(today: "2026-11-08", lang: "en", write: true) == nil)
        #expect(try wellness.sharedWithMiraCount() == 1)
        #expect(try wellness.stopSharingEverything() == 1)
        #expect(try wellness.sharedWithMiraCount() == 0)
        #expect(guideSuggestLink(body: "A short walk", habitIds: ["h1"], habitNames: ["short walk"], exerciseSlugs: [], exerciseTitles: [])?.linkType == "habit")
        #expect(throws: DutivaError.SignedOut) { try wellness.exportData() }
        #expect(carriedText(raw: "  Retire\r\nat 60 ") == "Retire\nat 60")
        let copy = try wellness.keepCarried(text: "Retire at 60", kind: "goal", deviceOnly: false)
        let kept = try wellness.memories().first { $0.id == copy }
        #expect(kept?.source == "imported" && kept?.assistantMayRead == false)
        #expect(try wellness.carryText(id: copy) == "Retire at 60")
        #expect(voiceListenRoute(onDevice: false, server: false, platform: true, consent: false) == nil)
        #expect(voiceSpokenText(markdown: "**Rest** now") == "Rest now")
        let call = VoiceCall()
        let mic = call.start().last!
        #expect(mic.action == "open_mic")
        _ = call.heard(session: mic.id, text: "Hello", isFinal: true)
        let send = call.earEnded(session: mic.id).first!
        #expect(send.action == "send" && send.text == "Hello" && call.view().state == "thinking")
        let speak = call.replyDelta(turn: send.id, text: "Hi there. ")
        #expect(speak.map(\.action) == ["speak"] && speak.first?.text == "Hi there.")
        let sign = try wellness.addGuideLine(section: "s5", kind: "sign", body: "Short with people", mode: nil)
        let note = try wellness.addGuideLine(section: "s1", kind: nil, body: "Mornings", mode: nil)
        #expect(throws: DutivaError.InvalidGuide) { try wellness.pairGuideLine(id: note, signId: sign) }
        try wellness.setGuideLineLink(id: note, linkType: "read", linkRef: "sleep-hygiene")
        #expect(try wellness.guide().lines.first { $0.id == note }?.linkRef == "sleep-hygiene")
        #expect(throws: DutivaError.InvalidPost) { try DutivaCore.preview().communityPulse() }
    }

    @Test func theFieldGuideKeepsItsRules() throws {
        let core = try DutivaCore.wellnessPreview()
        let id = try core.addGuideLine(section: "s4", kind: nil, body: " One errand. ", mode: nil)
        let guide = try core.guide()
        #expect(guide.lines.count == 1)
        #expect(guide.lines[0].id == id)
        #expect(guide.lines[0].body == "One errand.")
        #expect(guide.lines[0].mode == "steady")
        #expect(throws: DutivaError.InvalidGuide) {
            try core.setGuideSectionShared(section: "s6", shared: true)
        }
        #expect(try core.setDayMode(day: "2026-11-11", mode: "low").dayMode == "low")
    }

    @Test func practicesAndTheCommunityNeedASignedInMember() throws {
        let core = try DutivaCore.wellnessPreview()
        #expect(throws: DutivaError.SignedOut) { try core.exercises() }
        #expect(throws: DutivaError.SignedOut) { try core.spaces() }
        #expect(throws: DutivaError.InvalidPost) { try core.post(spaceId: "s1", parentId: nil, body: "   ", mediaPath: nil) }
        #expect(throws: DutivaError.InvalidPractice) { try DutivaCore.preview().paths() }
    }

    @Test func refusalsArriveAsTypedSwiftErrors() throws {
        let core = try DutivaCore.preview()
        #expect(throws: DutivaError.Overdraft) {
            try core.recordCash(accountId: "preview-rrsp", kind: .withdrawal, amount: "250.01", note: nil)
        }
        #expect(throws: DutivaError.InvalidAmount) {
            try core.recordCash(accountId: "preview-rrsp", kind: .deposit, amount: "1.001", note: nil)
        }
        #expect(throws: DutivaError.AccountNotFound) {
            try core.recordCash(accountId: "nope", kind: .deposit, amount: "1", note: nil)
        }
        #expect(try core.signedInEmail() == nil)
        #expect(throws: DutivaError.SignedOut) { try core.sync() }
        #expect(throws: DutivaError.Offline) { try core.requestCode(email: "m@example.ca") }
    }

    @Test func frenchAmountsParseAndMoneyStaysExact() throws {
        let core = try DutivaCore.preview()
        _ = try core.recordCash(accountId: "preview-rrsp", kind: .deposit, amount: "1 234,56", note: nil)
        _ = try core.recordCash(accountId: "preview-rrsp", kind: .deposit, amount: "0.1", note: nil)
        _ = try core.recordCash(accountId: "preview-rrsp", kind: .deposit, amount: "0.2", note: nil)
        let rrsp = try #require(try core.accounts().first { $0.name == "RRSP" })
        #expect(rrsp.projectedBalance == "1484.86")
        #expect(rrsp.pendingCount == 3)
    }

    @Test func theBookOnDiskIsEncryptedAndNeedsItsKey() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("invest.db").path
        let key = Data((0..<32).map { UInt8($0) })

        do {
            let core = try DutivaCore.open(dbPath: path, key: key, supabaseUrl: "https://example.invalid", anonKey: "anon")
            #expect(try core.accounts().isEmpty)
        }
        let header = try #require(FileHandle(forReadingAtPath: path)).readData(ofLength: 16)
        #expect(header != Data("SQLite format 3\0".utf8), "no plaintext header")

        var wrong = key
        wrong[0] = 99
        #expect(throws: DutivaError.StoreLocked) {
            try DutivaCore.open(dbPath: path, key: wrong, supabaseUrl: "https://example.invalid", anonKey: "anon")
        }
        _ = try DutivaCore.open(dbPath: path, key: key, supabaseUrl: "https://example.invalid", anonKey: "anon")
    }

    @Test func oneCoreServesManyTasks() async throws {
        let core = try DutivaCore.preview()
        let ids = try await withThrowingTaskGroup(of: String.self) { group in
            for i in 1...64 {
                group.addTask {
                    _ = try core.cashTotals()
                    return try core.recordCash(accountId: "preview-tfsa", kind: .deposit, amount: "1", note: "t\(i)")
                }
            }
            return try await group.reduce(into: Set<String>()) { $0.insert($1) }
        }
        #expect(ids.count == 64)
        let total = try #require(try core.cashTotals().first)
        #expect(total.projected == "1314.00" && total.pendingCount == 64)
    }

    @Test func theVersionIsTheCores() {
        #expect(coreVersion() == "0.1.0")
    }
}
