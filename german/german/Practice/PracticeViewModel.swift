import Foundation
import Observation

@MainActor @Observable
final class PracticeViewModel {
    enum Phase { case idle, connecting, recording, finalizing, ready, grading, graded }
    private(set) var phase: Phase = .idle
    private(set) var index: Int
    private(set) var grade: Grade?
    private(set) var errorMessage: String?
    var answer = "" { didSet { scheduleSave() } }
    private(set) var sessions: [PracticeSession] = []
    private(set) var preparingTag: LessonTag?
    private(set) var preparingCustom: CustomLessonRequest?
    private(set) var lessonError: String?
    private(set) var isPreparing = false
    private(set) var preparingCount = 10
    private(set) var recentPrompts: [String] = []
    private(set) var preparingMain = false
    private var reloadingLesson = false
    private var pendingBatch = false
    private var didAttemptInitialBatch = false
    var needsMainBatch: Bool { sessions.isEmpty || (sessions.count == 1 && sessions[0].kind == .legacy) }
    var mainBatchActionTitle: String {
        if mode == .story { return pendingBatch ? "Retry writing a story" : "Write a story" }
        return pendingBatch ? "Retry preparing 10 questions" : "Prepare 10 questions"
    }
    var hasQuestion: Bool { !sessions.isEmpty }
    var showsGeneration: Bool { preparingMain || preparingTag != nil || preparingCustom != nil }
    let mode: PracticeMode
    private let generator: any LessonGenerating
    private let storyGenerator: any StoryGenerating
    private var sessionStore: PracticeSessionStore?
    private var saveTask: Task<Void, Never>?
    private var generationTask: Task<Void, Never>?
    private var generationID = UUID()

    private let credentials: any CredentialStoring
    private let makeTranscriber: () -> any Transcribing
    private let grader: any Grading
    private let defaults: UserDefaults
    private var transcriber: (any Transcribing)?
    private var transcript = TranscriptAccumulator()
    private var task: Task<Void, Never>?
    private var attemptID = UUID()

    var sentence: PracticeSentence { sessions.last!.questions[index] }
    var sessionID: UUID { sessions.last!.id }
    var title: String { sessions.last?.title ?? "German practice" }
    var parentTitle: String? { sessions.dropLast().last?.title }
    var breadcrumbs: String { sessions.map(\.title).joined(separator: " › ") }
    var canStartLesson: Bool { hasQuestion && !showsGeneration && (phase == .idle || phase == .ready || phase == .graded) }
    private var currentLessonTag: LessonTag? {
        guard let current = sessions.last else { return nil }
        return current.focusTagID.flatMap(LessonTag.find) ?? LessonTag.all.first { $0.title == current.title }
    }
    var canReloadQuestions: Bool { canStartLesson && (sessions.count == 1 || currentLessonTag != nil || sessions.last?.customRequest != nil) }
    var customLessonDescription: String? { sessions.last?.customRequest?.description }
    var preferredLessonCount: Int {
        let count = defaults.integer(forKey: "practice.lessonSize")
        return [5,10,20].contains(count) ? count : 10
    }
    private var excludedPrompts: [String] {
        Sentences.all.map(\.english) + recentPrompts + sessions.flatMap { $0.questions.map(\.english) }
    }
    var tags: [LessonTag] { sentence.tagIDs.compactMap(LessonTag.find) }
    var progress: String { "\(index + 1) / \(sessions.last!.questions.count)" }
    var isLast: Bool { index == sessions.last!.questions.count - 1 }

