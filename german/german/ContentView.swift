import SwiftUI

struct ContentView: View {
    @State private var tutorContext: TutorContext?
    @State private var showsCustomLesson = false
    @State private var customLessonDescription = ""
    @State private var submittedLessonDescription: String?
    @FocusState private var customLessonFocused: Bool
    @State private var speech: AnswerSpeech = {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--lesson-preview") { return LessonPreview.speech() }
        #endif
        return AnswerSpeech(credentials: KeychainStore())
    }()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("practice.mode") private var mode = PracticeMode.sentences
    @State private var sentenceModel: PracticeViewModel = {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--lesson-preview") { return LessonPreview.model() }
        #endif
        return PracticeViewModel(credentials: KeychainStore(), grader: OpenAIGrader(), sessionStore: .standard,
                                 makeTranscriber: { ElevenLabsTranscriber() })
    }()
    /// Story mode keeps its own story and progress, so switching modes loses nothing.
    @State private var storyModel: PracticeViewModel = {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--lesson-preview") { return LessonPreview.storyModel() }
        #endif
        return PracticeViewModel(mode: .story, credentials: KeychainStore(), grader: OpenAIGrader(), sessionStore: .story,
                                 makeTranscriber: { ElevenLabsTranscriber() })
    }()
    private func model(for mode: PracticeMode) -> PracticeViewModel { mode == .story ? storyModel : sentenceModel }
    private var model: PracticeViewModel { model(for: mode) }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                if model.needsMainBatch {
                    Label("German practice", systemImage: "text.bubble").font(.headline)
                    Text(mode == .story ? "A fresh story, one sentence at a time." : "Fresh practice, 10 questions at a time.").font(.title2)
                    Text(model.errorMessage ?? (mode == .story ? "A short beginner story to translate paragraph by paragraph." : "Mixed everyday topics at beginner level."))
                        .foregroundStyle(.secondary)
                    Button(model.mainBatchActionTitle, action: model.startMainBatch)
                        .buttonStyle(.borderedProminent).disabled(model.isPreparing)
                } else {
                    HStack {
                        Label(model.title, systemImage: "text.bubble")
                            .font(.headline)
                        Spacer()
                        Text(model.progress).monospacedDigit().foregroundStyle(.secondary)
                        Button(action: model.reloadQuestions) {
                            Label("Reload", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.bordered)
                        .disabled(!model.canReloadQuestions)
                        .help(model.storyParagraph != nil ? "Replace this story with a new one" : "Replace this set with fresh questions")
                        .accessibilityLabel(model.storyParagraph != nil ? "Reload story" : "Reload questions")
                    }
                    .padding(.bottom, 16)

                    if let parent = model.parentTitle {
                        VStack(spacing: 8) {
                            Text(model.breadcrumbs).font(.caption).foregroundStyle(.secondary)
                            Button("Return to \(parent)", action: model.returnToParent)
                                .disabled(!model.canStartLesson)
                        }
                    }
                    if let description = model.customLessonDescription {
                        Text(description).font(.callout).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center).textSelection(.enabled)
                    }

                    VStack(spacing: 0) {
                        Text(model.storyParagraph.map { "TRANSLATE THE HIGHLIGHTED SENTENCE · PARAGRAPH \($0.number) OF \($0.count)" } ?? "TRANSLATE INTO GERMAN")
                            .font(.caption.weight(.semibold))
                            .tracking(2)
                            .foregroundStyle(.secondary)
                        if let paragraph = model.storyParagraph {
                            StoryPromptView(paragraph: paragraph)
                                .id("\(model.sessionID)-\(model.sentence.id)")
                        } else {
                            SentencePromptView(sentence: model.sentence)
                                .id("\(model.sessionID)-\(model.sentence.id)")
                        }
                    }

                    WordFlowLayout() {
                        ForEach(model.tags) { tag in
                            Button(tag.title) { model.startLesson(tag) }
                                .buttonStyle(.bordered)
                                .clipShape(Capsule())
                                .help("Practice \(tag.title.lowercased()) in a new lesson")
                                .accessibilityLabel("Start lesson: \(tag.title)")
                                .disabled(!model.canStartLesson)
                        }
                        Button {
                            speech.stop()
                            showsCustomLesson = true
                        } label: {
                            Label("Custom lesson…", systemImage: "square.and.pencil")
                        }
                        .buttonStyle(.bordered)
                        .clipShape(Capsule())
                        .disabled(!model.canStartLesson)
                        .help("Describe what to practice, using this question as context")
                    }

                    if model.phase != .connecting {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("Your answer").font(.subheadline.weight(.medium))
                                Spacer()
                                if model.phase == .recording {
                                    Label("Listening", systemImage: "record.circle.fill")
                                        .font(.caption).foregroundStyle(.red)
                                } else if model.phase == .ready {
                                    Text("Edit if needed").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            if model.phase == .idle || model.phase == .ready {
                                TextField("Your German translation", text: Binding(get: { model.answer }, set: { model.answer = $0 }), axis: .vertical)
                                    .textFieldStyle(.plain)
                                    .lineLimit(2...5)
                                    .font(.title3)
                                    .accessibilityLabel("Your German answer")
                                    .onSubmit(model.check)
                                    .onKeyPress(.return, phases: .down) { press in
                                        guard !press.modifiers.contains(.shift) else { return .ignored }
                                        model.check()
                                        return .handled
                                    }
                            } else {
                                Text(model.answer.isEmpty ? "Your words will appear here…" : model.answer)
                                    .font(.title3)
                                    .foregroundStyle(model.answer.isEmpty ? .secondary : .primary)
                                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .topLeading)
                                    .textSelection(.enabled)
                            }
                        }
                        .padding(20)
                        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 16))
                    }

                    if let grade = model.grade, model.phase == .graded {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("\(grade.score)").font(.system(size: 36, weight: .semibold, design: .rounded))
                                Text("/ 5").font(.title3).foregroundStyle(.secondary)
                                Spacer()
                                Text(grade.score == 5 ? "Well done" : grade.score >= 3 ? "Keep going" : "Try once more")
                                    .foregroundStyle(.secondary)
                            }
                            HStack(alignment: .top, spacing: 12) {
                                Text(grade.germanAnswer).font(.title3).textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Button { speech.toggle(text: grade.germanAnswer) } label: {
                                    ZStack {
                                        Image(systemName: speech.state == .idle ? "speaker.wave.2.fill" : "stop.fill")
                                            .opacity(speech.state == .loading ? 0 : 1)
                                        if speech.state == .loading { ProgressView().controlSize(.small) }
                                    }.frame(width: 20, height: 20)
                                }
                                .buttonStyle(.bordered)
                                .help(speech.buttonLabel)
                                .accessibilityLabel(speech.buttonLabel)
                            }
                            if let message = speech.errorMessage {
                                Text(message).font(.callout).foregroundStyle(.secondary)
                            }
                            if let tip = grade.tip, !tip.isEmpty {
                                Text(tip).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
                        .accessibilityElement(children: .contain)
                    }

                    if let message = model.errorMessage {
                        Text(message).font(.callout).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center).textSelection(.enabled)
                    }

                    controls.controlSize(.large)
                    Button {
                        speech.stop()
                        tutorContext = TutorContext(lesson: model.title, sentence: model.sentence,
                                                    answer: model.answer, grade: model.grade)
                    } label: {
                        Label("Ask tutor", systemImage: "mic.bubble.fill")
                    }
                    .buttonStyle(.bordered)
                    .disabled(!model.canStartLesson)
                    .help("Start a voice conversation about this question and your answer")
                    if model.phase == .idle && model.errorMessage == nil {
                        Text("Type your translation or record it aloud.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: 620)
            .padding(40)
            .frame(maxWidth: .infinity)
        }
        .frame(minWidth: 480, minHeight: 520)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Practice mode", selection: $mode) {
                    ForEach(PracticeMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .help("Translate separate sentences, or a story one sentence at a time")
            }
            ToolbarItem { SettingsLink { Label("Settings", systemImage: "gearshape") } }
        }
        .sheet(isPresented: Binding(get: { model.showsGeneration }, set: { if !$0 { model.cancelLesson() } })) {
            VStack(spacing: 20) {
                if model.isPreparing {
                    ProgressView()
                    Text(model.preparingMain ? (model.mode == .story ? "Writing a fresh story…" : "Preparing 10 fresh practice questions…") : model.preparingCustom != nil ? "Preparing \(model.preparingCount) questions for your custom lesson…" : "Preparing \(model.preparingCount) questions about \(model.preparingTag?.title.lowercased() ?? "this topic")…")
                } else {
                    Text(model.lessonError ?? "Could not prepare the lesson.")
                    Button("Retry", action: model.retryGeneration)
                }
                Button("Cancel", action: model.cancelLesson).keyboardShortcut(.cancelAction)
            }
            .padding(32).frame(width: 380)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.saveProgress() }
        }
        .onChange(of: mode) { old, new in
            tutorContext = nil
            speech.reset()
            model(for: old).leave()
            model(for: new).prepareInitialBatchIfNeeded()
        }
        .sheet(item: $tutorContext) { context in
            TutorConversationView(context: context)
        }
        .sheet(isPresented: $showsCustomLesson, onDismiss: {
            // Wait until the composer closes before presenting generation progress.
            if let description = submittedLessonDescription {
                submittedLessonDescription = nil
                model.startCustomLesson(description)
            }
        }) {
            VStack(alignment: .leading, spacing: 18) {
                Text("What would you like to practice?").font(.title2.bold())
                VStack(alignment: .leading, spacing: 6) {
                    Text("Current question").font(.caption).foregroundStyle(.secondary)
                    Text(model.sentence.english).font(.headline)
                    Text("Your question, answer, and any feedback are included, so you can refer to “this example”.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
                TextField("For example: More questions like this about zu, zum, and zur", text: $customLessonDescription, axis: .vertical)
                    .lineLimit(3...7)
                    .textFieldStyle(.roundedBorder)
                    .focused($customLessonFocused)
                    .accessibilityLabel("Describe your custom lesson")
                Text("After this set, you’ll return to your current question.")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button("Cancel") { showsCustomLesson = false }
                        .keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("Create \(model.preferredLessonCount) questions") {
                        submittedLessonDescription = customLessonDescription.trimmingCharacters(in: .whitespacesAndNewlines)
                        showsCustomLesson = false
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(customLessonDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(24).frame(width: 480)
            .onAppear { customLessonFocused = true }
        }
        .task { model.prepareInitialBatchIfNeeded() }
        .onChange(of: model.sessions.last?.id) { _, _ in speech.reset() }
        .onChange(of: model.index) { _, _ in speech.reset() }
        .onChange(of: model.phase) { _, phase in if phase != .graded { speech.reset() } }
        .onChange(of: model.showsGeneration) { _, active in if active { speech.stop() } }
        .onDisappear { tutorContext = nil; speech.reset(); model.leave() }
        .onReceive(NotificationCenter.default.publisher(for: MicrophoneTest.willStart)) { _ in
            speech.stop()
            if model.phase == .connecting || model.phase == .recording || model.phase == .finalizing { model.leave() }
        }
    }

    @ViewBuilder private var controls: some View {
        switch model.phase {
        case .idle:
            HStack(spacing: 12) {
                Button(action: model.record) { Label("Record", systemImage: "mic.fill") }
                    .buttonStyle(.bordered)
                Button("Check answer", action: model.check)
                    .buttonStyle(.borderedProminent).disabled(!model.canCheck)
            }
        case .connecting:
            HStack {
                ProgressView().controlSize(.small)
                Text("Connecting…").foregroundStyle(.secondary)
                Button("Cancel", action: model.leave).buttonStyle(.bordered)
            }
        case .recording:
            HStack(spacing: 12) {
                Button("Reset", systemImage: "arrow.counterclockwise", action: model.record)
                    .buttonStyle(.bordered)
                Button("Stop", systemImage: "stop.fill", action: model.stop)
                    .buttonStyle(.borderedProminent)
            }
        case .finalizing:
            HStack {
                ProgressView().controlSize(.small)
                Text("Finishing transcription…").foregroundStyle(.secondary)
            }
        case .ready:
            HStack(spacing: 12) {
                Button("Record again", action: model.record).buttonStyle(.bordered)
                Button("Check answer", action: model.check)
                    .buttonStyle(.borderedProminent).disabled(!model.canCheck)
            }
        case .grading:
            HStack {
                ProgressView().controlSize(.small)
                Text("Checking your answer…").foregroundStyle(.secondary)
            }
        case .graded:
            HStack(spacing: 12) {
                Button("Try again", action: model.retry).buttonStyle(.bordered)
                Button(model.nextTitle, action: model.next)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }
}

private struct SentencePromptView: View {
    let sentence: PracticeSentence
    @State private var hoveredWord: Int?

    private var words: [SentenceWordHint] { SentenceHints.words(for: sentence) }
    private var hint: String? { words.first { $0.id == hoveredWord }?.german }

    var body: some View {
        VStack(spacing: 0) {
            WordFlowLayout() {
                ForEach(words) { word in
                    Text(word.english)
                        .font(.system(size: 32))
                        .fixedSize()
                        .foregroundStyle(hoveredWord == word.id ? Color.accentColor : .primary)
                        .underline(hoveredWord == word.id)
                        .accessibilityHint(word.german)
                        .onHover { hovering in
                            if hovering { hoveredWord = word.id }
                            else if hoveredWord == word.id { hoveredWord = nil }
                        }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 150)

            WordHintView(hint: hint)
        }
        .accessibilityElement(children: .contain)
    }
}

/// Shows one story paragraph with the sentence being translated highlighted; only its words give hints.
private struct StoryPromptView: View {
    let paragraph: PracticeViewModel.StoryParagraph
    @State private var hoveredWord: Int?

    private var words: [SentenceWordHint] { SentenceHints.words(for: paragraph.sentences[paragraph.active]) }
    private var hint: String? { words.first { $0.id == hoveredWord }?.german }

    var body: some View {
        VStack(spacing: 0) {
            // Words carry their own padding so the highlight runs unbroken along each line.
            WordFlowLayout(spacing: 0, lineSpacing: 6, centered: false) {
                ForEach(Array(paragraph.sentences.enumerated()), id: \.offset) { offset, sentence in
                    if offset == paragraph.active {
                        ForEach(words) { word in
                            Text(word.english)
                                .underline(hoveredWord == word.id)
                                .foregroundStyle(hoveredWord == word.id ? Color.accentColor : .primary)
                                .padding(.horizontal, 3.5)
                                .padding(.vertical, 3)
                                .background(Color.accentColor.opacity(0.2))
                                .accessibilityHint(word.german)
                                .onHover { hovering in
                                    if hovering { hoveredWord = word.id }
                                    else if hoveredWord == word.id { hoveredWord = nil }
                                }
                        }
                    } else {
                        ForEach(Array(sentence.english.split(whereSeparator: \.isWhitespace).enumerated()), id: \.offset) { _, word in
                            Text(String(word))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 3.5)
                                .padding(.vertical, 3)
                        }
                    }
                }
            }
            .font(.system(size: 22))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 28)
            .padding(.bottom, 16)

            WordHintView(hint: hint)
        }
        .accessibilityElement(children: .contain)
    }
}

/// Kept outside the hover targets so displaying a hint cannot move the words
/// or intercept the pointer and immediately dismiss itself.
private struct WordHintView: View {
    let hint: String?

    var body: some View {
        Text(hint ?? "Hover over a word for a hint.")
            .font(hint == nil ? .caption : .callout.weight(.medium))
            .foregroundStyle(hint == nil ? Color.secondary : .primary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.accentColor.opacity(hint == nil ? 0 : 0.1),
                        in: RoundedRectangle(cornerRadius: 10))
            .frame(maxWidth: .infinity, minHeight: 56)
            .allowsHitTesting(false)
    }
}

/// Wraps individual hover targets into lines without changing word order.
private struct WordFlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 5
    var centered = true

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(for subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !row.indices.isEmpty && row.width + spacing + size.width > width {
                rows.append(row)
                row = Row()
            }
            row.width += (row.indices.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(for: subviews, width: proposal.width ?? .infinity)
        return CGSize(width: rows.map(\.width).max() ?? 0,
                      height: rows.reduce(0) { $0 + $1.height } + CGFloat(max(0, rows.count - 1)) * lineSpacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(for: subviews, width: bounds.width) {
            var x = centered ? bounds.midX - row.width / 2 : bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                                      anchor: .topLeading, proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }
}

#Preview { ContentView() }
