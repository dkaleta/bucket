import Foundation
import Testing
@testable import GermanPractice

@MainActor private struct Keys: CredentialStoring {
    func read(_ provider: APIProvider) throws -> String { "test" }
    func save(_ key: String, for provider: APIProvider) throws {}
}

@MainActor private final class Grader: Grading {
    var received: PracticeSentence?
    func grade(sentence: PracticeSentence, answer: String, apiKey: String) async throws -> Grade {
        received = sentence
        return Grade(score: 5, germanAnswer: sentence.german, tip: nil)
    }
}

@MainActor private final class Writer: StoryGenerating {
    var excluded: [[String]] = []
    func generate(excluding: [String], apiKey: String) async throws -> Story {
        excluded.append(excluding)
        let n = excluded.count
        func sentence(_ english: String) -> PracticeSentence {
            PracticeSentence(id: 0, english: english, german: "Deutsch", tagIDs: ["travel", "present"],
                             wordHints: english.split(separator: " ").map { _ in "Hinweis" })
        }
        return Story(title: "Story \(n)", paragraphs: [
            [sentence("Lena waits \(n)."), sentence("The train is late \(n).")],
            [sentence("She drinks coffee \(n).")]
        ])
    }
}

@MainActor private func settle(_ condition: () -> Bool) async {
    for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
}

@MainActor private func makeModel(_ writer: Writer, _ grader: Grader, store: PracticeSessionStore? = nil) -> PracticeViewModel {
    let defaults = UserDefaults(suiteName: "GermanPracticeTests.\(UUID())")!
    defaults.set(3, forKey: "practice.sentenceIndex")
    return PracticeViewModel(mode: .story, credentials: Keys(), grader: grader, defaults: defaults,
                             storyGenerator: writer, sessionStore: store) { fatalError("no recording") }
}

@MainActor @Test func storyCyclesSentencesWithinParagraphs() async {
    let writer = Writer(), grader = Grader()
    let model = makeModel(writer, grader)
    #expect(model.needsMainBatch)   // story mode never starts from the legacy sentence list
    model.prepareInitialBatchIfNeeded()
    await settle { model.hasQuestion && !model.showsGeneration }
    #expect(model.title == "Story 1")
    #expect(model.progress == "1 / 3")
    #expect(model.storyParagraph?.sentences.count == 2)
    #expect(model.storyParagraph?.active == 0)
    #expect(model.nextTitle == "Next")

    model.answer = "Lena wartet."
    model.check()
    await settle { model.phase == .graded }
    #expect(grader.received?.context == "Lena waits 1. The train is late 1.")
    model.next()
    #expect(model.storyParagraph?.active == 1)
    #expect(model.storyParagraph?.number == 1)
    #expect(model.nextTitle == "Next paragraph")

    model.answer = "x"; model.check()
    await settle { model.phase == .graded }
    model.next()
    #expect(model.storyParagraph?.number == 2)
    #expect(model.storyParagraph?.count == 2)
    #expect(model.storyParagraph?.active == 0)
    #expect(model.nextTitle == "Next story")

    model.answer = "x"; model.check()
    await settle { model.phase == .graded }
    model.next()
    await settle { model.title == "Story 2" }
    #expect(model.title == "Story 2")
    #expect(writer.excluded.last?.contains("Story 1") == true)
}

@MainActor @Test func storyProgressIsRestored() async throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "story-\(UUID()).json")
    defer { try? FileManager.default.removeItem(at: url) }
    let store = PracticeSessionStore(url: url)
    let model = makeModel(Writer(), Grader(), store: store)
    model.prepareInitialBatchIfNeeded()
    await settle { model.hasQuestion && !model.showsGeneration }
    model.answer = "x"; model.check()
    await settle { model.phase == .graded }
    model.next(); model.answer = "y"; model.check()
    await settle { model.phase == .graded }
    model.next()
    model.saveProgress()

    let restored = makeModel(Writer(), Grader(), store: store)
    #expect(restored.title == "Story 1")
    #expect(restored.storyParagraph?.number == 2)
}

@MainActor @Test func storyRejectsMismatchedParagraphs() {
    let sentence = PracticeSentence(id: 1, english: "Hello there.", german: "Hallo.", tagIDs: ["travel", "present"], wordHints: ["hallo", "da"])
    #expect(throws: (any Error).self) { try Story.validate([sentence], paragraphs: [2]) }
    #expect(throws: (any Error).self) { _ = try Story(title: "T", paragraphs: []).session() }
}

@MainActor @Test func storyHintsSurviveMiscountedWords() {
    // Merged, extra, and missing entries each cost at most their own hint.
    let hints = OpenAIStoryGenerator.hints(for: "Now she can walk home.", from: [
        ("Now", "jetzt"), ("she can", "sie kann"), ("slowly", "langsam"), ("home.", "nach Hause")])
    #expect(hints == ["jetzt", "sie kann", "sie kann", "Hint unavailable", "nach Hause"])
}