    struct StoryParagraph {
        let number: Int
        let count: Int
        let sentences: [PracticeSentence]
        /// Offset of the sentence being translated within `sentences`.
        let active: Int
    }
    /// The paragraph around the current sentence, when the current session is a story.
    var storyParagraph: StoryParagraph? {
        guard let session = sessions.last, let sizes = session.paragraphs else { return nil }
        var start = 0
        for (number, size) in sizes.enumerated() {
            if index < start + size, start + size <= session.questions.count {
                return StoryParagraph(number: number + 1, count: sizes.count,
                                      sentences: Array(session.questions[start..<start + size]), active: index - start)
            }
            start += size
        }
        return nil
    }
    var nextTitle: String {
        if isLast { return parentTitle.map { "Return to \($0)" } ?? (mode == .story ? "Next story" : "Next 10 questions") }
        if let paragraph = storyParagraph, paragraph.active == paragraph.sentences.count - 1 { return "Next paragraph" }
        return "Next"
    }
    var canCheck: Bool {
        hasQuestion && !showsGeneration && (phase == .idle || phase == .ready)
            && !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    init(mode: PracticeMode = .sentences, credentials: any CredentialStoring, grader: any Grading,
         defaults: UserDefaults = .standard,
         generator: (any LessonGenerating)? = nil,
         storyGenerator: (any StoryGenerating)? = nil,
         sessionStore: PracticeSessionStore? = nil, makeTranscriber: @escaping () -> any Transcribing) {
        self.credentials = credentials
        self.grader = grader
        self.defaults = defaults
        self.mode = mode
        self.generator = generator ?? OpenAILessonGenerator()
        self.storyGenerator = storyGenerator ?? OpenAIStoryGenerator()
        self.sessionStore = sessionStore
        self.makeTranscriber = makeTranscriber
        index = min(max(defaults.integer(forKey: "practice.sentenceIndex"), 0), Sentences.all.count - 1)
        if mode == .sentences, defaults.object(forKey: "practice.sentenceIndex") != nil {
            sessions = [PracticeSession(title: "German practice", questions: Sentences.all, index: index, kind: .legacy)]
        }
        do {
            if let restored = try sessionStore?.loadSnapshot() {
                sessions = restored.sessions
                recentPrompts = QuestionHistory.adding(sessions.filter { $0.kind != .legacy }.flatMap { $0.questions.map(\.english) }, to: restored.recentPrompts ?? [])
                pendingBatch = restored.pendingBatch ?? false
                didAttemptInitialBatch = pendingBatch
                restoreCurrent()
            }
        } catch {
            // Preserve the original bytes before allowing a fresh snapshot to replace them.
            if let store = self.sessionStore {
                do {
                    try FileManager.default.copyItem(at: store.url, to: store.url.appendingPathExtension("unreadable-" + UUID().uuidString))
                } catch { self.sessionStore = nil }
            }
            errorMessage = "Saved lessons could not be restored. Start a fresh batch to continue."
        }
    }

    func record() {
        guard hasQuestion, !showsGeneration else { return }
        cancelWork()
        answer = ""
        grade = nil
        errorMessage = nil
        transcript = TranscriptAccumulator()
        phase = .connecting
        let id = attemptID
        task = Task { [weak self] in
            guard let self else { return }
            do {
                let key = try credentials.read(.elevenLabs)
                guard !key.isEmpty else { throw PracticeError(message: "Add your ElevenLabs API key in Settings to record.") }
                let service = makeTranscriber()
                transcriber = service
                service.onEvent = { [weak self] event in
                    guard let self, self.attemptID == id,
                          self.phase == .recording || self.phase == .finalizing else { return }
                    self.transcript.apply(event)
                    self.answer = self.transcript.text
                }
                service.onFailure = { [weak self] error in
                    guard let self, self.attemptID == id else { return }
                    self.recover(error, id: id)
                }
                try await service.start(apiKey: key)
                guard attemptID == id, !Task.isCancelled else { return }
                phase = .recording
            } catch {
                recover(error, id: id)
            }
        }
    }

    func stop() {
        guard phase == .recording, let service = transcriber else { return }
        phase = .finalizing
        let id = attemptID
        task = Task { [weak self] in
            guard let self else { return }
            do {
                try await service.stop()
                guard attemptID == id, !Task.isCancelled else { return }
                service.cancel()
                transcriber = nil
                phase = .ready
                if answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    errorMessage = "No speech was detected. Try recording again."
                }
            } catch { recover(error, id: id) }
        }
    }

    func check() {
        guard canCheck else { return }
        phase = .grading
        errorMessage = nil
        let id = attemptID
        let submittedAnswer = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        var submittedSentence = sentence
        submittedSentence.context = storyParagraph?.sentences.map(\.english).joined(separator: " ")
        task = Task { [weak self] in
            guard let self else { return }
            do {
                let key = try credentials.read(.openAI)
                guard !key.isEmpty else { throw PracticeError(message: "Add your OpenAI API key in Settings to check your answer.") }
                let result = try await grader.grade(sentence: submittedSentence, answer: submittedAnswer, apiKey: key)
                guard attemptID == id, !Task.isCancelled else { return }
                grade = result
                phase = .graded
                saveProgress()
            } catch { recover(error, id: id) }
        }
    }

