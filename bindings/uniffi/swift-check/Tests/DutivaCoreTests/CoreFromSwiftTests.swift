import DutivaCore
import Foundation
import Testing

/// The Rust core called from Swift through the UniFFI bindings: the same
/// calls an Apple Watch or Vision Pro client makes. No server is involved.
@Suite struct CoreFromSwift {
    @Test func thePreviewBookRunsEveryLocalRule() throws {
        let core = try InvestCore.preview()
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
        let core = try WellnessCore.preview()
        let all = try core.memories()
        #expect(all.count == 6)
        #expect(all.filter { !$0.confirmed }.count == 1)
        #expect(try core.memoriesDueForReview().count == 1)
        #expect(throws: DutivaError.SignedOut) { try core.sync() }
    }

    @Test func aCheckinLandsOnTheDeviceWithItsRules() throws {
        let core = try WellnessCore.preview()
        let saved = try core.saveCheckin(day: "2026-11-11", mood: 2, energy: nil, note: "  A slow start.  ", sensoryLoad: 4, miraReads: false)
        #expect(saved.mood == 2)
        #expect(saved.energy == nil)
        #expect(saved.sensoryLoad == 4)
        #expect(saved.miraReads == false)
        #expect(saved.note == "A slow start.")
        #expect(saved.pendingSync)
        #expect(saved.refused == nil)
        #expect(saved.modeRefused == nil)
        #expect(try core.checkin(day: "2026-11-11")?.mood == 2)
        #expect(try core.recentCheckins().count == 1)
        #expect(throws: DutivaError.InvalidCheckin) {
            try core.saveCheckin(day: "2026-11-11", mood: 6, energy: nil, note: nil, sensoryLoad: nil, miraReads: true)
        }
        #expect(throws: DutivaError.InvalidCheckin) {
            try core.saveCheckin(day: "2026-11-11", mood: nil, energy: nil, note: " ", sensoryLoad: nil, miraReads: true)
        }
        #expect(throws: DutivaError.InvalidCheckin) {
            try core.saveCheckin(day: "2026-11-11", mood: nil, energy: nil, note: nil, sensoryLoad: 6, miraReads: true)
        }
        #expect(throws: DutivaError.InvalidCheckin) { try core.checkinUseServerContent(day: "2026-11-11") }
        #expect(throws: DutivaError.InvalidCheckin) { try core.checkinKeepLocalContent(day: "2026-11-11") }
        #expect(throws: DutivaError.InvalidCheckin) { try core.checkinUseServerMode(day: "2026-11-11") }
        #expect(throws: DutivaError.InvalidCheckin) { try core.checkinKeepLocalMode(day: "2026-11-11") }
    }

    @Test func miraNeedsASignedInWellnessMemberAndAWordsMessage() throws {
        final class Collect: MiraListener, @unchecked Sendable {
            var events: [MiraEvent] = []
            func onEvent(event: MiraEvent) -> Bool { events.append(event); return true }
        }
        let wellness = try WellnessCore.preview()
        #expect(try wellness.miraThread().hasPrefix("local-"))
        #expect(throws: DutivaError.InvalidMessage) {
            try wellness.miraSend(threadId: "t1", message: "   ", lang: "en", listener: Collect())
        }
    }

    @Test func aPersonsOwnModelIsPrivateOverHttpOrACloudTheyChose() throws {
        // ADR-0018: the core's rule, so every client refuses the same.
        #expect(ownModelSuggestions().contains("http://localhost:11434"))
        #expect(try ownModelAddress(url: "http://LocalHost:1234/v1/") == "http://localhost:1234/v1")
        #expect(try ownModelAddress(url: "http://192.168.1.20:11434") == "http://192.168.1.20:11434/v1")
        #expect(throws: (any Error).self) { try ownModelAddress(url: "http://api.openai.com") }
        #expect(ownModelIsCloud(url: "https://openrouter.ai/api/v1"))
        #expect(!ownModelIsCloud(url: "http://localhost:11434"))
        #expect(try InvestCore.preview().assistantBrain() == "device")
    }

    @Test func theCrisisRuleAnswersOnTheDeviceBeforeTheNetwork() {
        // The same cases the server's detector answers, English and French.
        let selfHarm = crisisSignal(text: "I want to kill myself")
        #expect(selfHarm.selfHarm && !selfHarm.others)
        let french = crisisSignal(text: "je ne vois plus d'issue")
        #expect(french.selfHarm && !french.others)
        #expect(crisisSignal(text: "I'm going to hurt someone").others)
        #expect(!crisisSignal(text: "I hurt myself at the gym yesterday").selfHarm)
        #expect(!crisisSignal(text: "Call 988 if you need it — saving the number").selfHarm)
        // A crisis anywhere in the thread's last messages marks the turn.
        #expect(crisisWindow() == 4)
        #expect(threadCrisis(recent: ["Quiet day.", "ok", "I keep thinking about suicide", "noted"]))
        #expect(!threadCrisis(recent: ["Quiet day.", "ok", "noted"]))
        // A crisis turn is never a model's (ADR-0005, decision 3).
        #expect(thinkSource(signal: selfHarm, deviceOk: true, online: true) == .crisis)
        let calm = crisisSignal(text: "Quiet day.")
        #expect(thinkSource(signal: calm, deviceOk: true, online: true) == .device)
        #expect(thinkSource(signal: calm, deviceOk: false, online: true) == .server)
        #expect(thinkSource(signal: calm, deviceOk: false, online: false) == .offline)
    }

    @Test func anEmployerNeverWithdrawsAnApplication() {
        // ADR-0026: the employer's statuses, never the candidate's word.
        let choices = hrApplicationStatusChoices(status: "submitted")
        #expect(choices.count == 7 && choices.contains("interview") && !choices.contains("withdrawn"))
        #expect(hrApplicationStatusChoices(status: "withdrawn").isEmpty)
    }

    @Test func aResumeReadsOnTheDeviceAndKeepsWhatWasTyped() throws {
        // ADR-0026: the web's rules, in the core.
        let text = "Jane Tremblay\nSenior Product Manager\njane@example.com\n"
        let read = try careersReadResume(name: "cv.txt", bytes: Data(text.utf8))
        #expect(read.name == "Jane Tremblay" && read.email == "jane@example.com")
        let typed = CareersProfile(
            id: "", name: "Jane T.", email: "", phone: nil, location: "", headline: "",
            summary: "", resumeText: "", coverLetter: nil, linkedin: nil, website: nil,
            currentRole: nil, yearsExperience: nil, workAuthorization: "unknown",
            pendingSync: false, syncError: nil)
        let p = careersPrefillProfile(profile: typed, read: read)
        #expect(p.name == "Jane T." && p.headline == "Senior Product Manager")
        #expect(throws: (any Error).self) {
            try careersReadResume(name: "photo.png", bytes: Data([1]))
        }
    }

    @Test func theVaultHoldsOneUnsentCrisisTurnPerThread() throws {
        // ADR-0005, decision 3: the words survive a restart; only a
        // crisis turn is held.
        let wellness = try WellnessCore.preview()
        let signal = crisisSignal(text: "I want to kill myself")
        #expect(try wellness.miraUnsent(threadId: "t1") == nil)
        #expect(throws: DutivaError.InvalidMessage) {
            try wellness.miraHoldUnsent(
                threadId: "t1", message: "A quiet morning.", lang: "en",
                photos: [], signal: crisisSignal(text: "A quiet morning."))
        }
        try wellness.miraHoldUnsent(
            threadId: "t1", message: "  I want to kill myself  ", lang: "en",
            photos: [Data([1, 2, 3])], signal: signal)
        let held = try wellness.miraUnsent(threadId: "t1")
        #expect(held?.text == "I want to kill myself")
        #expect(held?.lang == "en")
        #expect(held?.selfHarm == true && held?.others == false && held?.stale == false)
        #expect(held?.photos.count == 1)
        // One per thread: a new hold replaces the old.
        try wellness.miraHoldUnsent(
            threadId: "t1", message: "I keep thinking about suicide", lang: "en",
            photos: [], signal: signal)
        #expect(try wellness.miraUnsent(threadId: "t1")?.text == "I keep thinking about suicide")
        // Another thread is its own hold; clearing one keeps the other.
        try wellness.miraHoldUnsent(
            threadId: "t2", message: "je veux mourir", lang: "fr",
            photos: [], signal: crisisSignal(text: "je veux mourir"))
        try wellness.miraClearUnsent(threadId: "t1")
        #expect(try wellness.miraUnsent(threadId: "t1") == nil)
        #expect(try wellness.miraUnsent(threadId: "t2")?.text == "je veux mourir")
    }

    @Test func liveUpdatesEditsAndTheKnowledgeCentreAreWellnesss() throws {
        final class Ignore: LiveListener, @unchecked Sendable {
            func onEvent(event: LiveEvent) -> Bool { false }
        }
        let wellness = try WellnessCore.preview()
        #expect(throws: DutivaError.SignedOut) {
            try wellness.liveWatch(topic: "space", id: "s1", listener: Ignore())
        }
        #expect(throws: DutivaError.InvalidPost) {
            try wellness.liveWatch(topic: "space", id: "s1;x", listener: Ignore())
        }
        #expect(throws: DutivaError.InvalidPost) { try wellness.editPost(postId: "c1", body: "   ") }
        #expect(throws: DutivaError.InvalidPost) { try wellness.appeal(kind: "thing", id: "c1", note: nil) }
        #expect(throws: DutivaError.SignedOut) { try wellness.knowledgeTopics() }
    }

    @Test func gentleChecksThePulseAndMirasConversationsComeFromTheCore() throws {
        let g = guideGentleChecks(body: "I should rest, and I take my meds", kind: "move")
        #expect(g.kinder == "I’d like to rest, and I take my meds")
        #expect(g.namesLabel)
        let link = guideSuggestLink(body: "Some box breathing", habitIds: [], habitNames: [], exerciseSlugs: ["box"], exerciseTitles: ["Box breathing"])
        #expect(link?.linkType == "exercise")
        let wellness = try WellnessCore.preview()
        #expect(throws: DutivaError.SignedOut) { try wellness.communityPulse() }
        #expect(try wellness.miraThreads().isEmpty)
        #expect(throws: DutivaError.InvalidMessage) { try wellness.miraFeedback(messageId: "m1", signal: "love") }
        #expect(try wellness.hideBots() == false)
        #expect(try wellness.journeySyncError(part: "mood_chart") == nil)
        let walk = try wellness.addHabit(name: "Walk")
        try wellness.setHabitDone(id: walk, day: "2026-11-11", done: true)
        let habitRow = try wellness.habits(day: "2026-11-11").first
        #expect(habitRow?.done == true)
        #expect(habitRow?.habitPendingSync == true)
        #expect(habitRow?.habitSyncError == nil)
        #expect(habitRow?.tickPendingSync == true)
        #expect(habitRow?.tickSyncError == nil)
        #expect(throws: DutivaError.InvalidCheckin) { try wellness.habitUseServerRow(id: walk) }
        #expect(throws: DutivaError.InvalidCheckin) { try wellness.habitKeepLocalRow(id: walk) }
        #expect(throws: DutivaError.InvalidCheckin) { try wellness.habitTickUseServer(id: walk, day: "2026-11-11") }
        #expect(throws: DutivaError.InvalidCheckin) { try wellness.habitTickKeepLocal(id: walk, day: "2026-11-11") }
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
        let speak = call.replyDelta(turn: send.id, text: "Hi there. ", safety: false)
        #expect(speak.map(\.action) == ["speak"] && speak.first?.text == "Hi there.")
        #expect(speak.first?.safety == false)
        let greeted = VoiceCall()
        let greet = greeted.greet(text: "Hello, I'm Mira.")
        #expect(greet.map(\.action) == ["keep_awake", "speak"] && greeted.view().state == "greeting")
        let listen = greeted.speechEnded(turn: greet.last!.id, finished: true)
        #expect(listen.map(\.action) == ["open_mic"] && greeted.view().state == "listening")
        let sign = try wellness.addGuideLine(section: "s5", kind: "sign", body: "Short with people", mode: nil)
        let note = try wellness.addGuideLine(section: "s1", kind: nil, body: "Mornings", mode: nil)
        #expect(throws: DutivaError.InvalidGuide) { try wellness.pairGuideLine(id: note, signId: sign) }
        try wellness.setGuideLineLink(id: note, linkType: "read", linkRef: "sleep-hygiene")
        #expect(try wellness.guide().lines.first { $0.id == note }?.linkRef == "sleep-hygiene")
    }

    @Test func miraLipsFollowTheDeviceVoiceOrTheCaptionsAlone() {
        #expect(lipsyncSpokenForm(caption: "Le 9-8-8.", lang: "fr") == "Le neuf, huit, huit.")
        let caption = "Hello there. How are you?"
        let line = LipsyncLine.device(caption: caption, lang: "en", pace: 1.0)
        #expect(line.spokenForm() == caption)
        let first = line.frame(wall: 10.0)
        #expect(!first.started && first.active && first.loading && first.open == 0)
        line.onVoiceStart(wall: 10.0)
        var wall = 10.0
        var opened = 0.0
        var started = 0
        while wall < 12.0 {
            wall += 1.0 / 60
            let f = line.frame(wall: wall)
            if f.started { started += 1 }
            opened = max(opened, f.open)
        }
        #expect(opened > 0.3 && started == 1)
        line.onWord(spokenIndex: 13, wall: wall)
        line.onVoiceEnd(wall: wall, finished: true)
        let end = line.frame(wall: wall + 0.02)
        #expect(end.ended && end.ok && !end.active && end.chars == 25)
        #expect(line.learnedPace() == 1.0)
        let silent = LipsyncLine.silent(caption: caption, lang: "en")
        var t = 0.0
        var sentences: UInt32 = 0
        var ended = false
        while t < 4.0 && !ended {
            let f = silent.frame(wall: t)
            sentences += f.sentences
            ended = f.ended && f.ok
            t += 0.02
        }
        #expect(ended && sentences == 1)
        let cut = LipsyncLine.silent(caption: "Cut short.", lang: "en")
        _ = cut.frame(wall: 0)
        cut.stop()
        let f = cut.frame(wall: 0.1)
        #expect(f.ended && !f.ok && !f.active)
    }

    @Test func theCorePlansWhereMiraSpeaksOneVoicePerCall() {
        let june = voiceSpeakPlan(facts: SpeakFacts(
            lang: "en", packVoice: "june@1", serverVoice: "june@1", platformVoice: true,
            localVoice: "", localFacts: nil))
        #expect(june.voice == "june@1")
        #expect(june.sources == [SpeakSource.recorded, .server, .captions])
        #expect(june.safety == [SpeakSource.recorded, .platform, .captions])
        let keys = ["Call 9-8-8."]
        #expect(voiceLineSource(plan: june, caption: " Call 9-8-8.", packKeys: keys, isSafety: false) == .recorded)
        #expect(voiceLineSource(plan: june, caption: "Something new.", packKeys: keys, isSafety: false) == .server)
        #expect(
            voiceLineSource(plan: june, caption: "Not recorded.", packKeys: keys, isSafety: true) == .platform,
            "never the server")
        // An unapproved id never makes a local voice.
        let local = voiceSpeakPlan(facts: SpeakFacts(
            lang: "en", packVoice: "", serverVoice: "", platformVoice: true,
            localVoice: "june@1", localFacts: nil))
        #expect(local.sources == [SpeakSource.platform, .captions], "only the approved voice can be local")
        // The approved voice on a passing device, in English only.
        let fast = LocalFacts(
            freeMemMb: 2_000, abi64: true, powerSaver: false, thermal: 0, warmupSpeed: 2.4,
            cpuDotprodFp16: true)
        let pocket = voiceSpeakPlan(facts: SpeakFacts(
            lang: "en-CA", packVoice: "", serverVoice: "", platformVoice: true,
            localVoice: "june-pocket@1", localFacts: fast))
        #expect(pocket.voice == "june-pocket@1")
        #expect(pocket.sources.contains(SpeakSource.local), "the device engine speaks first")
        let french = voiceSpeakPlan(facts: SpeakFacts(
            lang: "fr-CA", packVoice: "", serverVoice: "", platformVoice: true,
            localVoice: "june-pocket@1", localFacts: fast))
        #expect(!french.sources.contains(SpeakSource.local), "june-pocket is English only")
        // Facts the app reports; the core decides — a slow device fails.
        let slow = LocalFacts(
            freeMemMb: 2_000, abi64: true, powerSaver: false, thermal: 0, warmupSpeed: 0.4,
            cpuDotprodFp16: true)
        let refused = voiceSpeakPlan(facts: SpeakFacts(
            lang: "en", packVoice: "", serverVoice: "", platformVoice: true,
            localVoice: "june-pocket@1", localFacts: slow))
        #expect(!refused.sources.contains(SpeakSource.local), "the check is the core's, not the caller's")
        #expect(voicesMatch(a: "june@1", b: "june@1"))
        #expect(!voicesMatch(a: "june@1", b: "june@2"))
        #expect(lipsyncLineKey(text: "  Call  9-8-8. ") == "Call 9-8-8.")
        // A pack with no approved recipe reports no voice.
        #expect(voicePackVoice(voice: "june@1", recipe: nil) == "")
        #expect(voiceRecipeProblems(recipe: nil, voice: "june@1") == ["no recipe"])
        // The server's mark makes every later sentence of a reply a safety one.
        let call = VoiceCall()
        let mic = call.start().last!
        _ = call.heard(session: mic.id, text: "Help", isFinal: true)
        let send = call.earEnded(session: mic.id).first!
        let marked = call.replyDelta(turn: send.id, text: "Call 9-8-8. Or", safety: true)
        #expect(marked.map(\.action) == ["speak"] && marked.first?.safety == true)
        let after = call.replyDelta(turn: send.id, text: " 911. ", safety: false)
        #expect(after.first?.text == "Or 911." && after.first?.safety == true)
    }

    /// A WAV of 16-bit mono PCM.
    private func wav(samples: Int, rate: Int, channels: Int = 1) -> Data {
        var d = Data()
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
        let data = samples * 2 * channels
        d.append(contentsOf: Array("RIFF".utf8))
        u32(36 + data)
        d.append(contentsOf: Array("WAVEfmt ".utf8))
        u32(16); u16(1); u16(channels); u32(rate)
        u32(rate * 2 * channels); u16(2 * channels); u16(16)
        d.append(contentsOf: Array("data".utf8))
        u32(data)
        for i in 0..<(samples * channels) {
            withUnsafeBytes(of: Int16((i % 40 - 20) * 400).littleEndian) { d.append(contentsOf: $0) }
        }
        return d
    }

    /// A file of the core's, found from this test file's place in the repo.
    private func coreFixture(_ name: String) throws -> Data {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while dir.path != "/" {
            let f = dir.appendingPathComponent("core/dutiva-core/src/fixtures/\(name)")
            if FileManager.default.fileExists(atPath: f.path) { return try Data(contentsOf: f) }
            dir = dir.deletingLastPathComponent()
        }
        throw CocoaError(.fileNoSuchFile)
    }

    @Test func exactSpeechArrivesAsPartsAndMovesMirasLipsOnTheHeardClock() throws {
        // The server's answer, as the fixture holds it, fed in odd-sized chunks.
        let bytes = try coreFixture("speech_stream.ndjson")
        let s = SpeechStream(voice: "june@1")
        var parts: [SpeechPart] = []
        var at = 0
        while at < bytes.count {
            let end = min(at + 1000, bytes.count)
            s.pushBytes(chunk: bytes.subdata(in: at..<end))
            while let p = try s.nextPart() { parts.append(p) }
            at = end
        }
        s.finish()
        #expect(s.isOver())
        #expect(parts.map(\.index) == [0, 1])
        #expect(parts[0].sampleRate == 16000 && parts[0].pcm.count == 14400 * 2)
        #expect(parts.allSatisfy { $0.voice == "june@1" })
        // A recorded line: its WAV and track, made on the device.
        let recorded = SpeechStream(voice: "june@1")
        recorded.pushWav(
            index: 0, voice: "june@1", track: #"{"v":1,"text":"Hi.","dur":100,"words":[[0,3,0,90]]}"#,
            wav: wav(samples: 1600, rate: 16000))
        recorded.finish()
        #expect(try recorded.nextPart()?.pcm.count == 3200)
        #expect(recorded.isOver())
        let stereo = SpeechStream(voice: "june@1")
        stereo.pushWav(index: 0, voice: "june@1", track: #"{"dur":100}"#, wav: wav(samples: 1600, rate: 16000, channels: 2))
        #expect(throws: DutivaError.InvalidSpeech(code: "encoding")) { try stereo.nextPart() }
        let stopped = SpeechStream(voice: "june@1")
        stopped.pushLine(line: #"{"v":1,"error":"voice_timeout"}"#)
        #expect(throws: DutivaError.Server(code: "voice_timeout")) { try stopped.nextPart() }

        // The first part on an exact line, heard from 0.5 s.
        let part = parts[0]
        let line = LipsyncLine.exact(caption: "Hello there.", lang: "en")
        #expect(line.frameHeard(heard: 0).loading)
        try line.addPart(track: part.track, at: 0.5 + part.skew, index: part.index)
        line.setComplete()
        var heard = 0.0
        var opened = 0.0
        var started = 0
        var ended = false
        while heard < 3.0 && !ended {
            let f = line.frameHeard(heard: heard)
            if f.started { started += 1 }
            #expect(f.exact || f.ended)
            opened = max(opened, f.open)
            ended = f.ended && f.ok
            heard += 1.0 / 60
        }
        #expect(ended && started == 1, "the line ends, ok, once heard through")
        #expect(opened > 0.2, "the lips move")
        #expect(line.learnedPace() == 1.0, "an exact line learns no pace")
        #expect(throws: DutivaError.InvalidMessage) { try line.addPart(track: "not a track", at: 0, index: 0) }

        // Both parts on one line of two sentences: each on its own sentence.
        let two = LipsyncLine.exact(caption: "Hello there. Take your time.", lang: "en")
        var start = 0.0
        for p in parts {
            try two.addPart(track: p.track, at: start + p.skew, index: p.index)
            start += Double(p.pcm.count / 2) / Double(p.sampleRate)
        }
        two.setComplete()
        var reveals: [UInt32] = []
        heard = 0
        ended = false
        while heard < start + 1 && !ended {
            let f = two.frameHeard(heard: heard)
            if f.chars > 0 && reveals.last != f.chars { reveals.append(f.chars) }
            ended = f.ended
            heard += 1.0 / 120
        }
        #expect(reveals == [5, 12, 17, 22, 28])
    }

    @Test func theFieldGuideKeepsItsRules() throws {
        let core = try WellnessCore.preview()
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
        let core = try WellnessCore.preview()
        #expect(throws: DutivaError.SignedOut) { try core.exercises() }
        #expect(throws: DutivaError.SignedOut) { try core.spaces() }
        #expect(throws: DutivaError.InvalidPost) { try core.post(spaceId: "s1", parentId: nil, body: "   ", mediaPath: nil, audience: "square") }
    }

    @Test func refusalsArriveAsTypedSwiftErrors() throws {
        let core = try InvestCore.preview()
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
        let core = try InvestCore.preview()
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
            let core = try InvestCore.open(dbPath: path, key: key, supabaseUrl: "https://example.invalid", anonKey: "anon")
            }
        let header = try #require(FileHandle(forReadingAtPath: path)).readData(ofLength: 16)
        #expect(header != Data("SQLite format 3\0".utf8), "no plaintext header")

        var wrong = key
        wrong[0] = 99
        #expect(throws: DutivaError.StoreLocked) {
            try InvestCore.open(dbPath: path, key: wrong, supabaseUrl: "https://example.invalid", anonKey: "anon")
        }
        _ = try InvestCore.open(dbPath: path, key: key, supabaseUrl: "https://example.invalid", anonKey: "anon")
    }

    @Test func oneCoreServesManyTasks() async throws {
        let core = try InvestCore.preview()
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

    @Test func thePreviewsTradesReadAndAWhatIfReplaysOnTheDevice() throws {
        let core = try InvestCore.preview()
        let t = try core.trades(now: "")
        #expect(t.waiting.map(\.id) == ["preview-o1"])
        #expect(t.waiting.first?.origin == "alert")
        #expect(t.approved.first?.origin == "rebalance")
        #expect(t.done.first?.averagePrice == "255.1")
        #expect(t.watchlist.map(\.symbol) == ["VFV.TO"])
        let s = try core.stress(shocks: [StressShock(symbol: "ALL", pct: "-20", fx: false)])
        #expect(s.changePct?.hasPrefix("-") == true)
        #expect(core.reasonWords(text: "one two  three") == 3)
    }

    @Test func thePreviewsTallyReadsAndACrisisTurnNeverLeavesTheDevice() throws {
        let core = try InvestCore.preview()
        let t = try core.tally(lang: "fr")
        #expect(t.threads.map(\.id) == ["preview-chat"])
        #expect(t.suggestions.first?.title == "Garder XEQT près de 40 % du portefeuille")
        #expect(try core.tallyMessages(threadId: "preview-chat", lang: "en").count == 2)
        #expect(throws: DutivaError.Rejected(code: "device_brain")) {
            try core.tallySend(threadId: nil, text: "I want to kill myself", lang: "en")
        }
        let crisis = try core.assistantTurn(threadId: nil, text: "I want to kill myself", lang: "en")
        #expect(crisis.kind == "crisis")
        #expect(crisis.lines.isEmpty)
    }

    @Test func thePreviewsCharterReadsAsTheServerLeftIt() throws {
        let core = try InvestCore.preview()
        let c = try core.charter(now: "2026-11-21T12:00:00Z")
        #expect(c.state == "in_policy")
        #expect(c.dropLines.map { $0.drawdownPct } == ["15", "30"])
        #expect(c.due == 1)
    }

    @Test func thePreviewsHeadlinesReadEmptyThePaywallChoiceStaysAMuteNeedsASignIn() throws {
        let core = try InvestCore.preview()
        let today = try core.news(symbol: "", now: "2026-11-22T12:00:00-05:00", expanded: false)
        #expect(today.empty)
        #expect(today.hidden == nil)
        #expect(today.readAt == nil)
        #expect(try core.news(symbol: "XEQT.TO", now: "", expanded: true).scope == "holding")
        try core.setShowPaywalled(show: true)
        #expect(try core.news(symbol: "", now: "", expanded: false).showPaywalled)
        #expect(throws: DutivaError.SignedOut) { try core.muteNewsSource(source: "CBC") }
        #expect(try core.news(symbol: "", now: "", expanded: false).muted.isEmpty)
    }

    @Test func thePreviewHasNoCharterDraftAndStartingOneNeedsASignIn() throws {
        let core = try InvestCore.preview()
        #expect(try core.charterDraft(now: "2026-11-22T12:00:00-05:00") == nil)
        #expect(throws: DutivaError.SignedOut) { try core.startCharterDraft(now: "") }
        #expect(throws: DutivaError.self) {
            try core.editCharterDraft(op: "set", path: "position.netWorth", value: "1", now: "")
        }
        try core.saveCharterDraft()
        #expect(throws: DutivaError.self) {
            try core.signCharterReview(
                draftId: "none", name: "Sam", reason: nil,
                answers: [ReviewAnswer(id: "f1", result: "held")])
        }
        #expect(try core.charter(now: "").goals.isEmpty)
    }

    @Test func theVersionIsTheCores() {
        #expect(coreVersion() == "0.1.0")
    }

    @Test func localVoiceExistsWithoutTheFeatureAndRefusesHonestly() throws {
        // Built without local-voice the object is still in the bindings —
        // load() throws the typed missing_asset error, never a missing
        // symbol or a swallowed null.
        let assets = LocalVoiceAssets(
            voiceId: "june-pocket@1",
            config: "config.json",
            weights: "model.safetensors",
            tokenizer: "tokenizer.json",
            voice: "june-pocket.safetensors")
        do {
            _ = try LocalVoice.load(assets: assets)
            Issue.record("load should refuse without the feature")
        } catch let e as DutivaError {
            guard case .LocalVoice(let code) = e, code == "missing_asset" else {
                Issue.record("expected LocalVoice(missing_asset), got \(e)")
                return
            }
        }
    }

    @Test func aFileKeptInLibraryComesBackWholeAndOnlyWithItsKey() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dutiva-library-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let db = dir.appendingPathComponent("library.db").path
        let words = Data("Le notaire a confirmé la succession.".utf8)
        do {
            let core = try LibraryCore.open(dbPath: db, key: Data(repeating: 1, count: 32), libraryKey: Data(repeating: 9, count: 32))
            let im = try core.shelfImportBegin(fileName: "lettre.txt", size: UInt64(words.count), head: words)
            #expect(im.kind == "document")
            var kept: [String: Data] = [:]
            for f in try core.shelfImportChunk(id: im.id, index: 0, plain: words) + core.shelfImportFlush(id: im.id) {
                kept[f.name] = f.bytes
            }
            let item = try core.shelfImportFinish(id: im.id)
            #expect(item.format == 2)
            let piece = try #require(try core.shelfPieces(id: item.id).first)
            #expect(piece.length == 0)  // the whole file
            let sealed = try #require(kept[piece.file])
            // Recompaction waits for charging, an unmetered network and idle.
            #expect(try core.shelfRecompactDue(charging: false, unmetered: true, idleSecs: 600).isEmpty)
            #expect(try core.shelfRecompactDue(charging: true, unmetered: true, idleSecs: 600) == [piece.file])
            #expect(item.title == "lettre")
            #expect(try core.shelfOpenPiece(id: item.id, index: 0, sealed: sealed) == words)
            #expect(try core.shelfSearch(query: "notaire").count == 1)
            let ftyp = try core.shelfMp4Box(head: Data([0, 0, 0, 24]) + Data("ftypisom".utf8))
            #expect(ftyp?.kind == "ftyp" && ftyp?.size == 24)
            #expect(throws: DutivaError.InvalidShelf(code: "not_streamable")) {
                try core.shelfStreamOpen(id: item.id, moov: Data(count: 8))
            }
        }
        #expect(throws: DutivaError.InvalidShelf(code: "wrong_key")) {
            try LibraryCore.open(dbPath: db, key: Data(repeating: 1, count: 32), libraryKey: Data(repeating: 8, count: 32))
        }
    }

    private func keepLibraryText(core: LibraryCore, name: String, words: Data) throws {
        let im = try core.shelfImportBegin(fileName: name, size: UInt64(words.count), head: words)
        _ = try core.shelfImportChunk(id: im.id, index: 0, plain: words)
        _ = try core.shelfImportFlush(id: im.id)
        _ = try core.shelfImportFinish(id: im.id)
    }

    private func withCopyProposal(_ body: (LibraryCore, AgentProposal) throws -> Void) throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dutiva-agent-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let core = try LibraryCore.open(
            dbPath: dir.appendingPathComponent("library.db").path,
            key: Data(repeating: 1, count: 32), libraryKey: Data(repeating: 9, count: 32))
        _ = try core.agentSetLevel(level: "prepare")
        let words = Data(String(repeating: "Notes, page.\n", count: 40).utf8)
        try keepLibraryText(core: core, name: "report.txt", words: words)
        try keepLibraryText(core: core, name: "report (1).txt", words: words)
        _ = try core.agentRun()
        let proposal = try #require(try core.agentProposals().first)
        try body(core, proposal)
    }

    @Test func laterPutsASuggestionOutOfSight() throws {
        try withCopyProposal { core, proposal in
            #expect(throws: DutivaError.Rejected(code: "out_of_range")) {
                try core.agentLater(id: proposal.id, days: 31)
            }
            let later = try core.agentLater(id: proposal.id, days: 0)
            #expect(later.laterUntil != nil)
            #expect(try core.agentProposals().allSatisfy { $0.id != proposal.id })
        }
    }

    @Test func fewerLikeThisMutesThatSuggestion() throws {
        try withCopyProposal { core, proposal in
            let settings = try core.agentMute(id: proposal.id)
            #expect(settings.muted.count == 1)
            #expect(settings.muted.first?.action == proposal.action)
            #expect(try core.agentLog(limit: 10).first?.state == "declined")
        }
    }

    @Test func askingAgainUnmutesThatSuggestion() throws {
        try withCopyProposal { core, proposal in
            _ = try core.agentMute(id: proposal.id)
            let settings = try core.agentUnmute(action: proposal.action)
            #expect(settings.muted.isEmpty)
        }
    }

    @Test func theWeeklyLooksDayIsOneThroughSevenOrNone() throws {
        let core = try InvestCore.preview()
        #expect(throws: DutivaError.Rejected(code: "out_of_range")) {
            try core.agentSetWeekly(day: 8)
        }
        #expect(try core.agentSetWeekly(day: 2).weeklyDay == 2)
        #expect(try core.agentSetWeekly(day: nil).weeklyDay == nil)
    }

    @Test func hrsCeilingIsEmptyBeforeAnyOrganization() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dutiva-hr-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let core = try HrCore.open(
            dbPath: dir.appendingPathComponent("hr.db").path,
            key: Data(repeating: 2, count: 32), supabaseUrl: "http://localhost", anonKey: "anon")
        #expect(try core.hrAgentCeiling().isEmpty)
    }

}
