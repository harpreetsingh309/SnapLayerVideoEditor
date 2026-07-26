import SwiftUI

struct OnboardingView: View {
    var onFinished: () -> Void

    @State private var pageIndex = 0
    @State private var appeared = false
    @State private var symbolPulse = false

    private var isLastPage: Bool {
        pageIndex >= OnboardingContent.pages.count - 1
    }

    var body: some View {
        ZStack {
            background

            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    if !isLastPage {
                        Button("Skip") {
                            finish()
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.65))
                        .padding(.trailing, 20)
                        .padding(.top, 12)
                    }
                }
                .frame(height: 44)

                TabView(selection: $pageIndex) {
                    ForEach(OnboardingContent.pages) { page in
                        pageContent(page)
                            .tag(page.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .animation(.easeInOut(duration: 0.35), value: pageIndex)

                pageIndicators
                    .padding(.bottom, 20)

                primaryButton
                    .padding(.horizontal, 24)
                    .padding(.bottom, 36)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            withAnimation(.easeOut(duration: 0.7)) {
                appeared = true
            }
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
                symbolPulse = true
            }
        }
        .onChange(of: pageIndex) { _, _ in
            symbolPulse = false
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
                symbolPulse = true
            }
        }
    }

    private var background: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.05, green: 0.09, blue: 0.16),
                    Color(red: 0.02, green: 0.04, blue: 0.08),
                    Color.black
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            Circle()
                .fill(currentAccent.opacity(0.18))
                .frame(width: 320, height: 320)
                .blur(radius: 60)
                .offset(x: appeared ? 80 : 140, y: appeared ? -180 : -240)
                .animation(.easeOut(duration: 0.9), value: appeared)
                .animation(.easeInOut(duration: 0.45), value: pageIndex)

            Circle()
                .fill(Color.cyan.opacity(0.08))
                .frame(width: 260, height: 260)
                .blur(radius: 50)
                .offset(x: -120, y: 220)
        }
    }

    private var currentAccent: Color {
        OnboardingContent.pages[safe: pageIndex]?.accent
            ?? OnboardingContent.pages[0].accent
    }

    private func pageContent(_ page: OnboardingPage) -> some View {
        VStack(spacing: 28) {
            Spacer(minLength: 24)

            ZStack {
                Circle()
                    .stroke(page.accent.opacity(0.35), lineWidth: 2)
                    .frame(width: 132, height: 132)
                    .scaleEffect(symbolPulse ? 1.08 : 0.96)

                Image(systemName: page.symbol)
                    .font(.system(size: 56, weight: .semibold))
                    .foregroundStyle(page.accent)
                    .symbolEffect(.bounce, value: pageIndex)
                    .scaleEffect(appeared ? 1 : 0.7)
                    .opacity(appeared ? 1 : 0)
            }

            VStack(spacing: 12) {
                Text("SnapLayer")
                    .font(.caption.weight(.bold))
                    .tracking(1.2)
                    .foregroundStyle(.white.opacity(0.45))
                    .textCase(.uppercase)

                Text(page.title)
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)

                Text(page.message)
                    .font(.body)
                    .foregroundStyle(.white.opacity(0.72))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .offset(y: appeared ? 0 : 18)
            .opacity(appeared ? 1 : 0)

            Spacer(minLength: 24)
        }
        .padding(.horizontal, 8)
    }

    private var pageIndicators: some View {
        HStack(spacing: 8) {
            ForEach(OnboardingContent.pages) { page in
                Capsule()
                    .fill(page.id == pageIndex ? currentAccent : Color.white.opacity(0.25))
                    .frame(width: page.id == pageIndex ? 22 : 8, height: 8)
                    .animation(.spring(response: 0.35, dampingFraction: 0.8), value: pageIndex)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Page \(pageIndex + 1) of \(OnboardingContent.pages.count)")
    }

    private var primaryButton: some View {
        Button {
            if isLastPage {
                finish()
            } else {
                withAnimation(.easeInOut(duration: 0.3)) {
                    pageIndex += 1
                }
            }
        } label: {
            Text(isLastPage ? "Get Started" : "Continue")
                .font(.headline.weight(.bold))
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(currentAccent, in: Capsule())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: pageIndex)
    }

    private func finish() {
        OnboardingStore.hasCompleted = true
        onFinished()
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        guard indices.contains(index) else { return nil }
        return self[index]
    }
}
