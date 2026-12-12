import SwiftUI

/// Brand colours, surfaces and the vector illustrations used across the app.
enum Brand {
    static let indigo = Color(red: 0.38, green: 0.36, blue: 0.93)
    static let violet = Color(red: 0.60, green: 0.40, blue: 0.96)
    static let teal = Color(red: 0.16, green: 0.72, blue: 0.66)
    static let coral = Color(red: 1.00, green: 0.48, blue: 0.40)
    static let sun = Color(red: 1.00, green: 0.78, blue: 0.30)

    static let hero = LinearGradient(colors: [indigo, violet], startPoint: .topLeading, endPoint: .bottomTrailing)

    /// Stable, pleasant colour for a repository avatar.
    static func color(for name: String) -> Color {
        let palette: [Color] = [indigo, teal, coral, violet, .orange, .pink, .green, .blue, .cyan, .purple]
        // FNV-1a: spreads similar names (e.g. "atlas-home", "atlas-api") across the palette.
        let hash = name.lowercased().utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
        return palette[Int(hash % UInt32(palette.count))]
    }
}

struct Card: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: .black.opacity(0.04), radius: 8, y: 3)
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View { modifier(Card(padding: padding)) }
}

struct SectionTitle: View {
    let title: String
    var detail: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title3.weight(.bold)).fontDesign(.rounded)
            Spacer()
            if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 4)
    }
}

/// Coloured rounded square with the repository's initial.
struct RepositoryAvatar: View {
    let name: String
    var size: CGFloat = 40

    var body: some View {
        let color = Brand.color(for: name)
        Text(String(name.first.map { String($0) } ?? "#").uppercased())
            .font(.system(size: size * 0.45, weight: .bold, design: .rounded))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct Pill: View {
    let text: String
    var icon: String? = nil
    var color: Color = .secondary

    var body: some View {
        HStack(spacing: 3) {
            if let icon { Image(systemName: icon) }
            Text(text).lineLimit(1)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(color)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(color.opacity(0.13), in: Capsule())
    }
}

// MARK: - Illustrations

/// Laptop and phone linked by a little commit graph: "your computer, in your pocket".
struct HeroIllustration: View {
    var body: some View {
        ZStack {
            Circle().fill(.white.opacity(0.12)).frame(width: 120).offset(x: 6, y: 4)
            // Laptop
            VStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(.white.opacity(0.95))
                    .frame(width: 84, height: 56)
                    .overlay {
                        VStack(alignment: .leading, spacing: 5) {
                            codeLine(28, Brand.teal)
                            codeLine(44, Brand.indigo.opacity(0.6))
                            codeLine(34, Brand.coral)
                            codeLine(20, Brand.indigo.opacity(0.35))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 10)
                    }
                Capsule().fill(.white.opacity(0.8)).frame(width: 100, height: 6)
            }
            .offset(x: -12, y: 4)
            // Phone
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(.white)
                .frame(width: 30, height: 52)
                .overlay {
                    VStack(spacing: 4) {
                        Circle().fill(Brand.teal).frame(width: 8)
                        RoundedRectangle(cornerRadius: 2).fill(Brand.indigo.opacity(0.3)).frame(width: 16, height: 4)
                        RoundedRectangle(cornerRadius: 2).fill(Brand.coral.opacity(0.6)).frame(width: 12, height: 4)
                    }
                }
                .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                .rotationEffect(.degrees(8))
                .offset(x: 40, y: 16)
            // Branch graph
            BranchGraph().stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .frame(width: 46, height: 30).offset(x: 30, y: -36)
            ForEach(Array([CGPoint(x: 7, y: -51), CGPoint(x: 53, y: -51), CGPoint(x: 30, y: -21)].enumerated()), id: \.offset) { item in
                Circle().fill(item.offset == 1 ? Brand.sun : .white).frame(width: 9)
                    .offset(x: item.element.x, y: item.element.y)
            }
            Sparkle().fill(Brand.sun).frame(width: 12, height: 12).offset(x: -52, y: -34)
            Sparkle().fill(.white.opacity(0.8)).frame(width: 8, height: 8).offset(x: 60, y: -8)
        }
        .frame(width: 130, height: 110)
        .accessibilityHidden(true)
    }

    private func codeLine(_ width: CGFloat, _ color: Color) -> some View {
        Capsule().fill(color).frame(width: width, height: 4)
    }
}

/// Everything committed and pushed: a tidy box with a check and sparkles.
struct AllCleanIllustration: View {
    var body: some View {
        ZStack {
            Circle().fill(Brand.teal.opacity(0.12)).frame(width: 96)
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Brand.teal.gradient)
                .frame(width: 54, height: 54)
                .rotationEffect(.degrees(-6))
                .overlay { Image(systemName: "checkmark").font(.system(size: 26, weight: .heavy)).foregroundStyle(.white) }
            Sparkle().fill(Brand.sun).frame(width: 16, height: 16).offset(x: 38, y: -30)
            Sparkle().fill(Brand.violet.opacity(0.7)).frame(width: 10, height: 10).offset(x: -40, y: -18)
            Sparkle().fill(Brand.coral.opacity(0.7)).frame(width: 8, height: 8).offset(x: 34, y: 34)
        }
        .frame(width: 110, height: 100)
        .accessibilityHidden(true)
    }
}

/// Connect a computer: laptop, phone and a dashed link between them.
struct ConnectIllustration: View {
    var body: some View {
        ZStack {
            Circle().fill(Brand.indigo.opacity(0.10)).frame(width: 170)
            Path { path in
                path.move(to: CGPoint(x: 62, y: 92))
                path.addQuadCurve(to: CGPoint(x: 136, y: 84), control: CGPoint(x: 100, y: 40))
            }
            .stroke(Brand.indigo.opacity(0.5), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [2, 7]))
            Image(systemName: "laptopcomputer").font(.system(size: 58, weight: .light))
                .foregroundStyle(Brand.indigo).offset(x: -36, y: 18)
            Image(systemName: "iphone").font(.system(size: 42, weight: .light))
                .foregroundStyle(Brand.teal).offset(x: 50, y: 12)
            Sparkle().fill(Brand.sun).frame(width: 16, height: 16).offset(x: 6, y: -44)
        }
        .frame(width: 200, height: 170)
        .accessibilityHidden(true)
    }
}

