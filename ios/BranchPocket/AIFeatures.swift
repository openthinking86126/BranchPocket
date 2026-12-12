import SwiftUI

// MARK: - Contract types (Mac runs the AI; see /ai/* endpoints)

/// One operations payload without `revision`. Synthesized Codable skips nil keys.
struct AIStep: Codable, Hashable {
    var action: String
    var path: String?
    var message: String?
    var branch: String?
    var start: String?
    var checkout: Bool?
    var newName: String?
    var remote: String?
    var remoteName: String?
    var setUpstream: Bool?
    var remoteBranch: String?
    var createLocal: Bool?

    /// Rendered from action + params only, never from model prose, so the user sees exactly what runs.
    var title: String? {
        let b = branch ?? "?"
        switch action {
        case "stage": return "暂存 \(path ?? "?")"
        case "unstage": return "取消暂存 \(path ?? "?")"
        case "commit": return "提交：\(message ?? "")"
        case "fetch": return "获取远程更新"
        case "pull": return "拉取"
        case "push": return "推送"
        case "createBranch":
            let from = start.map { $0 == "HEAD" ? "" : "（基于 \($0)）" } ?? ""
            return "新建分支 \(b)\(from)\(checkout == true ? "（并切换）" : "")"
        case "switchBranch": return "切换到分支 \(b)"
        case "deleteBranch": return "删除分支 \(b)"
        case "renameBranch": return "重命名分支 \(b) → \(newName ?? "?")"
        case "pushBranch":
            return "推送分支 \(b) 到 \(remote ?? "origin")/\(remoteName ?? b)\(setUpstream == true ? "（设为上游）" : "")"
        case "trackBranch":
            let local = createLocal == true ? "（建本地分支 \(b)\(checkout == true ? "并切换" : "")）" : ""
            return "跟踪远程分支 \(remoteBranch ?? "?")\(local)"
        default: return nil
        }
    }
}

struct AIPlan: Decodable, Hashable {
    let summary: String?
    let steps: [AIStep]
}

struct AIMessage: Codable { let role: String; let content: String }
struct AIChatRequest: Encodable { let messages: [AIMessage] }
struct AIChatResponse: Decodable { let reply: String?; let plan: AIPlan?; let revision: String? }
struct AIExecuteRequest: Encodable { let revision: String; let steps: [AIStep] }
struct AIStepResult: Decodable { let action: String; let ok: Bool; let message: String }
struct AIExecuteResponse: Decodable { let results: [AIStepResult] }
struct AICommitMessage: Decodable { let message: String }
struct AIExplainRequest: Encodable {
    var commit: String?
    var path: String?
    var oldPath: String?
    var staged: Bool?
}
private struct AIExplainResponse: Decodable { let text: String }

enum AI {
    /// DeepSeek plus the Mac's read-only tool loop can take a while.
    static let timeout: TimeInterval = 150
    /// A confirmed plan may run several structured Git operations on the Mac.
    static let executeTimeout: TimeInterval = 30 * 60
}

// MARK: - Explain

struct AIExplainSheet: View {
    let connection: Connection
    let repositoryID: String
    let request: AIExplainRequest
    @Environment(\.dismiss) private var dismiss
    @State private var text: String?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                Group {
                    if let text {
                        Text(text).textSelection(.enabled)
                    } else if let error {
                        Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    } else {
                        ProgressView("AI 正在阅读改动…").frame(maxWidth: .infinity).padding(.top, 40)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle("AI 解释")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
                if error != nil {
                    ToolbarItem(placement: .cancellationAction) { Button("重试") { Task { await explain() } } }
                }
            }
            .task { if text == nil { await explain() } }
        }
        .presentationDetents([.medium, .large])
    }

    private func explain() async {
        error = nil
        do {
            let response: AIExplainResponse = try await connection.client()
                .post("v1/repositories/\(repositoryID)/ai/explain", request, timeout: AI.timeout)
            text = response.text
        } catch is CancellationError {
        } catch { self.error = error.localizedDescription }
    }
}

// MARK: - Working tree overview

struct AIOverview: Decodable, Equatable {
    struct Suggestion: Decodable, Hashable { let title: String; let prompt: String }
    let headline: String
    let points: [String]
    let risks: [String]
    let suggestions: [Suggestion]
}

private struct AIOverviewRequest: Encodable { var refresh = false }

/// Opt-in summary of tracked changes. The Mac caches by content, so revisits and
/// stage/unstage (which don't change the content) come back instantly.
struct AIOverviewCard: View {
    let connection: Connection
    let repositoryID: String
    /// Clear stale results when the working tree changes.
    let revision: String?
    /// Hands a suggested next step to the repository assistant.
    let ask: (String) -> Void
    @State private var overview: AIOverview?
    @State private var error: String?
    @State private var loading = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles").foregroundStyle(Brand.hero)
                Text("AI 概览").font(.subheadline.weight(.semibold))
                Spacer()
                if loading {
                    ProgressView().controlSize(.small)
                } else {
                    Button(overview == nil ? "分析已跟踪改动" : "重新分析") { Task { await load(refresh: overview != nil) } }
                        .buttonStyle(.borderless)
                }
            }
            if let overview {
                Text(overview.headline).font(.headline)
                ForEach(overview.points, id: \.self) { point in
                    Label(point, systemImage: "circle.fill")
                        .labelStyle(BulletLabelStyle(color: Brand.indigo, iconSize: 6))
                }
                ForEach(overview.risks, id: \.self) { risk in
                    Label(risk, systemImage: "exclamationmark.triangle.fill")
                        .labelStyle(BulletLabelStyle(color: .orange, iconSize: 12))
                }
                ForEach(overview.suggestions, id: \.self) { suggestion in
                    Button { ask(suggestion.prompt) } label: {
                        HStack {
                            Text(suggestion.title).font(.subheadline.weight(.medium))
                            Spacer()
                            Image(systemName: "arrow.up.right").font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(Brand.indigo.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Brand.indigo)
                    .accessibilityHint("交给 AI 助手生成计划，确认后才执行")
                }
            } else if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange)
            } else {
                Text(loading ? "请在 Mac 上检查并确认发送内容…" : "使用 DeepSeek，发送前需在 Mac 上确认。").font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier("ai-overview")
    }

    @MainActor private func load(refresh: Bool) async {
        loading = true
        defer { loading = false }
        do {
            let loaded: AIOverview = try await connection.client().post(
                "v1/repositories/\(repositoryID)/ai/overview", AIOverviewRequest(refresh: refresh), timeout: AI.timeout)
            overview = loaded
            error = nil
        } catch is CancellationError {
        } catch let failure as URLError where failure.code == .cancelled {
        } catch {
            let text = error.localizedDescription
            // Keep the last overview on a failed refresh; only show the error when there is nothing else.
            if overview == nil { self.error = text == "Not found" ? "更新 Mac 版 BranchPocket 后可使用 AI 概览" : text }
        }
    }
}

private struct BulletLabelStyle: LabelStyle {
    let color: Color
    let iconSize: CGFloat
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            configuration.icon.font(.system(size: iconSize)).foregroundStyle(color)
            configuration.title.font(.subheadline)
        }
    }
}
