import Foundation

enum PracticeMode: String, CaseIterable, Identifiable, Sendable {
    case sentences, story
    var id: Self { self }
    var title: String { self == .story ? "Story" : "Sentences" }
}

/// A generated story: paragraphs of individually translatable sentences.
struct Story: Sendable {
    let title: String
    let paragraphs: [[PracticeSentence]]

    /// Flattens the story into one session; `paragraphs` keeps the sentence count of each paragraph.
    func session() throws -> PracticeSession {
        let questions = paragraphs.joined().enumerated().map { index, sentence in
            PracticeSentence(id: index + 1, english: sentence.english, german: sentence.german,
                             tagIDs: sentence.tagIDs, wordHints: sentence.wordHints)
        }
        let sizes = paragraphs.map(\.count)
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw OpenAILessonGenerator.invalid }
        try Self.validate(questions, paragraphs: sizes)
        return PracticeSession(title: title, questions: questions, kind: .story, paragraphs: sizes)
    }

    static func validate(_ questions: [PracticeSentence], paragraphs: [Int]) throws {
        guard !questions.isEmpty, paragraphs.allSatisfy({ $0 > 0 }), paragraphs.reduce(0, +) == questions.count,
              Set(questions.map(\.id)).count == questions.count,
              questions.allSatisfy(OpenAILessonGenerator.isValid) else { throw OpenAILessonGenerator.invalid }
    }
}

@MainActor protocol StoryGenerating {
    /// `excluding` lists earlier story titles and sentences, so each story is new.
    func generate(excluding: [String], apiKey: String) async throws -> Story
}