    func retry() {
        cancelWork()
        answer = ""
        grade = nil
        errorMessage = nil
        phase = .idle
        saveProgress()
    }

    func next() {
        guard phase == .graded else { return }
        if isLast && sessions.count > 1 { returnToParent(); return }
        if isLast { startMainBatch(); return }
        index += 1
        if sessions.count == 1 && sessions[0].kind == .legacy { defaults.set(index, forKey: "practice.sentenceIndex") }
        retry()
    }

    func leave() {
        cancelWork()
        if phase != .graded { phase = answer.isEmpty ? .idle : .ready }
        cancelLesson()
        saveProgress()
    }

    func prepareInitialBatchIfNeeded() {
        guard needsMainBatch, !didAttemptInitialBatch else { return }
        didAttemptInitialBatch = true
        startMainBatch()
    }

    func retryGeneration() {
        if preparingMain { startMainBatch() }
        else if let custom = preparingCustom { prepareCustomLesson(custom, replacingCurrent: reloadingLesson) }
        else if let tag = preparingTag { startLesson(tag, replacingCurrent: reloadingLesson) }
    }

    func startMainBatch() {
        guard !isPreparing, sessions.count <= 1,
              needsMainBatch || canStartLesson || (preparingMain && (phase == .idle || phase == .ready || phase == .graded)) else { return }
        didAttemptInitialBatch = true
        preparingMain = true
        pendingBatch = true
        preparingCount = 10
        isPreparing = true
        lessonError = nil
        saveProgress()
        let id = UUID()
        generationID = id
        let excluded = excludedPrompts
        generationTask = Task { [weak self] in
            guard let self else { return }
            do {
                let key = try credentials.read(.openAI)
                guard !key.isEmpty else { throw PracticeError(message: "Add your OpenAI API key in Settings to prepare practice questions.") }
                let next: PracticeSession
                if mode == .story {
                    let story = try await storyGenerator.generate(excluding: recentPrompts, apiKey: key)
                    guard generationID == id, !Task.isCancelled else { return }
                    next = try story.session()
                } else {
                    let questions = try await generator.generate(request: .mixedBeginner, count: 10, excluding: excluded, apiKey: key)
                    guard generationID == id, !Task.isCancelled else { return }
                    try OpenAILessonGenerator.validate(questions, count: 10, excluding: excluded)
                    next = PracticeSession(title: "German practice", questions: questions, kind: .mixed)
                }
                // Story titles join the history so the next story differs from earlier ones.
                let history = QuestionHistory.adding((mode == .story ? [next.title] : []) + next.questions.map(\.english), to: recentPrompts)
                // Persist the validated replacement before discarding the current batch.
                try sessionStore?.save([next], recentPrompts: history)
                cancelWork()
                sessions = [next]
                recentPrompts = history
                pendingBatch = false
                preparingMain = false
                isPreparing = false
                restoreCurrent()
                saveProgress()
            } catch {
                guard generationID == id, !Task.isCancelled else { return }
                isPreparing = false
                lessonError = error.localizedDescription
            }
        }
    }

    func reloadQuestions() {
        guard canReloadQuestions else { return }
        if sessions.count == 1 { startMainBatch() }
        else if let custom = sessions.last?.customRequest { prepareCustomLesson(custom, replacingCurrent: true) }
        else if let tag = currentLessonTag { startLesson(tag, replacingCurrent: true) }
    }

    func startLesson(_ tag: LessonTag, replacingCurrent: Bool = false) {
        guard canStartLesson || (preparingTag?.id == tag.id && !isPreparing) else { return }
        guard !replacingCurrent || sessions.count > 1 else { return }
        saveProgress()
        let parent = replacingCurrent ? sessions[sessions.count - 2] : sessions.last!
        prepareLesson(request: .focused(tag, parent.questions[parent.index]), tag: tag, custom: nil, replacingCurrent: replacingCurrent)
    }

