import SwiftUI
import WidgetKit
import AppIntents

@main
struct BranchPocketWidgets: WidgetBundle {
    var body: some Widget {
        OverviewWidget()
        FavoritesWidget()
        RepositoryWidget()
    }
}

// MARK: - Timeline

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
    var repositoryId: String? = nil
}

/// The data only changes when the app refreshes (it reloads the widgets then), so the
/// entries just keep "10 分钟前" honest: every 15 minutes for two hours, then hourly for a day.
func snapshotTimeline(_ make: (Date) -> SnapshotEntry) -> Timeline<SnapshotEntry> {
    let now = Date.now
    let offsets = stride(from: 0, through: 120, by: 15).map { $0 * 60 } + stride(from: 3, through: 24, by: 1).map { $0 * 3600 }
    return Timeline(entries: offsets.map { make(now.addingTimeInterval(TimeInterval($0))) }, policy: .atEnd)
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry { SnapshotEntry(date: .now, snapshot: .sample) }
    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(SnapshotEntry(date: .now, snapshot: context.isPreview ? WidgetSnapshot.load() ?? .sample : WidgetSnapshot.load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let snapshot = WidgetSnapshot.load()
        completion(snapshotTimeline { SnapshotEntry(date: $0, snapshot: snapshot) })
    }
}

// MARK: - Widgets

struct OverviewWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Overview", provider: SnapshotProvider()) { entry in
            OverviewView(entry: entry)
        }
        .configurationDisplayName("需要处理")
        .description("有未提交或未推送改动的仓库。")
        .supportedFamilies([.systemSmall, .systemLarge, .accessoryCircular, .accessoryInline])
    }
}

struct FavoritesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Favorites", provider: SnapshotProvider()) { entry in
            FavoritesView(entry: entry)
        }
        .configurationDisplayName("常用")
        .description("App 里「常用」分组的仓库状态。")
        .supportedFamilies([.systemMedium])
    }
}

struct RepositoryWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Repository", intent: SelectRepositoryIntent.self, provider: RepositoryProvider()) { entry in
            SingleRepositoryView(entry: entry)
        }
        .configurationDisplayName("单个仓库")
        .description("一个仓库的改动、待推送和待拉取。")
        .supportedFamilies([.systemSmall, .accessoryRectangular])
    }
}

// MARK: - Overview

struct OverviewView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let snapshot = entry.snapshot, snapshot.paired {
            content(snapshot)
        } else {
            NotReadyView(entry: entry)
        }
    }

    @ViewBuilder private func content(_ snapshot: WidgetSnapshot) -> some View {
        let attention = snapshot.attention
        switch family {
        case .accessoryInline:
            Label(attention.isEmpty ? "仓库都已提交" : "\(attention.count) 个仓库需要处理", systemImage: "arrow.triangle.branch")
                .widgetURL(WidgetSnapshot.attentionURL)
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: attention.isEmpty ? "checkmark" : "arrow.triangle.branch").font(.caption2.weight(.semibold))
                    Text("\(attention.count)").font(.title2.weight(.bold)).fontDesign(.rounded)
                    Text("待处理").font(.system(size: 9))
                }
            }
            .widgetURL(WidgetSnapshot.attentionURL)
            .containerBackground(.clear, for: .widget)
        case .systemLarge:
            LargeOverview(entry: entry, snapshot: snapshot)
        default:
            if attention.isEmpty { SmallClean(entry: entry, snapshot: snapshot) }
            else { SmallAttention(entry: entry, snapshot: snapshot, attention: attention) }
        }
    }
}

private struct SmallAttention: View {
    let entry: SnapshotEntry
    let snapshot: WidgetSnapshot
    let attention: [WidgetSnapshot.Item]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("需要处理", systemImage: "arrow.triangle.branch").font(.caption.weight(.semibold))
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(attention.count)").font(.system(size: 44, weight: .bold, design: .rounded))
                Text("个仓库").font(.footnote.weight(.medium))
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            VStack(spacing: 3) {
                ForEach(attention.prefix(2)) { item in
                    HStack {
                        Text(item.name).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(item.badges.first?.text ?? "").fontWeight(.semibold)
                    }
                }
            }
            .font(.caption)
            Spacer(minLength: 0)
            UpdatedFooter(entry: entry, snapshot: snapshot, onColor: true)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(WidgetSnapshot.attentionURL)
        .containerBackground(for: .widget) { AttentionBackground() }
    }
}

