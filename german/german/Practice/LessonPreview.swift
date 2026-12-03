#if DEBUG
import Foundation

/// Isolated UI fixture: never reads credentials, saves user state, or contacts providers.
@MainActor enum LessonPreview {
    static func tutor() -> VoiceTutor {
        VoiceTutor(credentials: Keys(), makeConnection: { PreviewTutor() })
    }
    private final class PreviewTutor: TutorConnecting {
        var onEvent: ((TutorEvent) -> Void)?
        var onFailure: ((Error) -> Void)?
        func connect(context: TutorContext, apiKey: String) async throws {
            try await Task.sleep(for: .milliseconds(300))
            onEvent?(.status(.listening))
            onEvent?(.input(level: 0.45, secondsSent: 3))
            onEvent?(.transcript(id: "preview", role: .tutor,
                                text: "Preview: ready to discuss ‘\(context.question)’ and your answer. Microphone and network are disabled in this preview.", append: false))
        }
        func setMuted(_ muted: Bool) {}
        func testSpeaker() throws { onEvent?(.playback("Preview: speaker test completed")) }
        func interrupt() async throws {}
        func disconnect() {}
    }
    static func speech() -> AnswerSpeech {
        AnswerSpeech(credentials: Keys(), generator: PreviewSpeech(), player: PreviewPlayer())
    }
    private struct PreviewSpeech: SpeechGenerating {
        func audio(text: String, apiKey: String) async throws -> Data {
            try await Task.sleep(for: .seconds(1))
            return Data([0])
        }
    }
    private struct PreviewPlayer: SpeechPlaying {
        func play(_ data: Data) async throws { try await Task.sleep(for: .seconds(3)) }
        func stop() {}
    }
    static func model() -> PracticeViewModel {
        let defaults = UserDefaults(suiteName: "GermanPractice.LessonPreview")!
        defaults.set(78, forKey: "practice.sentenceIndex")
        defaults.set(5, forKey: "practice.lessonSize")
        return PracticeViewModel(credentials: Keys(), grader: Grader(), defaults: defaults,
                                 generator: Generator(), makeTranscriber: { ElevenLabsTranscriber() })
    }
    static func storyModel() -> PracticeViewModel {
        let defaults = UserDefaults(suiteName: "GermanPractice.LessonPreview")!
        return PracticeViewModel(mode: .story, credentials: Keys(), grader: Grader(), defaults: defaults,
                                 generator: Generator(), storyGenerator: StoryWriter(),
                                 makeTranscriber: { ElevenLabsTranscriber() })
    }
    private final class StoryWriter: StoryGenerating {
        private var batch = 0
        func generate(excluding: [String], apiKey: String) async throws -> Story {
            batch += 1
            try await Task.sleep(for: .milliseconds(300))
            func sentence(_ english: String, _ german: String) -> PracticeSentence {
                PracticeSentence(id: 0, english: english, german: german, tagIDs: ["travel", "present"],
                                 wordHints: english.split(whereSeparator: \.isWhitespace).map { "Hinweis: \($0)" })
            }
            return Story(title: "The late train \(batch)", paragraphs: [
                [sentence("Lena waits at the station.", "Lena wartet am Bahnhof."),
                 sentence("Her train is late again.", "Ihr Zug hat wieder Verspätung."),
                 sentence("She buys a coffee and reads the news on her phone.", "Sie kauft einen Kaffee und liest die Nachrichten auf ihrem Handy.")],
                [sentence("A man asks her a question.", "Ein Mann stellt ihr eine Frage."),
                 sentence("Where does the train to Berlin leave?", "Wo fährt der Zug nach Berlin ab?"),
                 sentence("Lena shows him the platform.", "Lena zeigt ihm das Gleis.")],
                [sentence("Finally the train arrives.", "Endlich kommt der Zug an."),
                 sentence("They travel together and talk.", "Sie fahren zusammen und reden.")]
            ])
        }
    }
    private struct Keys: CredentialStoring {
        func read(_ provider: APIProvider) throws -> String { provider == .openAI ? "preview" : "" }
        func save(_ key: String, for provider: APIProvider) throws {}
    }
    private struct Grader: Grading {
        func grade(sentence: PracticeSentence, answer: String, apiKey: String) async throws -> Grade {
            Grade(score: 5, germanAnswer: sentence.german, tip: nil)
        }
    }
    private final class Generator: LessonGenerating {
        private var batch = 0
        func generate(request: PracticeGenerationRequest, count: Int, excluding: [String], apiKey: String) async throws -> [PracticeSentence] {
        let tag: LessonTag
        switch request {
        case .mixedBeginner, .custom: tag = LessonTag.find("when")!
        case .focused(let focus, _): tag = focus
        }
            batch += 1
            let offset = batch * 20
            try await Task.sleep(for: .milliseconds(300))
            return (1...count).map { index in
                PracticeSentence(id: index, english: "Does train \(index + offset) leave today?",
                    german: "Fährt Zug \(index + offset) heute ab?", tagIDs: [tag.id, tag.id == "when" ? "separable" : "when"],
                    wordHints: ["question helper", "der Zug", "\(index + offset)", "abfahren", "heute"])
            }
        }
    }
}
#endif