    func startCustomLesson(_ description: String) {
        let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canStartLesson, !text.isEmpty else { return }
        let custom = CustomLessonRequest(description: text, source: sentence, learnerAnswer: answer, grade: grade)
        prepareCustomLesson(custom, replacingCurrent: false)
    }

    private func prepareCustomLesson(_ custom: CustomLessonRequest, replacingCurrent: Bool) {
        guard canStartLesson || (preparingCustom != nil && !isPreparing) else { return }
        guard !replacingCurrent || sessions.count > 1 else { return }
        saveProgress()
        prepareLesson(request: .custom(custom), tag: nil, custom: custom, replacingCurrent: replacingCurrent)
    }

    private func prepareLesson(request: PracticeGenerationRequest, tag: LessonTag?, custom: CustomLessonRequest?, replacingCurrent: Bool) {
        reloadingLesson = replacingCurrent
        preparingTag = tag
        preparingCustom = custom
        lessonError = nil
        isPreparing = true
        let id = UUID()
        generationID = id
        let excluded = excludedPrompts
        let count = replacingCurrent ? sessions.last!.questions.count : preferredLessonCount
        preparingCount = count
        generationTask = Task { [weak self] in
            guard let self else { return }
            do {
                let key = try credentials.read(.openAI)
                guard !key.isEmpty else { throw PracticeError(message: "Add your OpenAI API key in Settings to prepare a lesson.") }
                let questions = try await generator.generate(request: request, count: count, excluding: excluded, apiKey: key)
                guard generationID == id, !Task.isCancelled else { return }
                try OpenAILessonGenerator.validate(questions, count: count, excluding: excluded)
                let next = PracticeSession(title: tag?.title ?? "Custom practice", questions: questions,
                                           kind: .focused, focusTagID: tag?.id, customRequest: custom)
                var updated = sessions
                if replacingCurrent { updated[updated.count - 1] = next }
                else { updated.append(next) }
                let history = QuestionHistory.adding(questions.map(\.english), to: recentPrompts)
                try sessionStore?.save(updated, recentPrompts: history, pendingBatch: pendingBatch)
                cancelWork()
                sessions = updated
                recentPrompts = history
                restoreCurrent()
                preparingTag = nil
                preparingCustom = nil
                isPreparing = false
                saveProgress()
            } catch {
                guard generationID == id, !Task.isCancelled else { return }
                isPreparing = false
                lessonError = error.localizedDescription
            }
        }
    }

    func cancelLesson() {
        generationID = UUID()
        generationTask?.cancel()
        generationTask = nil
        preparingTag = nil
        preparingCustom = nil
        reloadingLesson = false
        preparingMain = false
        isPreparing = false
        lessonError = nil
        // Preserve the interrupted marker so reopening does not silently retry generation.
        saveProgress()
    }

    func returnToParent() {
        guard sessions.count > 1 else { return }
        cancelLesson()
        cancelWork()
        sessions.removeLast()
        restoreCurrent()
        saveProgress()
        if needsMainBatch { startMainBatch() }
    }

    private func restoreCurrent() {
        guard let current = sessions.last else { return }
        index = current.index
        answer = current.answer
        grade = current.grade
        errorMessage = nil
        phase = grade != nil ? .graded : answer.isEmpty ? .idle : .ready
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            self?.saveProgress()
        }
    }

    func saveProgress() {
        saveTask?.cancel()
        guard !sessions.isEmpty else {
            do { try sessionStore?.save([], recentPrompts: recentPrompts, pendingBatch: pendingBatch) }
            catch { errorMessage = "Your progress could not be saved on this Mac." }
            return
        }
        let last = sessions.count - 1
        sessions[last].index = index
        sessions[last].answer = answer
        sessions[last].grade = phase == .graded ? grade : nil
        do { try sessionStore?.save(sessions, recentPrompts: recentPrompts, pendingBatch: pendingBatch) }
        catch { errorMessage = "Your progress could not be saved on this Mac." }
    }

    private func recover(_ error: Error, id: UUID) {
        guard id == attemptID else { return }
        cancelWork()
        errorMessage = error.localizedDescription
        phase = answer.isEmpty ? .idle : .ready
    }

    private func cancelWork() {
        attemptID = UUID()
        task?.cancel()
        task = nil
        transcriber?.cancel()
        transcriber = nil
    }
}
