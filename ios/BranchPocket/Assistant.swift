import SwiftUI
import UIKit

// MARK: - Model

/// One conversation. A repository's conversation can propose Git plans; the general one (no repository) cannot.
@MainActor @Observable
final class AIConversation {
    struct Entry: Identifiable {
        enum Role { case user, assistant, result, error }
        let id = UUID()
        let role: Role
        let text: String
        var plan: AIPlan? = nil
        var revision: String? = nil
        var planHandled = false
        /// A plan result where a step failed and the rest did not run.
        var incomplete = false
    }

    let repository: Repository?
    private(set) var entries: [Entry] = []
    private(set) var waiting = false
    var draft = ""

    init(repository: Repository?) { self.repository = repository }

    private var route: String { repository.map { "v1/repositories/\($0.id)/ai/" } ?? "v1/ai/" }

    func reset() {
        guard !waiting else { return }
        entries = []
    }

    func send(_ raw: String, connection: Connection) async {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !waiting else { return }
        draft = ""
        entries.append(Entry(role: .user, text: text))
        waiting = true
        defer { waiting = false }
        // History lives only on the phone; execution results go along as assistant turns so the model knows what ran.
        let messages = entries.compactMap { entry -> AIMessage? in
            switch entry.role {
            case .user: AIMessage(role: "user", content: entry.text)
            case .assistant, .result: entry.text.isEmpty ? nil : AIMessage(role: "assistant", content: entry.text)
            case .error: nil
            }
        }
        do {
            let response: AIChatResponse = try await connection.client()
                .post(route + "chat", AIChatRequest(messages: messages), timeout: AI.timeout)
            entries.append(Entry(role: .assistant, text: response.reply ?? "", plan: response.plan, revision: response.revision))
        } catch {
            entries.append(Entry(role: .error, text: Self.describe(error)))
        }
    }

    func cancelPlan(_ id: UUID) {
        if let index = entries.firstIndex(where: { $0.id == id }) { entries[index].planHandled = true }
    }

    /// Runs a confirmed plan. Returns whether anything was sent to the Mac (so the screens reload).
    func execute(_ id: UUID, connection: Connection) async -> Bool {
        guard repository != nil, !waiting, let index = entries.firstIndex(where: { $0.id == id }),
              let plan = entries[index].plan, let revision = entries[index].revision else { return false }
        entries[index].planHandled = true
        waiting = true
        defer { waiting = false }
        do {
            let response: AIExecuteResponse = try await connection.client()
                .post(route + "execute", AIExecuteRequest(revision: revision, steps: plan.steps), timeout: AI.executeTimeout)
            var lines = response.results.map { ($0.ok ? "✓ " : "✗ ") + $0.message }
            if response.results.count < plan.steps.count { lines.append("其余 \(plan.steps.count - response.results.count) 步未执行") }
            let incomplete = response.results.contains { !$0.ok } || response.results.count < plan.steps.count
            entries.append(Entry(role: .result, text: "执行结果\n" + lines.joined(separator: "\n"), incomplete: incomplete))
        } catch {
            entries.append(Entry(role: .error, text: Self.describe(error) + "\n请检查刷新后的状态再重试。"))
        }
        return true
    }

    private static func describe(_ error: Error) -> String {
        let text = error.localizedDescription
        // Macs from before the AI feature answer 404 with this body.
        return text == "Not found" ? "Mac 上的 BranchPocket 版本过旧，请先更新 Mac 版" : text
    }
}

/// The floating assistant for the whole app. Screens report their repository as they appear,
/// so the panel always talks about the screen underneath it.
@MainActor @Observable
final class Assistant {
    private(set) var isPresented = false
    /// The repository of the screen on top; nil on Home and the group lists (general mode).
    var repository: Repository?
    /// Bumped after a plan ran in a repository, so its screen reloads.
    private(set) var executions: [String: Int] = [:]

    @ObservationIgnored private let library: Library
    @ObservationIgnored private var conversations: [String: AIConversation] = [:]

    init(library: Library) { self.library = library }

    var connection: Connection { library.connection }

    /// One conversation per repository (and one general), kept while the app runs.
    var conversation: AIConversation {
        let key = repository?.id ?? ""
        if let existing = conversations[key] { return existing }
        let created = AIConversation(repository: repository)
        conversations[key] = created
        return created
    }