/// Empty folder with a question mark: nothing found / nothing here yet.
struct EmptyBoxIllustration: View {
    var symbol = "tray"
    var color = Brand.violet

    var body: some View {
        ZStack {
            Circle().fill(color.opacity(0.10)).frame(width: 110)
            Image(systemName: symbol).font(.system(size: 46, weight: .light)).foregroundStyle(color)
            Sparkle().fill(Brand.sun).frame(width: 12, height: 12).offset(x: 40, y: -34)
        }
        .frame(width: 120, height: 110)
        .accessibilityHidden(true)
    }
}

struct BranchGraph: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.maxY), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        return path
    }
}

/// Four-pointed star.
struct Sparkle: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        let k = r * 0.28
        var path = Path()
        path.move(to: CGPoint(x: c.x, y: c.y - r))
        path.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y), control: CGPoint(x: c.x + k, y: c.y - k))
        path.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r), control: CGPoint(x: c.x + k, y: c.y + k))
        path.addQuadCurve(to: CGPoint(x: c.x - r, y: c.y), control: CGPoint(x: c.x - k, y: c.y + k))
        path.addQuadCurve(to: CGPoint(x: c.x, y: c.y - r), control: CGPoint(x: c.x - k, y: c.y - k))
        return path
    }
}

#Preview("Illustrations") {
    VStack(spacing: 24) {
        HeroIllustration().padding().background(Brand.hero, in: RoundedRectangle(cornerRadius: 24))
        AllCleanIllustration()
        ConnectIllustration()
        EmptyBoxIllustration()
    }
}
