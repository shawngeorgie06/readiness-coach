import SwiftUI

/// First-run flow: confirm the pre-filled API connection, request HealthKit
/// access, then run the first sync. The backend URL and (on this machine) the
/// token are pre-filled, so the happy path is "Allow Health → Start & sync".
struct OnboardingView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var sync: SyncService

    @State private var isRequestingHealth = false
    @State private var healthStatus: HealthKitService.AccessStatus?
    @State private var error: String?
    @State private var isFinishing = false
    @State private var isTesting = false
    @State private var testOK: Bool?
    @State private var showAdvanced = false

    private let health = HealthKitService()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.section) {
                    header

                    step(1, "Connect", done: settings.isConfigured) {
                        statusLine(
                            settings.isConfigured ? "Connected to your backend" : "Add your API token under Advanced to connect.",
                            systemImage: settings.isConfigured ? "checkmark.circle.fill" : "link",
                            color: settings.isConfigured ? Poster.ink : Palette.textSecondary
                        )
                        DisclosureGroup(isExpanded: $showAdvanced) {
                            VStack(alignment: .leading, spacing: 12) {
                                LabeledField(label: "API URL", text: $settings.apiBaseURL, keyboard: .default)
                                LabeledField(label: "API token", text: $settings.apiToken, secure: true)
                                LabeledField(label: "User ID", text: $settings.userId)
                                Button {
                                    Task { await testConnection() }
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: testIcon)
                                            .foregroundStyle(testColor)
                                            .accessibilityHidden(true)
                                        Text(isTesting ? "Testing…" : "Test connection")
                                        if isTesting { ProgressView().tint(Poster.ink) }
                                    }
                                }
                                .buttonStyle(PosterOutlineButtonStyle())
                                .disabled(isTesting || !settings.isConfigured)
                                .accessibilityValue(testOK == true ? "Connection works" : testOK == false ? "Connection failed" : "")
                            }
                            .padding(.top, 8)
                        } label: {
                            PosterLabel("Advanced")
                                .frame(minHeight: Space.target, alignment: .leading)
                        }
                        .tint(Poster.ink)
                    }

                    step(2, "Allow Health access", done: healthStatus == .connected) {
                        Text("Readiness Coach reads heart rate, resting HR, HRV, sleep, and workouts. It never writes to Health.")
                            .font(PosterFont.ui(.subheadline))
                            .foregroundStyle(Palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        switch healthStatus {
                        case .connected:
                            statusLine("Health permission request completed", systemImage: "heart.text.square", color: Poster.ink)
                            Text("iOS does not tell apps whether read access was granted or denied. If data is missing, check your Health permissions.")
                                .font(PosterFont.ui(.footnote))
                                .foregroundStyle(Palette.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        case .needsPermission, .none:
                            Button {
                                Task { await requestHealth() }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "heart.text.square")
                                        .accessibilityHidden(true)
                                    Text("Allow Health access")
                                    if isRequestingHealth { ProgressView().tint(Poster.ink) }
                                }
                            }
                            .buttonStyle(PosterOutlineButtonStyle())
                            .disabled(isRequestingHealth || !settings.isConfigured)
                        case .unavailable:
                            Text("Health data is not available on this device.")
                                .font(PosterFont.ui(.subheadline))
                                .foregroundStyle(Palette.textSecondary)
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        PosterRule(weight: Poster.border)
                        PosterLabel("Your data")
                            .accessibilityAddTraits(.isHeader)
                            .padding(.top, 4)
                        Text("Health readings sync to the backend you connect above, which computes your scores. You can delete them any time in Settings → Data & privacy.")
                            .font(PosterFont.ui(.footnote))
                            .foregroundStyle(Palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let error {
                        InlineNotice(title: "Couldn't continue", message: error)
                    }

                    Button {
                        Task { await finish() }
                    } label: {
                        HStack(spacing: 8) {
                            if isFinishing { ProgressView().tint(Poster.ink) }
                            Text(isFinishing ? "Syncing…" : "Start & sync")
                        }
                        .frame(maxWidth: .infinity, minHeight: 30)
                    }
                    .primaryAction()
                    .disabled(!settings.isConfigured || isFinishing)
                    .padding(.trailing, Poster.shadowOffset)
                }
                .padding(.horizontal, Space.margin)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .screenBackground()
            .toolbar(.hidden, for: .navigationBar)
            .onAppear { settings.ensureUserId() }
            .task { healthStatus = await health.accessStatus() }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            PosterLabel("Welcome · Readiness Coach")
            PosterHeadline(lead: "One score.", highlight: "One call.", tail: "Every morning.", size: 40)
            Text("Each morning's score locks the call: Push, Maintain or Recover. The coach only explains it.")
                .font(PosterFont.ui(.title3))
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 12)
    }

    /// A numbered setup step: a hairline, the step number (a check once done)
    /// and title, then its content on the canvas.
    private func step<Content: View>(_ number: Int, _ title: String, done: Bool,
                                     @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            PosterRule(weight: Poster.border)
            HStack(alignment: .center, spacing: 12) {
                stepBadge(number, done: done)
                Text(title)
                    .textCase(.uppercase)
                    .font(PosterFont.display(22, relativeTo: .title2))
                    .foregroundStyle(Poster.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(number): \(title)\(done ? ", done" : "")")
            .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    /// The step number in an ink ring; a done step fills cobalt with a check.
    private func stepBadge(_ number: Int, done: Bool) -> some View {
        Group {
            if done {
                Image(systemName: "checkmark")
                    .font(PosterFont.ui(.subheadline, .black))
                    .foregroundStyle(Poster.onCobalt)
            } else {
                Text("\(number)")
                    .font(PosterFont.display(16, relativeTo: .headline))
                    .foregroundStyle(Poster.ink)
            }
        }
        .frame(width: 34, height: 34)
        .background(done ? Poster.cobalt : Poster.paper, in: Circle())
        .overlay(Circle().strokeBorder(Poster.ink, lineWidth: Poster.rule))
    }

    private func statusLine(_ text: String, systemImage: String, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: systemImage)
                .foregroundStyle(color)
                .accessibilityHidden(true)
            Text(text)
                .foregroundStyle(Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(PosterFont.ui(.subheadline))
        .accessibilityElement(children: .combine)
    }

    private var testColor: Color {
        switch testOK {
        case .some(true): return Poster.ink
        case .some(false): return Palette.danger
        case nil: return Poster.ink
        }
    }

    private var testIcon: String {
        switch testOK {
        case .some(true): return "checkmark.circle.fill"
        case .some(false): return "xmark.circle.fill"
        case nil: return "bolt.horizontal.circle"
        }
    }

    private func testConnection() async {
        guard let client = settings.makeClient() else { return }
        isTesting = true; error = nil
        defer { isTesting = false }
        do { try await client.testConnection(); testOK = true }
        catch {
            testOK = false
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func requestHealth() async {
        isRequestingHealth = true
        error = nil
        defer { isRequestingHealth = false }
        do {
            try await health.requestAuthorization()
            healthStatus = await health.accessStatus()
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func finish() async {
        guard settings.isConfigured else { return }
        isFinishing = true
        defer { isFinishing = false }
        settings.ensureUserId()
        await sync.syncNow(settings)
        if sync.errorMessage == nil {
            settings.hasCompletedOnboarding = true
        } else {
            error = sync.errorMessage
        }
    }
}