    func present() { isPresented = true }
    func dismiss() { isPresented = false }

    func execute(_ entry: UUID) async {
        let conversation = conversation
        guard await conversation.execute(entry, connection: connection), let id = conversation.repository?.id else { return }
        executions[id, default: 0] += 1
        await library.refresh()
    }

    /// "/Users/me/Projects/app" → "~/Projects/app".
    static func displayPath(_ path: String) -> String {
        path.replacing(/^\/Users\/[^\/]+/, with: "~")
    }
}

// MARK: - Floating window

/// Installs the assistant in its own window above the app's sheets, so it floats over every screen.
struct AssistantWindowInstaller: UIViewRepresentable {
    @Environment(Assistant.self) private var assistant
    @Environment(Library.self) private var library
    var enabled: Bool

    func makeUIView(context: Context) -> AssistantInstallerView {
        AssistantInstallerView(assistant: assistant, library: library)
    }

    func updateUIView(_ view: AssistantInstallerView, context: Context) { view.enabled = enabled }
}

final class AssistantInstallerView: UIView {
    private let assistant: Assistant
    private let library: Library
    private let hitArea = AssistantHitArea()
    private var overlay: AssistantWindow?
    private var host: AssistantHostingController?

    var enabled = false {
        didSet {
            overlay?.isHidden = !enabled
            if !enabled { assistant.dismiss() }
        }
    }

    init(assistant: Assistant, library: Library) {
        self.assistant = assistant
        self.library = library
        super.init(frame: .zero)
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard overlay == nil, let window, let scene = window.windowScene else { return }
        let overlay = AssistantWindow(windowScene: scene)
        overlay.assistant = assistant
        overlay.hitArea = hitArea
        // Above the app's own windows, below system alerts and the keyboard.
        overlay.windowLevel = .normal + 1
        let root = AssistantOverlay(hitArea: hitArea).environment(assistant).environment(library).tint(Brand.indigo)
        let host = AssistantHostingController(rootView: AnyView(root))
        host.mainWindow = window
        host.view.backgroundColor = .clear
        overlay.rootViewController = host
        overlay.isHidden = !enabled
        self.overlay = overlay
        self.host = host
        observe()
    }

    /// The panel's text field needs a key window; the status bar and rotation follow the main window.
    private func observe() {
        withObservationTracking {
            _ = assistant.isPresented
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, let overlay = self.overlay else { return }
                if self.assistant.isPresented { overlay.makeKey() } else if overlay.isKeyWindow { self.window?.makeKey() }
                self.host?.setNeedsStatusBarAppearanceUpdate()
                self.observe()
            }
        }
    }
}

/// Frame of the floating button in window coordinates, written by SwiftUI and read by hit testing.
final class AssistantHitArea {
    var button = CGRect.null
}

final class AssistantWindow: UIWindow {
    weak var assistant: Assistant?
    var hitArea: AssistantHitArea?

    /// Touches pass through to the app except on the floating button, or anywhere while the panel is open.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let open = assistant?.isPresented == true
        guard open || hitArea?.button.insetBy(dx: -6, dy: -6).contains(point) == true else { return nil }
        return super.hitTest(point, with: event)
    }
}

final class AssistantHostingController: UIHostingController<AnyView> {
    weak var mainWindow: UIWindow?

    private var top: UIViewController? {
        var controller = mainWindow?.rootViewController
        while let next = controller?.presentedViewController, !next.isBeingDismissed { controller = next }
        return controller
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { top?.preferredStatusBarStyle ?? .default }
    override var prefersStatusBarHidden: Bool { top?.prefersStatusBarHidden ?? false }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { top?.supportedInterfaceOrientations ?? .all }
}

// MARK: - Overlay

struct AssistantOverlay: View {
    @Environment(Assistant.self) private var assistant
    let hitArea: AssistantHitArea
    @AppStorage("assistantLeading") private var leading = false