private struct SmallClean: View {
    let entry: SnapshotEntry
    let snapshot: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "checkmark")
                .font(.system(size: 22, weight: .heavy)).foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(Brand.teal.gradient, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .rotationEffect(.degrees(-6))
                .overlay(alignment: .topTrailing) { Decoration { Sparkle().fill(Brand.sun).frame(width: 12, height: 12).offset(x: 12, y: -6) } }
                .overlay(alignment: .bottomTrailing) { Decoration { Sparkle().fill(Brand.violet.opacity(0.6)).frame(width: 8, height: 8).offset(x: 14, y: 2) } }
            Text("全部已提交").font(.headline).fontDesign(.rounded)
            Text("\(snapshot.items.count) 个仓库都已推送").font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            UpdatedFooter(entry: entry, snapshot: snapshot)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(WidgetSnapshot.attentionURL)
        .containerBackground(for: .widget) { CardBackground() }
    }
}

private struct LargeOverview: View {
    let entry: SnapshotEntry
    let snapshot: WidgetSnapshot
    private let shown = 4

    var body: some View {
        let attention = snapshot.attention
        VStack(alignment: .leading, spacing: 12) {
            Header(title: "需要处理", entry: entry, snapshot: snapshot)
            HStack(spacing: 8) {
                StatTile(value: attention.count, label: "需要处理", icon: "exclamationmark.triangle.fill", color: Brand.coral)
                StatTile(value: snapshot.items.filter { $0.ahead > 0 }.count, label: "待推送", icon: "arrow.up", color: Brand.indigo)
                StatTile(value: snapshot.items.filter { $0.behind > 0 }.count, label: "待拉取", icon: "arrow.down", color: .orange)
            }
            if attention.isEmpty {
                Spacer()
                VStack(spacing: 4) {
                    Decoration { AllCleanIllustration() } fallback: {
                        Image(systemName: "checkmark.circle.fill").font(.largeTitle)
                    }
                    Text("全部已提交、已推送").font(.headline).fontDesign(.rounded)
                    Text("\(snapshot.items.count) 个仓库").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                Spacer()
            } else {
                VStack(spacing: 10) {
                    ForEach(attention.prefix(shown)) { item in
                        Link(destination: WidgetSnapshot.url(for: item)) { ItemRow(item: item, detail: item.branch ?? "") }
                    }
                }
                Spacer(minLength: 0)
                Text(attention.count > shown ? "还有 \(attention.count - shown) 个需要处理"
                                             : "其余 \(snapshot.items.count - attention.count) 个仓库已同步")
                    .font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            }
        }
        .widgetURL(WidgetSnapshot.attentionURL)
        .containerBackground(for: .widget) { CardBackground() }
    }
}

private struct StatTile: View {
    let value: Int
    let label: String
    let icon: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(value)").font(.title3.weight(.bold)).fontDesign(.rounded).foregroundStyle(color)
                    .lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 2)
                Image(systemName: icon).font(.caption2.weight(.bold)).foregroundStyle(color.opacity(0.75))
                    .accessibilityHidden(true)
            }
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - Favorites

struct FavoritesView: View {
    let entry: SnapshotEntry

