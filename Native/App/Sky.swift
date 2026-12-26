import SwiftUI

/// A narrow crop around the cloud line for headers.
struct CloudBanner: View {
    var body: some View {
        Color.clear.overlay {
            Image("Sky").resizable().scaledToFill()
        }
        .clipped()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// Use the white silhouette from the project's original two-color icon.
struct BirdMark: View {
    var body: some View {
        Image(uiImage: UIImage(named: "icon_rounded.png") ?? UIImage())
            .resizable().saturation(0).brightness(-0.26).contrast(7)
            .luminanceToAlpha().clipShape(Circle()).accessibilityHidden(true)
    }
}

/// A blue glass lens with a white enamel bird and highlights on the rim.
struct BirdButtonArt: View {
    let size: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            Circle().fill(
                LinearGradient(
                    colors: [.cyan, Color(red: 0, green: 0.45, blue: 0.99), .blue],
                    startPoint: .topLeading, endPoint: .bottomTrailing)
            )
            if !reduceTransparency {
                Circle().fill(
                    RadialGradient(
                        colors: [.cyan, .cyan.opacity(0)], center: UnitPoint(x: 0.5, y: 1.06),
                        startRadius: 0, endRadius: size * 0.6)
                )
                Circle().fill(.shadow(.inner(color: .indigo.opacity(0.42), radius: size * 0.055, y: -size * 0.02)))
                    .foregroundStyle(.white.opacity(0.16))
                Ellipse()
                    .fill(
                        LinearGradient(
                            colors: [.white.opacity(0.65), .white.opacity(0.02)],
                            startPoint: .top, endPoint: .bottom)
                    )
                    .frame(width: size * 0.82, height: size * 0.55)
                    .offset(y: -size * 0.177)
            }
            LinearGradient(
                colors: [.white, Color(red: 0.84, green: 0.97, blue: 1)], startPoint: .top, endPoint: .bottom
            )
            .mask { BirdMark() }
            .offset(x: -size * 0.013)
            .shadow(color: .blue.opacity(0.55), radius: 0.022 * size, y: 0.018 * size)
            Circle().strokeBorder(
                LinearGradient(
                    colors: [.white.opacity(0.94), .white.opacity(0.21), .white.opacity(0.66)],
                    startPoint: .top, endPoint: .bottom), lineWidth: max(0.7, size * 0.012)
            )
        }
        .frame(width: size, height: size)
        .compositingGroup()
        .shadow(color: Color.blue.opacity(0.24), radius: size * 0.15, y: size * 0.09)
        .accessibilityHidden(true)
    }
}

struct Welcome: View {
    @State private var busy = false
    @Environment(Store.self) private var store
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 44

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.height < 560 || type.isAccessibilitySize
            let art = compact ? 164.0 : min(geo.size.height * 0.48, 510)
            ScrollView {
                VStack(spacing: 0) {
                    BirdButtonArt(size: compact ? 92 : min(162, art * 0.43))
                        .offset(y: appeared || reduceMotion ? 0 : 14)
                        .scaleEffect(appeared || reduceMotion ? 1 : 0.9)
                        .frame(height: art)
                        .onAppear {
                            withAnimation(.spring(duration: 0.75, bounce: 0.32)) { appeared = true }
                        }
                    VStack(spacing: 10) {
                        Text("NeoFreeBird")
                            .font(.system(size: titleSize, weight: .bold, design: .rounded))
                            .tracking(-1.6).lineLimit(1).minimumScaleFactor(0.48)
                            .accessibilityAddTraits(.isHeader)
                        Text("Sign in on x.com with your Twitter account. No API key needed.")
                            .font(.body).foregroundStyle(.secondary)
                            .lineSpacing(2).multilineTextAlignment(.center).frame(maxWidth: 322)
                    }
                    Spacer(minLength: 32)
                    VStack(spacing: 14) {
                        Button {
                            store.show(.twitter)
                        } label: {
                            HStack {
                                Spacer()
                                Text("Sign In to Twitter").font(.headline)
                                Spacer()
                            }.overlay(alignment: .trailing) {
                                if !type.isAccessibilitySize {
                                    Image(systemName: "arrow.right").font(.headline)
                                        .flipsForRightToLeftLayoutDirection(true)
                                }
                            }
                        }
                        .buttonStyle(.glassProminent).controlSize(.extraLarge)
                        .accessibilityIdentifier("twitter-sign-in")
                        if let id = Authorization.configuredClientID {
                            NativeSignIn(clientID: id, busy: $busy)
                        }
                        Button {
                            store.show(.sample)
                        } label: {
                            Text("Try Sample Account").font(.headline).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glass).controlSize(.extraLarge)
                    }
                    .padding(.bottom, compact ? 20 : 42)
                }
                .frame(maxWidth: 400, minHeight: geo.size.height)
                .padding(.horizontal, 28)
                .frame(maxWidth: .infinity)
                .background(alignment: .top) {
                    Image("Sky").resizable()
                        .frame(height: (art + geo.safeAreaInsets.top) * 1.23)
                        .offset(y: -geo.safeAreaInsets.top)
                        .accessibilityHidden(true)
                }
            }
            .scrollClipDisabled()
            .scrollBounceBehavior(.basedOnSize)
        }
        .disabled(busy)
        .reportErrors()
    }
}

struct LensIcon: View {
    var symbol: String
    var color: Color
    var size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(color.gradient)
            Circle().fill(
                LinearGradient(
                    colors: [.white.opacity(0.28), .clear, .black.opacity(0.12), .white.opacity(0.2)],
                    startPoint: .top, endPoint: .bottom))
            Circle().strokeBorder(
                .linearGradient(
                    colors: [.white.opacity(0.65), .clear, .white.opacity(0.42)], startPoint: .top,
                    endPoint: .bottom),
                lineWidth: 1)
            Image(systemName: symbol).resizable().scaledToFit().fontWeight(.semibold)
                .frame(width: size * 0.55, height: size * 0.5)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.18), radius: 0.6, y: 1)
        }
        .frame(width: size, height: size)
        .shadow(color: color.opacity(0.18), radius: size * 0.1, y: size * 0.055)
        .accessibilityHidden(true)
    }
}

struct SkyHeader: View {
    var body: some View {
        CloudBanner()
            .frame(height: 190)
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.58), location: 0),
                        .init(color: .black.opacity(0.34), location: 0.57),
                        .init(color: .clear, location: 1),
                    ], startPoint: .top, endPoint: .bottom)
            )
            .ignoresSafeArea(edges: .top)
    }
}
