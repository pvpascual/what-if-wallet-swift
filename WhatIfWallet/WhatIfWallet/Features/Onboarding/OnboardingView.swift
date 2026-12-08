import SwiftUI

/// Three-page intro shown until "Get Started" (TRD Section 9.4).
struct OnboardingView: View {
    var onFinish: () -> Void

    @State private var page = 0

    private struct Page {
        let icon: AppIcon
        let title: String
        let message: String
    }

    private let pages = [
        Page(icon: .retrospective, title: "What if I had invested?",
             message: "Pick a stock or crypto and a date in the past to see what your money would be worth today."),
        Page(icon: .prospective, title: "What if it hits $X?",
             message: "Set a target price and see what your investment would be worth — and how far the price has to move."),
        Page(icon: .privacy, title: "Your data stays on your phone",
             message: "No account, no cloud. Scenarios and your watchlist are stored only on this device. Back them up any time from Settings."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                if page < pages.count - 1 {
                    Button("Skip", action: onFinish)
                        .padding()
                }
            }
            .frame(height: 52)

            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { index in
                    pageView(pages[index], step: index + 1)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            Button {
                if page < pages.count - 1 {
                    withAnimation { page += 1 }
                } else {
                    onFinish()
                }
            } label: {
                Text(page < pages.count - 1 ? "Next" : "Get Started")
                    .frame(maxWidth: .infinity)
            }
            .primaryActionStyle()
            .controlSize(.large)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .background(AppColor.backgroundPrimary)
    }

    private func pageView(_ page: Page, step: Int) -> some View {
        VStack(spacing: 28) {
            // Illustration placeholder per ImageAsset / ASSET_MANIFEST.md.
            ImageAsset.onboarding(step: step).background
                .overlay {
                    page.icon.image
                        .font(.system(size: 72, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .clipShape(.rect(cornerRadius: 32))
                .frame(maxHeight: 280)
                .padding(.horizontal, 24)
                .accessibilityHidden(true)

            VStack(spacing: 12) {
                Text(page.title)
                    .font(.title.bold())
                    .multilineTextAlignment(.center)
                Text(page.message)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 32)
            Spacer(minLength: 40)
        }
        .padding(.top, 8)
    }
}

#Preview {
    OnboardingView {}
}