    var body: some View {
        if let snapshot = entry.snapshot, snapshot.paired {
            let favorites = snapshot.favoriteItems
            VStack(alignment: .leading, spacing: 7) {
                Header(title: "常用", entry: entry, snapshot: snapshot)
                if favorites.isEmpty {
                    HStack(spacing: 4) {
                        Decoration {
                            EmptyBoxIllustration(symbol: "star", color: Brand.sun).scaleEffect(0.6).frame(width: 72, height: 66)
                        }
                        Text("在 App 里长按仓库，选择“加入常用”。").font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ForEach(favorites.prefix(3)) { item in
                        Link(destination: WidgetSnapshot.url(for: item)) { ItemRow(item: item, detail: item.lastCommitSubject ?? item.branch ?? "") }
                    }
                    Spacer(minLength: 0)
                }
            }
            .widgetURL(WidgetSnapshot.favoritesURL)
            .containerBackground(for: .widget) { CardBackground() }
        } else {
            NotReadyView(entry: entry)
        }
    }
}

// MARK: - Single repository

struct SingleRepositoryView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let snapshot = entry.snapshot, snapshot.paired {
            if let item = snapshot.items.first(where: { $0.id == entry.repositoryId }) {
                if family == .accessoryRectangular { rectangular(item) } else { small(item, snapshot) }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "questionmark.folder").font(.title2).foregroundStyle(Brand.violet)
                    Text(entry.repositoryId == nil ? "长按选择仓库" : "找不到这个仓库，长按重新选择")
                        .font(.caption).multilineTextAlignment(.center).foregroundStyle(.secondary)
                }
                .containerBackground(for: .widget) { CardBackground() }
            }
        } else {
            NotReadyView(entry: entry)
        }
    }

    private func small(_ item: WidgetSnapshot.Item, _ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                RepositoryAvatar(name: item.name, size: 30)
                Text(item.name).font(.subheadline.weight(.bold)).lineLimit(1)
            }
            if let branch = item.branch {
                Label(branch, systemImage: "arrow.triangle.branch").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            HStack(alignment: .bottom) {
                Number(value: "\(item.changes)", label: "改动", color: item.changes > 0 ? Brand.coral : .secondary)
                Number(value: "↑\(item.ahead)", label: "待推送", color: item.ahead > 0 ? Brand.indigo : .secondary)
                Number(value: "↓\(item.behind)", label: "待拉取", color: item.behind > 0 ? .orange : .secondary)
            }
            UpdatedFooter(entry: entry, snapshot: snapshot)
        }
        .widgetURL(WidgetSnapshot.url(for: item))
        .containerBackground(for: .widget) { CardBackground() }
    }

    private func rectangular(_ item: WidgetSnapshot.Item) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(item.name).font(.headline).lineLimit(1)
            Text(item.badges.isEmpty ? "已同步" : item.badges.map(\.text).joined(separator: " · ")).font(.caption).lineLimit(1)
            if let branch = item.branch { Text(branch).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(WidgetSnapshot.url(for: item))
        .containerBackground(.clear, for: .widget)
    }
}

private struct Number: View {
    let value: String
    let label: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.title3.weight(.bold)).fontDesign(.rounded).foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Shared pieces

private struct Header: View {
    let title: String
    let entry: SnapshotEntry
    let snapshot: WidgetSnapshot

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "arrow.triangle.branch")
                .font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(Brand.hero, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .widgetAccentable()
                .accessibilityHidden(true)
            Text(title).font(.subheadline.weight(.bold)).fontDesign(.rounded).lineLimit(1)
            Spacer()
            UpdatedFooter(entry: entry, snapshot: snapshot, showName: false)
        }
    }
}

struct ItemRow: View {
    let item: WidgetSnapshot.Item
    let detail: String

    var body: some View {
        HStack(spacing: 10) {
            RepositoryAvatar(name: item.name, size: 28)
            VStack(alignment: .leading, spacing: 0) {
                Text(item.name).font(.footnote.weight(.semibold)).lineLimit(1)
                if !detail.isEmpty { Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
            }
            Spacer(minLength: 6)
            if item.badges.isEmpty {
                Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(Brand.teal)
                    .accessibilityLabel("已同步")
            } else {
                HStack(spacing: 4) {
                    ForEach(item.badges.prefix(2), id: \.text) { Badge(text: $0.text, color: $0.color) }
                }
                .fixedSize()
            }
        }
        .foregroundStyle(.primary)
    }
}

/// White card with a faint brand circle, echoing the app's illustrations.
private struct CardBackground: View {
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Rectangle().fill(.background)
            Circle().fill(Brand.indigo.opacity(0.06)).frame(width: 190, height: 190).offset(x: 70, y: 70)
        }
    }
}

/// The home screen hero in miniature: indigo card, faint branch graph, one warm sparkle.
private struct AttentionBackground: View {
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Rectangle().fill(Brand.indigo.gradient)
            ZStack {
                BranchGraph().stroke(.white.opacity(0.18), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .frame(width: 46, height: 30)
                ForEach(Array([CGPoint(x: -23, y: -15), CGPoint(x: 23, y: -15), CGPoint(x: 0, y: 15)].enumerated()), id: \.offset) { item in
                    Circle().fill(.white.opacity(item.offset == 1 ? 0 : 0.22)).frame(width: 10, height: 10)
                        .offset(x: item.element.x, y: item.element.y)
                }
                Circle().fill(Brand.sun).frame(width: 10, height: 10).offset(x: 23, y: -15)
                Sparkle().fill(.white.opacity(0.5)).frame(width: 10, height: 10).offset(x: -40, y: 20)
            }
            .padding(.top, 26).padding(.trailing, 22)
        }
    }
}