    var body: some View {
        let waiting = assistant.conversation.waiting
        ZStack {
            if assistant.isPresented {
                Color.black.opacity(0.25)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { assistant.dismiss() }
                    .accessibilityHidden(true)
                    .transition(.opacity)
                if waiting {
                    EdgeGlow().transition(.opacity)
                }
                AssistantPanel()
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .transition(.scale(scale: 0.3, anchor: leading ? .bottomLeading : .bottomTrailing).combined(with: .opacity))
            } else {
                AssistantButton(hitArea: hitArea)
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.42, bounce: 0.2), value: assistant.isPresented)
        .animation(.easeInOut(duration: 0.3), value: waiting)
    }
}

// MARK: - Floating ball

/// Draggable like an assistive ball; snaps to the nearest side and remembers where it was left.
struct AssistantButton: View {
    @Environment(Assistant.self) private var assistant
    let hitArea: AssistantHitArea
    @AppStorage("assistantLeading") private var leading = false
    /// Distance from the bottom of the safe area to the button's center.
    @AppStorage("assistantBottom") private var bottom = 150.0
    @State private var drag = CGSize.zero
    @State private var dragging = false

    private let size = 56.0
    private let margin = 12.0

    var body: some View {
        GeometryReader { geo in
            let x = leading ? margin + size / 2 : geo.size.width - margin - size / 2
            let y = clamp(geo.size.height - bottom, in: geo.size.height)
            Button { assistant.present() } label: {
                AssistantOrb(spinning: assistant.conversation.waiting)
                    .frame(width: size, height: size)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glass(in: Circle(), interactive: true)
            .scaleEffect(dragging ? 1.08 : 1)
            .shadow(color: .black.opacity(dragging ? 0.25 : 0.12), radius: dragging ? 16 : 8, y: 4)
            .accessibilityLabel("AI 助手")
            .accessibilityHint(assistant.repository.map { "当前仓库 \($0.name)" } ?? "通用模式")
            .accessibilityIdentifier("AssistantButton")
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { hitArea.button = $0 }
            .onDisappear { hitArea.button = .null }
            .highPriorityGesture(
                DragGesture(minimumDistance: 8, coordinateSpace: .global)
                    .onChanged { value in
                        dragging = true
                        drag = value.translation
                    }
                    .onEnded { value in
                        let endX = x + value.predictedEndTranslation.width
                        let endY = clamp(y + value.translation.height, in: geo.size.height)
                        withAnimation(.spring(duration: 0.4, bounce: 0.25)) {
                            leading = endX < geo.size.width / 2
                            bottom = geo.size.height - endY
                            drag = .zero
                            dragging = false
                        }
                    }
            )
            .position(x: x + drag.width, y: y + drag.height)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: leading)
    }

    private func clamp(_ y: Double, in height: Double) -> Double {
        min(max(y, size / 2 + 8), max(size / 2 + 8, height - size / 2 - 8))
    }
}

/// A Siri-like orb: a color field behind a sparkle glyph that turns only while the AI works.
/// The turn is a rotation animation of a circle, so it costs no per-frame redraws.
struct AssistantOrb: View {
    var spinning = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle()
                .fill(AngularGradient(colors: AssistantPalette.colors, center: .center))
                .padding(9)
                .blur(radius: 5)
                .opacity(0.9)
                .rotationEffect(.degrees(spinning && !reduceMotion ? 360 : 0))
                .animation(spinning && !reduceMotion ? .linear(duration: 1.5).repeatForever(autoreverses: false) : .default,
                           value: spinning)
            Image(systemName: "sparkles")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.2), radius: 2)
                .symbolEffect(.pulse, isActive: spinning && !reduceMotion)
        }
    }
}

enum AssistantPalette {
    static let colors: [Color] = [
        Brand.indigo, Brand.violet, Color(red: 0.98, green: 0.30, blue: 0.55),
        Brand.coral, Brand.teal, Color(red: 0.25, green: 0.56, blue: 1.00), Brand.indigo,
    ]
}

// MARK: - Screen edge glow

/// Siri-style glow along the screen edge while the AI is thinking. The blurred rings are drawn once into
/// bitmaps; the animation only cross-fades two color phases, which is plain layer compositing.
struct EdgeGlow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shifted = false

    var body: some View {
        ZStack {
            GlowRing(angle: 0)
            GlowRing(angle: 180).opacity(shifted ? 1 : 0)
        }
        .opacity(0.85)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.2).repeatForever()) { shifted = true }
        }
    }
}

