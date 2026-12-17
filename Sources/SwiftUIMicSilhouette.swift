import AppKit
import SwiftUI

/// Circular Insta360 Mic Pro TX hardware silhouette with live 240×208 E-Ink preview window.
struct MicHardwareSilhouetteView: View {
    let preview: NSImage?
    let connected: Bool
    let recording: Bool
    var size: CGFloat = 148
    var isBlankArtwork: Bool = false
    var ringAccent: Color? = nil
    var pulsing: Bool = false

    @State private var pulseActive = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var effectiveRingColor: Color {
        if let ringAccent { return ringAccent }
        if recording { return Color.red.opacity(0.88) }
        if connected { return Color.green.opacity(0.72) }
        return Color.secondary.opacity(0.28)
    }

    var body: some View {
        ZStack {
            // Subtle outer status aura when streaming or recording
            if pulsing && !reduceMotion {
                Circle()
                    .stroke(effectiveRingColor.opacity(pulseActive ? 0.08 : 0.42), lineWidth: max(2, size * 0.025))
                    .scaleEffect(pulseActive ? 1.07 : 1.0)
                    .animation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true), value: pulseActive)
            }

            // Outer anodized metallic housing bezel
            Circle()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(white: 0.46),
                            Color(white: 0.22),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .shadow(color: Color.black.opacity(0.24), radius: size * 0.06, x: 0, y: size * 0.03)

            // Live status ring
            Circle()
                .strokeBorder(effectiveRingColor, lineWidth: max(2, size * 0.02))
                .padding(size * 0.012)

            // Inner dark bezel
            Circle()
                .fill(Color(white: 0.10))
                .padding(size * 0.06)

            // Active circular screen + bottom physical button legend band
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.84), Color(white: 0.72)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                if let preview, !isBlankArtwork {
                    // Visible E-Ink area is top 208 px of the 240×240 canvas (bottom 32 px sit under hardware mask).
                    Image(nsImage: preview)
                        .resizable()
                        .interpolation(.none)
                        .aspectRatio(contentMode: .fill)
                        .frame(width: size * 0.82, height: size * 0.82)
                } else {
                    // Tactile matte E-Ink paper dial when device has a blank/solid wallpaper
                    VStack(spacing: max(2, size * 0.025)) {
                        Image(systemName: "waveform.and.mic")
                            .font(.system(size: size * 0.19, weight: .semibold))
                            .foregroundStyle(Color(white: 0.22))
                        if size >= 72 {
                            Text("E-Ink Ready")
                                .font(.system(size: max(9, size * 0.075), weight: .semibold, design: .rounded))
                                .foregroundStyle(Color(white: 0.30))
                        }
                    }
                    .offset(y: -size * 0.08)
                }

                // Bottom curved physical icon mask (Power & Record marks)
                Canvas { context, canvasSize in
                    let w = canvasSize.width
                    let h = canvasSize.height
                    let bandTop = h * 0.72
                    var band = Path()
                    band.move(to: CGPoint(x: 0, y: bandTop))
                    band.addQuadCurve(to: CGPoint(x: w, y: bandTop), control: CGPoint(x: w * 0.5, y: bandTop + h * 0.06))
                    band.addLine(to: CGPoint(x: w, y: h))
                    band.addLine(to: CGPoint(x: 0, y: h))
                    band.closeSubpath()
                    context.fill(band, with: .color(Color(white: 0.07)))

                    let iconY = h * 0.855
                    let r = w * 0.042
                    let strokeStyle = StrokeStyle(lineWidth: max(1.2, w * 0.012), lineCap: .round)
                    let iconColor = Color(white: 0.62)

                    // Power icon (left)
                    let pCenter = CGPoint(x: w * 0.34, y: iconY)
                    var powerArc = Path()
                    powerArc.addArc(center: pCenter, radius: r, startAngle: .degrees(-55), endAngle: .degrees(235), clockwise: false)
                    context.stroke(powerArc, with: .color(iconColor), style: strokeStyle)
                    var stem = Path()
                    stem.move(to: CGPoint(x: pCenter.x, y: pCenter.y - r * 1.25))
                    stem.addLine(to: CGPoint(x: pCenter.x, y: pCenter.y - r * 0.15))
                    context.stroke(stem, with: .color(iconColor), style: strokeStyle)

                    // Record double-ring icon (right)
                    let rCenter = CGPoint(x: w * 0.66, y: iconY)
                    let outerRec = Path(ellipseIn: CGRect(x: rCenter.x - r, y: rCenter.y - r, width: r * 2, height: r * 2))
                    let innerR = r * 0.56
                    let innerRec = Path(ellipseIn: CGRect(x: rCenter.x - innerR, y: rCenter.y - innerR, width: innerR * 2, height: innerR * 2))
                    context.stroke(outerRec, with: .color(recording ? .red : iconColor), style: strokeStyle)
                    context.fill(innerRec, with: .color(recording ? .red : iconColor))
                }
            }
            .clipShape(Circle())
            .padding(size * 0.09)
        }
        .frame(width: size, height: size)
        .onAppear {
            if pulsing && !reduceMotion { pulseActive = true }
        }
        .onChange(of: pulsing) { _, nowPulsing in
            pulseActive = nowPulsing && !reduceMotion
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "Insta360 Mic Pro hardware preview, \(connected ? "connected" : "disconnected")\(recording ? ", onboard recording active" : "")"
        )
    }
}