/// Colour illustrations only in full colour; tinted and clear home screens get the plain fallback.
private struct Decoration<Content: View, Fallback: View>: View {
    @Environment(\.widgetRenderingMode) private var mode
    @ViewBuilder let content: Content
    @ViewBuilder let fallback: Fallback

    var body: some View {
        if mode == .fullColor { content } else { fallback }
    }
}

extension Decoration where Fallback == EmptyView {
    init(@ViewBuilder content: () -> Content) { self.init(content: content, fallback: { EmptyView() }) }
}

private struct Badge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold)).monospacedDigit()
            .foregroundStyle(color)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.13), in: Capsule())
    }
}

/// "MacBook · 10 分钟前"; turns into a warning once the copy is old enough to mislead.
private struct UpdatedFooter: View {
    let entry: SnapshotEntry
    let snapshot: WidgetSnapshot
    var onColor = false
    var showName = true

    var body: some View {
        let age = entry.date.timeIntervalSince(snapshot.date)
        let stale = age > 6 * 3600
        // Older than a month also covers snapshots saved before the app recorded a date.
        let ago = age < 60 ? "刚刚" : age > 30 * 86_400 ? "数据较旧"
            : Self.formatter.localizedString(for: snapshot.date, relativeTo: entry.date)
        Text(stale ? "\(ago) · 打开 App 更新" : showName ? "\(snapshot.macName) · \(ago)" : ago)
            .font(.caption2)
            .lineLimit(1)
            .foregroundStyle(onColor ? AnyShapeStyle(.white.opacity(0.85)) : stale ? AnyShapeStyle(Brand.coral) : AnyShapeStyle(.secondary))
    }

    private static let formatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter
    }()
}

/// Never opened the app, or the Mac removed this phone.
private struct NotReadyView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let title = entry.snapshot == nil ? "打开 BranchPocket" : "未连接 Mac"
        let detail = entry.snapshot == nil ? "同步一次仓库后显示在这里" : "打开 BranchPocket 输入配对码"
        Group {
            switch family {
            case .accessoryInline: Label(title, systemImage: "laptopcomputer")
            case .accessoryCircular:
                ZStack { AccessoryWidgetBackground(); Image(systemName: "laptopcomputer").font(.title3) }
            case .accessoryRectangular:
                VStack(alignment: .leading) { Text(title).font(.headline); Text(detail).font(.caption) }
                    .frame(maxWidth: .infinity, alignment: .leading)
            default:
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "laptopcomputer").font(.title2).foregroundStyle(Brand.indigo)
                    Text(title).font(.subheadline.weight(.bold))
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .containerBackground(for: .widget) { CardBackground() }
    }
}

extension WidgetSnapshot.Item {
    /// Most urgent first; widgets show the first one or two.
    var badges: [(text: String, color: Color)] {
        var result: [(text: String, color: Color)] = []
        if !available { result.append(("不可用", .gray)) }
        if changes > 0 { result.append(("\(changes) 改动", Brand.coral)) }
        if ahead > 0 { result.append(("↑\(ahead)", Brand.indigo)) }
        if behind > 0 { result.append(("↓\(behind)", .orange)) }
        if !hasRemote { result.append(("无远程", .gray)) }
        return result
    }
}

extension WidgetSnapshot {
    /// Gallery preview before the app has written anything.
    static let sample = WidgetSnapshot(date: .now, macName: "Mac", paired: true, items: [
        Item(id: "a", name: "BranchPocket", branch: "main", changes: 6, ahead: 2, behind: 0, lastCommitDate: .now,
             lastCommitSubject: "feat: widgets", available: true, hasRemote: true, needsAttention: true),
        Item(id: "b", name: "api", branch: "main", changes: 3, ahead: 0, behind: 0, lastCommitDate: .now,
             lastCommitSubject: "fix: retry", available: true, hasRemote: true, needsAttention: true),
        Item(id: "c", name: "home", branch: "main", changes: 0, ahead: 0, behind: 1, lastCommitDate: .now,
             lastCommitSubject: "chore: deps", available: true, hasRemote: true, needsAttention: false),
    ], favorites: ["a", "b", "c"])
}