private struct GlowRing: View {
    let angle: Double

    var body: some View {
        let gradient = AngularGradient(colors: AssistantPalette.colors, center: .center, angle: .degrees(angle))
        let shape = RoundedRectangle(cornerRadius: 52, style: .continuous)
        ZStack {
            shape.stroke(gradient, lineWidth: 22).blur(radius: 18).opacity(0.7)
            shape.stroke(gradient, lineWidth: 10).blur(radius: 5)
            shape.stroke(gradient, lineWidth: 2.5)
        }
        .drawingGroup()
    }
}

// MARK: - Panel

struct AssistantPanel: View {
    @Environment(Assistant.self) private var assistant
    @FocusState private var typing: Bool
    @State private var dragDown = 0.0
    /// Plays the working-directory hint each time the panel opens.
    @State private var announce = false
    /// Height of the messages, so the list hugs short chats yet shrinks when the keyboard needs room.
    @State private var messagesHeight = 0.0

    private var conversation: AIConversation { assistant.conversation }

    private var suggestions: [String] {
        assistant.repository == nil
            ? ["哪些仓库有未提交的改动", "哪些仓库还没推送", "git rebase 和 merge 的区别", "怎么撤销上一次提交"]
            : ["现在有哪些改动", "帮我写好提交说明并提交", "最近一次提交做了什么", "推送到远程"]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if !conversation.entries.isEmpty || conversation.waiting { messages }
            if conversation.entries.isEmpty, !conversation.waiting { intro; suggestionRow }
            inputBar
        }
        .padding(18)
        .frame(maxWidth: 560)
        // Tinted so the screen behind the card does not show through the text and controls.
        .glass(in: RoundedRectangle(cornerRadius: 34, style: .continuous), tint: Color(.systemBackground).opacity(0.6))
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .offset(y: dragDown)
        .animation(.snappy(duration: 0.28), value: conversation.entries.isEmpty)
        .sensoryFeedback(trigger: conversation.entries.last?.id) { _, _ in
            switch conversation.entries.last?.role {
            case .assistant?, .result?: .success
            case .error?: .error
            default: nil
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { assistant.dismiss() }
        .onAppear {
            typing = !conversation.waiting
            announce = true
            Task {
                try? await Task.sleep(for: .seconds(1.6))
                withAnimation(.easeOut(duration: 0.6)) { announce = false }
            }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 10) {
            Capsule().fill(.secondary.opacity(0.4)).frame(width: 36, height: 5)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
            HStack(spacing: 10) {
                AssistantOrb(spinning: conversation.waiting)
                    .frame(width: 30, height: 30)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(conversation.waiting ? "正在思考…" : assistant.repository?.name ?? "通用助手")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .contentTransition(.opacity)
                        .animation(.snappy, value: conversation.waiting)
                    directoryChip
                }
                Spacer(minLength: 8)
                if !conversation.entries.isEmpty {
                    circleButton("新对话", systemImage: "square.and.pencil") {
                        withAnimation(.snappy) { conversation.reset() }
                    }
                    .disabled(conversation.waiting)
                    .transition(.scale.combined(with: .opacity))
                }
                circleButton("关闭", systemImage: "xmark") { assistant.dismiss() }
            }
        }
        .contentShape(Rectangle())
        // Drag the header down to close; the messages keep their own scrolling.
        .gesture(
            // Global space: the card moves with the finger, so local translations would feed back and jitter.
            DragGesture(minimumDistance: 8, coordinateSpace: .global)
                .onChanged { dragDown = max(0, $0.translation.height) }
                .onEnded { value in
                    if value.predictedEndTranslation.height > 140 { assistant.dismiss() }
                    withAnimation(.spring) { dragDown = 0 }
                }
        )
    }

