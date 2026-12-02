import SwiftUI

/// Authentic MacBook Dynamic Island / Notch silhouette with concave top ears
/// that blend seamlessly into the top display bezel.
struct NotchShape: Shape {
    var topCornerRadius: CGFloat
    var bottomCornerRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topCornerRadius, bottomCornerRadius) }
        set {
            topCornerRadius = newValue.first
            bottomCornerRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let t = min(topCornerRadius, rect.width / 6, rect.height / 2)
        let b = min(bottomCornerRadius, (rect.width - 2 * t) / 2, rect.height / 2)

        // Start at top-left outer flare
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))

        // Concave curve curving down into the left vertical wall
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + t, y: rect.minY + t),
            control: CGPoint(x: rect.minX + t, y: rect.minY)
        )

        // Left wall down to bottom-left corner
        path.addLine(to: CGPoint(x: rect.minX + t, y: rect.maxY - b))

        // Rounded bottom-left corner
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + t + b, y: rect.maxY),
            control: CGPoint(x: rect.minX + t, y: rect.maxY)
        )

        // Bottom edge
        path.addLine(to: CGPoint(x: rect.maxX - t - b, y: rect.maxY))

        // Rounded bottom-right corner
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - t, y: rect.maxY - b),
            control: CGPoint(x: rect.maxX - t, y: rect.maxY)
        )

        // Right wall up to top-right concave flare
        path.addLine(to: CGPoint(x: rect.maxX - t, y: rect.minY + t))

        // Concave curve flaring out to top-right
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.maxX - t, y: rect.minY)
        )

        path.closeSubpath()
        return path
    }
}

/// Chunky retro 5-box pixel bar (each box = 20%) for Hunger / Happiness / Energy / Cleanliness.
struct PixelStatBar: View {
    let iconKey: String
    let iconRows: [String]
    let value: Double          // 0...100
    let fillColor: Color
    var segments: Int = 5
    var lowThreshold: Double = 20.0

    var body: some View {
        let clamped = max(0, min(100, value))
        let isLow = clamped <= lowThreshold
        let filledCount = clamped <= 0 ? 0 : min(segments, Int(ceil(clamped / (100.0 / Double(segments)))))
        let activeColor = isLow ? Color(red: 1.0, green: 0.36, blue: 0.36) : fillColor

        HStack(spacing: 4) {
            PixelSpriteView(key: iconKey, rows: iconRows, pixelSize: 1.4)
                .frame(width: 11, height: 11)

            HStack(spacing: 2) {
                ForEach(0..<segments, id: \.self) { idx in
                    Rectangle()
                        .fill(idx < filledCount ? activeColor : Color.white.opacity(0.14))
                        .frame(width: 7, height: 7)
                }
            }
            .padding(2)
            .background(Color.white.opacity(0.06))
            .overlay(
                Rectangle()
                    .stroke(isLow ? Color(red: 1.0, green: 0.36, blue: 0.36).opacity(0.75) : Color.white.opacity(0.18), lineWidth: 1)
            )
        }
    }
}

/// Tactile pixel-styled action button for the expanded Dynamic Island.
struct PixelActionButton: View {
    let title: String
    let iconKey: String
    let iconRows: [String]
    let accent: Color
    var badge: Int = 0
    var dimmed: Bool = false
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                PixelSpriteView(key: iconKey, rows: iconRows, pixelSize: 1.4)
                    .frame(width: 11, height: 11)
                    .opacity(dimmed ? 0.5 : 1.0)
                Text(title)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(dimmed ? .white.opacity(0.55) : .white)
                    .lineLimit(1)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isHovering && !dimmed ? accent.opacity(0.32) : Color.white.opacity(dimmed ? 0.05 : 0.10))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(isHovering && !dimmed ? accent.opacity(0.85) : Color.white.opacity(dimmed ? 0.09 : 0.16), lineWidth: 1)
            )
            .overlay(alignment: .topTrailing) {
                if badge > 0 {
                    Text("\(badge)")
                        .font(.system(size: 8, weight: .heavy, design: .monospaced))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.yellow))
                        .offset(x: 4, y: -5)
                }
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovering = hovering
            }
        }
    }
}
