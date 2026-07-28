import SwiftUI

struct HomeView: View {
    @Bindable var creditManager: CreditManager
    var onStart: (EditorLaunchIntent) -> Void
    var onOpenProject: (UUID) -> Void

    @State private var appeared = false
    @State private var glowPulse = false
    @State private var showPaywall = false
    @State private var latestProject: ProjectSummary?

    private let secondaryIntents = EditorLaunchIntent.allCases.filter { !$0.isPrimary }

    var body: some View {
        ZStack {
            background

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    topBar
                        .padding(.horizontal, 20)
                        .padding(.top, 8)

                    hero
                        .padding(.horizontal, 24)
                        .padding(.top, 28)

                    if let latestProject {
                        continueProjectButton(latestProject)
                            .padding(.horizontal, 24)
                            .padding(.top, 20)
                    }

                    primaryCTA
                        .padding(.horizontal, 24)
                        .padding(.top, latestProject == nil ? 28 : 14)

                    Text("Or start with")
                        .font(.caption.weight(.bold))
                        .tracking(0.6)
                        .foregroundStyle(.white.opacity(0.45))
                        .padding(.horizontal, 24)
                        .padding(.top, 36)
                        .padding(.bottom, 14)

                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 12),
                            GridItem(.flexible(), spacing: 12)
                        ],
                        spacing: 12
                    ) {
                        ForEach(Array(secondaryIntents.enumerated()), id: \.element.id) { index, intent in
                            intentTile(intent)
                                .opacity(appeared ? 1 : 0)
                                .offset(y: appeared ? 0 : 18)
                                .animation(
                                    .spring(response: 0.55, dampingFraction: 0.82)
                                        .delay(0.12 + Double(index) * 0.05),
                                    value: appeared
                                )
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 40)
                }
            }
        }
        .sheet(isPresented: $showPaywall) {
            PaywallSheet(creditManager: creditManager)
        }
        .onAppear {
            creditManager.checkAndResetCredits()
            latestProject = ProjectStore.list().first
            withAnimation(.easeOut(duration: 0.65)) {
                appeared = true
            }
            withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) {
                glowPulse = true
            }
        }
    }

    private var background: some View {
        ZStack {
            EditorTheme.canvasBackground

            // Soft film-plane glow — atmosphere, not a card collage.
            RoundedRectangle(cornerRadius: 40, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            EditorTheme.cyan.opacity(glowPulse ? 0.22 : 0.12),
                            EditorTheme.amber.opacity(0.08),
                            .clear
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 320, height: 420)
                .rotationEffect(.degrees(-12))
                .blur(radius: 28)
                .offset(x: 90, y: -40)
                .allowsHitTesting(false)

            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                .frame(width: 260, height: 360)
                .rotationEffect(.degrees(8))
                .offset(x: -70, y: 120)
                .opacity(0.55)
                .allowsHitTesting(false)
        }
    }

    private var topBar: some View {
        HStack {
            Label(creditManager.creditsLabel, systemImage: "bolt.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(EditorTheme.amber)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.06), in: Capsule())

            Spacer()

            if !creditManager.hasUnlimitedPro {
                Button {
                    showPaywall = true
                } label: {
                    Text("Pro")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(EditorTheme.coral.gradient, in: Capsule())
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            } else {
                Text("Unlimited")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(EditorTheme.cyan)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.06), in: Capsule())
            }
        }
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : -10)
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("SnapLayer")
                .font(.system(size: 44, weight: .heavy, design: .rounded))
                .foregroundStyle(
                    LinearGradient(
                        colors: [.white, EditorTheme.cyan.opacity(0.9)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 16)

            Text("Pick how you want to edit, then import a clip and layer it.")
                .font(.body.weight(.medium))
                .foregroundStyle(.white.opacity(0.72))
                .fixedSize(horizontal: false, vertical: true)
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var primaryCTA: some View {
        Button {
            onStart(.editVideo)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "film.stack")
                    .font(.title2.weight(.semibold))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Edit Video")
                        .font(.headline.weight(.bold))
                    Text("Import from gallery and open the full editor")
                        .font(.caption)
                        .opacity(0.75)
                }
                Spacer(minLength: 8)
                Image(systemName: "arrow.right")
                    .font(.body.weight(.bold))
            }
            .foregroundStyle(.black)
            .padding(.horizontal, 18)
            .padding(.vertical, 18)
            .background(EditorTheme.amber.gradient, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .opacity(appeared ? 1 : 0)
        .scaleEffect(appeared ? 1 : 0.96)
        .accessibilityHint("Opens the full video editor")
    }

    private func continueProjectButton(_ project: ProjectSummary) -> some View {
        Button {
            onOpenProject(project.id)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "arrow.clockwise.circle.fill")
                    .font(.title2.weight(.semibold))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Continue Project")
                        .font(.headline.weight(.bold))
                    Text("Reopen your last saved edit · \(project.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .opacity(0.75)
                }
                Spacer(minLength: 8)
                Image(systemName: "folder.fill")
                    .font(.body.weight(.bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(EditorTheme.cyan.opacity(0.45), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .opacity(appeared ? 1 : 0)
        .accessibilityHint("Opens the most recently saved project")
    }

    private func intentTile(_ intent: EditorLaunchIntent) -> some View {
        Button {
            onStart(intent)
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: intent.systemImage)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(EditorTheme.cyan)
                    .frame(width: 40, height: 40)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(intent.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                    Text(intent.subtitle)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
            .padding(14)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
    }
}