    /// The working directory, highlighted for a moment each time the panel opens.
    private var directoryChip: some View {
        let path = assistant.repository.map { Assistant.displayPath($0.path) }
        return Label(path ?? "通用模式 · 未指定仓库", systemImage: path == nil ? "globe" : "folder.fill")
            .font(.caption.weight(announce ? .semibold : .regular))
            .foregroundStyle(announce ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
            .lineLimit(1)
            .truncationMode(.head)
            .padding(.horizontal, announce ? 8 : 0)
            .padding(.vertical, announce ? 3 : 0)
            .background(Brand.hero.opacity(announce ? 1 : 0), in: Capsule())
            .scaleEffect(announce ? 1.04 : 1, anchor: .leading)
            .animation(.spring(duration: 0.5, bounce: 0.35), value: announce)
            .accessibilityLabel(path.map { "当前工作目录 \($0)" } ?? "通用模式，未指定仓库")
    }

    private func circleButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: systemImage, action: action)
            .labelStyle(.iconOnly)
            .font(.subheadline.weight(.semibold))
            .frame(width: 34, height: 34)
            .glass(in: Circle(), interactive: true)
            .buttonStyle(.plain)
    }

    // MARK: Messages

    private var intro: some View {
        Text(assistant.repository == nil
             ? "没有选定仓库，可以问 Git 和编程问题，或查看 Mac 上所有仓库的概况。进入某个仓库后再打开，就能让 AI 帮你执行 Git 操作。"
             : "可以问这个仓库的状态、改动和提交。需要执行 Git 操作时，AI 会先列出步骤，你确认后才会执行。")
            .font(.callout)
            .foregroundStyle(.secondary)
            .transition(.opacity)
    }

    private var messages: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(conversation.entries) { entry in
                        row(entry)
                            .id(entry.id)
                            .transition(.asymmetric(
                                insertion: .scale(scale: 0.92, anchor: entry.role == .user ? .bottomTrailing : .bottomLeading)
                                    .combined(with: .opacity).combined(with: .offset(y: 12)),
                                removal: .opacity))
                    }
                    if conversation.waiting {
                        TypingDots().id("typing").transition(.scale(scale: 0.6, anchor: .leading).combined(with: .opacity))
                    }
                }
                .padding(.vertical, 2)
                .onGeometryChange(for: Double.self) { $0.size.height } action: { messagesHeight = $0 }
                .animation(.spring(duration: 0.4, bounce: 0.25), value: conversation.entries.count)
                .animation(.spring(duration: 0.3), value: conversation.waiting)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            // A ceiling, not a size: the panel's other rows and the keyboard win when space runs out.
            .frame(maxHeight: min(max(messagesHeight, 44), 440))
            .layoutPriority(-1)
            .onAppear { proxy.scrollTo(conversation.entries.last?.id, anchor: .bottom) }
            .onChange(of: conversation.entries.count) {
                withAnimation { proxy.scrollTo(conversation.entries.last?.id, anchor: .bottom) }
            }
            .onChange(of: conversation.waiting) {
                if conversation.waiting { withAnimation { proxy.scrollTo("typing", anchor: .bottom) } }
            }
        }
    }

    @ViewBuilder private func row(_ entry: AIConversation.Entry) -> some View {
        switch entry.role {
        case .user:
            HStack {
                Spacer(minLength: 48)
                bubble(entry.text, background: AnyShapeStyle(Brand.hero), foreground: .white)
            }
        case .assistant:
            VStack(alignment: .leading, spacing: 8) {
                if !entry.text.isEmpty {
                    bubble(entry.text, background: AnyShapeStyle(Color(.secondarySystemBackground)), foreground: .primary)
                }
                if let plan = entry.plan, !plan.steps.isEmpty { planCard(plan, entry: entry) }
            }
            .padding(.trailing, 32)
        case .result:
            VStack(alignment: .leading, spacing: 10) {
                Text(entry.text)
                    .font(.callout)
                    .textSelection(.enabled)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Brand.teal.opacity(0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                // Only on the latest result: the AI rechecks the repository and plans what is left.
                if entry.incomplete, entry.id == conversation.entries.last?.id, !conversation.waiting {
                    Button("让 AI 修正并继续", systemImage: "sparkles") {
                        submit("上面的计划没有全部完成。请先查看现在的状态，说明失败原因，再为还没完成的事提出新计划。")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Brand.indigo)
                    .accessibilityHint("AI 会重新给出计划，确认后才执行")
                }
            }
        case .error:
            Label(entry.text, systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(.orange)
        }
    }

    private func bubble(_ text: String, background: AnyShapeStyle, foreground: Color) -> some View {
        Text(text)
            .textSelection(.enabled)
            .foregroundStyle(foreground)
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .background(background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func planCard(_ plan: AIPlan, entry: AIConversation.Entry) -> some View {
        let known = plan.steps.allSatisfy { $0.title != nil }
        return VStack(alignment: .leading, spacing: 8) {
            Label("待确认的操作", systemImage: "list.bullet.clipboard").font(.subheadline.weight(.semibold))
            ForEach(Array(plan.steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(index + 1).").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    Text(step.title ?? "不支持的操作：\(step.action)")
                        .font(.callout)
                        .foregroundStyle(step.title == nil ? .red : .primary)
                        .textSelection(.enabled)
                }
            }
            if let summary = plan.summary, !summary.isEmpty {
                Text(summary).font(.caption).foregroundStyle(.secondary)
            }
            if !entry.planHandled {
                HStack {
                    Button("确认执行") { Task { await assistant.execute(entry.id) } }
                        .buttonStyle(.borderedProminent)
                        .disabled(conversation.waiting || !known || entry.revision == nil)
                        .accessibilityLabel("确认执行 \(plan.steps.count) 个操作")
                    Button("取消") { withAnimation(.snappy) { conversation.cancelPlan(entry.id) } }
                        .buttonStyle(.bordered)
                        .disabled(conversation.waiting)
                        .accessibilityLabel("取消这个操作计划")
                }
                .transition(.opacity)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Brand.indigo.opacity(0.35)))
    }

    // MARK: Input

    private var suggestionRow: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(suggestions, id: \.self) { text in
                    Button(text) { submit(text) }
                        .font(.subheadline)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .glass(in: Capsule(), interactive: true)
                        .buttonStyle(.plain)
                }
            }
        }
        .scrollIndicators(.hidden)
        // Scrolls under the card's padding to its edge and is clipped there, not past the card.
        .contentMargins(.horizontal, 18, for: .scrollContent)
        .contentMargins(.vertical, 2, for: .scrollContent)
        .padding(.horizontal, -18)
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }

    private var inputBar: some View {
        @Bindable var conversation = conversation
        let hasDraft = !conversation.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return HStack(alignment: .bottom, spacing: 10) {
            TextField(assistant.repository == nil ? "问点什么…" : "问问这个仓库，或说出想做的操作", text: $conversation.draft, axis: .vertical)
                .lineLimit(1...5)
                .focused($typing)
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
                .glass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .accessibilityIdentifier("AssistantInput")
            Button { submit(conversation.draft) } label: {
                Group {
                    if conversation.waiting {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "arrow.up").font(.title3.weight(.semibold))
                    }
                }
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(Brand.hero.opacity(hasDraft || conversation.waiting ? 1 : 0.4), in: Circle())
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!hasDraft || conversation.waiting)
            .scaleEffect(hasDraft ? 1 : 0.92)
            .animation(.spring(duration: 0.3, bounce: 0.4), value: hasDraft)
            .accessibilityLabel(conversation.waiting ? "正在处理" : "发送")
        }
    }

    private func submit(_ text: String) {
        let conversation = conversation
        Task { await conversation.send(text, connection: assistant.connection) }
    }
}

/// Three dots that bounce in turn while the Mac waits for DeepSeek.
private struct TypingDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3) { index in
                Circle()
                    .fill(AssistantPalette.colors[index * 2])
                    .frame(width: 8, height: 8)
                    .phaseAnimator([false, true]) { dot, up in
                        dot.offset(y: up && !reduceMotion ? -5 : 0).opacity(up ? 1 : 0.45)
                    } animation: { _ in .easeInOut(duration: 0.45).delay(Double(index) * 0.15) }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color(.secondarySystemBackground), in: Capsule())
        .accessibilityElement()
        .accessibilityLabel("AI 正在思考")
    }
}

// MARK: - Glass

extension View {
    /// Liquid Glass on iOS 26, a material on older systems.
    @ViewBuilder func glass(in shape: some Shape, tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(iOS 26, *) {
            glassEffect(interactive ? Glass.regular.tint(tint).interactive() : Glass.regular.tint(tint), in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
    }
}
