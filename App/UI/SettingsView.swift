import AppKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppState.self) private var state
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection: Selection? = .general

    enum Selection: Hashable { case general, tool(ToolID) }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section {
                    Label {
                        Text("General")
                    } icon: {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 20, height: 20)
                            .background(Color.gray, in: RoundedRectangle(cornerRadius: 4.7, style: .continuous))
                    }
                    .tag(Selection.general)
                }
                Section {
                    ForEach(state.toolOrder) { tool in
                        let sub = state.binding(tool)
                        HStack {
                            Label { Text(verbatim: tool.displayName) } icon: { ToolTile(tool: tool, size: 20) }
                            Spacer()
                            if sub.enabled, sub.price > 0 {
                                let price = state.effectiveRates.convert(sub.billingAmount, to: .USD)
                                Text(verbatim: price.map { Fmt.price($0, .USD) } ?? Fmt.price(sub.price, sub.currency))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                        .opacity(sub.enabled ? 1 : 0.5)
                        .tag(Selection.tool(tool))
                        .contextMenu { reorderActions(tool) }
                        .accessibilityActions { reorderActions(tool) }
                    }
                    .onMove { state.moveTools(from: $0, to: $1) }
                } header: {
                    Text("Tools")
                } footer: {
                    Text("Drag to reorder. The panel and widget use this order.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220)
        } detail: {
            switch selection {
            case .tool(let tool): ToolSettings(tool: tool).id(tool)
            case .general, nil: GeneralSettings()
            }
        }
        .onAppear(perform: applyFocus)
        .onChange(of: state.settingsFocus) { _, _ in applyFocus() }
    }

    @ViewBuilder private func reorderActions(_ tool: ToolID) -> some View {
        Button("Move Up") { move(tool, by: -1) }
            .disabled(state.toolOrder.first == tool)
        Button("Move Down") { move(tool, by: 1) }
            .disabled(state.toolOrder.last == tool)
    }

    private func move(_ tool: ToolID, by offset: Int) {
        withAnimation(reduceMotion ? nil : .smooth) { state.move(tool, by: offset) }
    }

    /// The panel's Connect / Enter / Settings… buttons land on the right page.
    private func applyFocus() {
        guard let tool = state.settingsFocus else { return }
        selection = .tool(tool)
        state.settingsFocus = nil
    }
}

struct ToolSettings: View {
    @Environment(AppState.self) private var state
    let tool: ToolID
    @State private var secret = ""
    @State private var xaiSignedIn = XAIOAuth.isSignedIn
    @State private var xaiBusy = false
    @State private var xaiError: String?
    @State private var ghSignedIn = GitHubDeviceFlow.isSignedIn
    @State private var ghCode: GitHubDeviceFlow.DeviceCode?
    @State private var ghError: String?
    @State private var ghTask: Task<Void, Never>?
    @State private var ghCLI = false

    private func bind<T>(_ keyPath: WritableKeyPath<Subscription, T>) -> Binding<T> {
        Binding(get: { state.binding(tool)[keyPath: keyPath] },
                set: { value in state.update(tool) { $0[keyPath: keyPath] = value } })
    }

    private var numberFormat: FloatingPointFormatStyle<Double> { .number.locale(Fmt.locale) }

    private func apply(_ preset: PlanPreset) {
        state.update(tool) {
            $0.plan = preset.name
            $0.price = preset.price
            $0.currency = preset.currency
            $0.period = preset.period
            if let credits = preset.monthlyCredits { $0.manualCreditsTotal = credits }
        }
    }

    var body: some View {
        let sub = state.binding(tool)
        Form {
            Section {
                HStack(spacing: 14) {
                    ToolTile(tool: tool, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: tool.displayName)
                            .font(.system(size: 17, weight: .semibold))
                        Text(verbatim: headerStatus)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("Track", isOn: bind(\.enabled))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .help(Text("Show \(tool.displayName) in the panel and widget"))
                }
                .padding(.vertical, 4)
            }

            Section("Subscription") {
                HStack {
                    TextField("Plan", text: bind(\.plan),
                              prompt: state.usage[tool]?.detectedPlan.map { Text(verbatim: $0) } ?? Text("e.g. Pro"))
                    let presets = PlanPresets.presets(for: tool)
                    if !presets.isEmpty {
                        Menu {
                            ForEach(presets) { preset in
                                Button {
                                    apply(preset)
                                } label: {
                                    Text(verbatim: "\(preset.name) — \(Fmt.price(preset.price, preset.currency))"
                                         + (preset.period == .yearly ? String(localized: "/yr") : String(localized: "/mo"))
                                         + (preset.note.map { " (\($0))" } ?? ""))
                                }
                            }
                            Divider()
                            Text("List prices as of \(PlanPresets.asOf). You can edit them.")
                        } label: {
                            Text("Plans")
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .help(Text("Fill in a plan's name and price"))
                    }
                }
                HStack {
                    TextField("Price", value: bind(\.price),
                              format: .number.precision(.fractionLength(0...2)).locale(Fmt.locale))
                    Picker("Currency", selection: bind(\.currency)) {
                        ForEach(Currency.allCases) { Text(verbatim: Fmt.currencyName($0)).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                Picker("Billing", selection: bind(\.period)) {
                    ForEach(BillingPeriod.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Has a renewal date", isOn: Binding(
                    get: { sub.nextRenewal != nil },
                    set: { on in state.update(tool) { $0.nextRenewal = on ? ($0.nextRenewal ?? .now) : nil } }))
                if sub.nextRenewal != nil {
                    DatePicker("Renewal date", selection: Binding(
                        get: { sub.nextRenewal ?? .now },
                        set: { d in state.update(tool) { $0.nextRenewal = d } }), displayedComponents: .date)
                    if sub.period == .monthly {
                        Text("Renews on this day every month; in shorter months, on the last day. Enter your original billing day (e.g. the 31st, not Feb 28).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let up = sub.upcomingRenewal() {
                        LabeledContent("Next renewal") {
                            Text(verbatim: "\(Fmt.shortDate(up)) · \(Fmt.renewalPhrase(up))")
                        }
                    }
                }
                if sub.price > 0 {
                    LabeledContent("Per month") {
                        let cost = state.effectiveRates.cost(for: sub.monthlyAmount, secondary: state.secondaryCurrency)
                        Text(verbatim: Fmt.costLine(cost, fallback: sub.monthlyAmount))
                    }
                }
            }

            Section("Usage") {
                if tool.supportsAutoFetch {
                    Picker("Source", selection: bind(\.usageMode)) {
                        Text("Automatic").tag(UsageMode.automatic)
                        Text("Manual").tag(UsageMode.manual)
                    }
                    .pickerStyle(.segmented)
                }
                if sub.usageMode == .automatic && tool.supportsAutoFetch {
                    if tool == .gemini {
                        Toggle("Use Gemini app usage", isOn: Binding(
                            get: { state.binding(.gemini).useGeminiWebUsage == true },
                            set: { enabled in
                                state.changeGeminiUsageSource(useWeb: enabled)
                            }))
                    }
                    if tool == .gemini && sub.useGeminiWebUsage == true {
                        Text("Reads Gemini app limits through CodexBar using your browser sign-in.")
                            .font(.caption).foregroundStyle(.secondary)
                        Link("Open Gemini usage", destination: GeminiWebProvider.usagePage)
                    } else {
                        Text(verbatim: sourceDescription).font(.caption).foregroundStyle(.secondary)
                    }
                    credentialFields
                    statusRow
                } else {
                    manualFields
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(tool.displayName)
    }

    @ViewBuilder private var manualFields: some View {
        let sub = state.binding(tool)
        TextField("Credits left", value: Binding(
            get: { sub.manualCreditsRemaining },
            set: { v in state.update(tool) { $0.manualCreditsRemaining = v; $0.manualUpdatedAt = .now } }),
            format: numberFormat, prompt: Text("e.g. 850"))
        TextField("Total credits (optional)", value: Binding(
            get: { sub.manualCreditsTotal },
            set: { v in state.update(tool) { $0.manualCreditsTotal = v; $0.manualUpdatedAt = .now } }),
            format: numberFormat, prompt: Text("e.g. 1000"))
        if sub.manualCreditsRemaining == nil {
            TextField("or percent used", value: Binding(
                get: { sub.manualUsedPercent },
                set: { v in state.update(tool) { $0.manualUsedPercent = v.map { min(100, max(0, $0)) }; $0.manualUpdatedAt = .now } }),
                format: numberFormat, prompt: Text(verbatim: "0–100"))
        }
        if let at = sub.manualUpdatedAt {
            LabeledContent("Last updated") { Text(verbatim: Fmt.relative(at)) }
        }
    }

    @ViewBuilder private var credentialFields: some View {
        switch tool {
        case .elevenlabs:
            secretField(account: SecretStore.elevenLabsKey, title: "API key", prompt: Text(verbatim: "sk_…"))
        case .meshy:
            secretField(account: SecretStore.meshyKey, title: "API key", prompt: Text(verbatim: "msy_…"))
            TextField("Monthly credits (optional)", value: Binding(
                get: { state.binding(tool).manualCreditsTotal },
                set: { v in state.update(tool) { $0.manualCreditsTotal = v } }),
                format: numberFormat, prompt: Text("e.g. 1000"))
        case .grok:
            xaiSignIn
            if !xaiSignedIn {
                secretField(account: SecretStore.grokToken, title: "Token (optional)",
                            prompt: Text("Bearer token, if ~/.grok/auth.json is missing"))
            }
        case .copilot:
            githubSignIn
        default:
            EmptyView()
        }
    }

    /// "Sign in with GitHub": device flow. Optional when the GitHub CLI is signed in.
    @ViewBuilder private var githubSignIn: some View {
        if ghSignedIn {
            HStack {
                Label("Signed in to GitHub", systemImage: "person.crop.circle.badge.checkmark")
                Spacer()
                Button("Sign Out") {
                    GitHubDeviceFlow.signOut()
                    ghSignedIn = false
                    Task { await state.refresh(tool); state.publish() }
                }
            }
        } else if let code = ghCode {
            VStack(alignment: .leading, spacing: 6) {
                Text("Enter this code on GitHub. It's copied to the clipboard.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Text(verbatim: code.userCode)
                        .font(.system(.title3, design: .monospaced).weight(.semibold))
                        .textSelection(.enabled)
                    ProgressView().controlSize(.small)
                    Spacer()
                    Button("Open GitHub") { NSWorkspace.shared.open(code.verificationURL) }
                    Button("Cancel") { ghTask?.cancel(); ghTask = nil; ghCode = nil }
                }
            }
        } else {
            if ghCLI {
                Label("Using your existing GitHub sign-in", systemImage: "checkmark.circle.fill")
            }
            HStack {
                Button(ghCLI ? "Sign in with another account…" : "Sign in with GitHub…") {
                    ghError = nil
                    ghTask = Task {
                        do {
                            let code = try await GitHubDeviceFlow.requestCode()
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(code.userCode, forType: .string)
                            ghCode = code
                            NSWorkspace.shared.open(code.verificationURL)
                            try await GitHubDeviceFlow.waitForToken(code)
                            ghSignedIn = true
                            NSApp.activate(ignoringOtherApps: true)
                            await state.refresh(tool)
                            state.publish()
                        } catch is CancellationError {
                        } catch {
                            ghError = error.localizedDescription
                        }
                        ghCode = nil
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(ghCLI ? Color.gray : Color.accentColor)
                Spacer()
            }
            .task { ghCLI = CopilotProvider.ghToken() != nil }
            if let ghError {
                Text(verbatim: ghError).font(.caption).foregroundStyle(.orange)
            }
        }
    }

    /// "Sign in with xAI": browser sign-in, no Grok CLI needed.
    @ViewBuilder private var xaiSignIn: some View {
        if xaiSignedIn {
            HStack {
                Label {
                    Text("Signed in to xAI\(XAIOAuth.tokens?.email.map { " · \($0)" } ?? "")")
                } icon: {
                    Image(systemName: "person.crop.circle.badge.checkmark")
                }
                Spacer()
                Button("Sign Out") {
                    XAIOAuth.signOut()
                    xaiSignedIn = false
                    Task { await state.refresh(tool); state.publish() }
                }
            }
        } else {
            HStack {
                Button {
                    xaiBusy = true
                    xaiError = nil
                    Task {
                        do {
                            _ = try await XAIOAuth.signIn()
                            xaiSignedIn = true
                            NSApp.activate(ignoringOtherApps: true)
                            await state.refresh(tool)
                            state.publish()
                        } catch {
                            xaiError = error.localizedDescription
                        }
                        xaiBusy = false
                    }
                } label: {
                    Text(xaiBusy ? "Waiting for browser…" : "Sign in with xAI…")
                }
                .buttonStyle(.borderedProminent)
                .disabled(xaiBusy)
                if xaiBusy { ProgressView().controlSize(.small) }
                Spacer()
            }
            if let xaiError {
                Text(verbatim: xaiError).font(.caption).foregroundStyle(.orange)
            }
        }
    }

    private func secretField(account: String, title: LocalizedStringKey, prompt: Text) -> some View {
        HStack {
            SecureField(title, text: $secret, prompt: SecretStore.get(account) != nil ? Text("•••••• saved") : prompt)
            Button("Save") {
                SecretStore.set(secret, for: account)
                secret = ""
                Task { await state.refresh(tool); state.publish() }
            }
            .disabled(secret.isEmpty)
            if SecretStore.get(account) != nil {
                Button("Remove", role: .destructive) { SecretStore.set(nil, for: account) }
            }
        }
    }

    @ViewBuilder private var statusRow: some View {
        HStack {
            if let u = state.usage[tool] {
                if let error = u.error {
                    Label { Text(verbatim: error) } icon: { Image(systemName: "exclamationmark.triangle") }
                        .foregroundStyle(.orange)
                } else {
                    let summary = u.windows
                        .map { String(localized: "\($0.label) \(Fmt.percent($0.usedPercent)) used") }
                        .joined(separator: ", ")
                    Label { Text("Connected · \(summary)") } icon: { Image(systemName: "checkmark.circle") }
                        .foregroundStyle(.green)
                }
            } else {
                Text("No data yet").foregroundStyle(.secondary)
            }
            Spacer()
            Button("Test") { Task { await state.refresh(tool); state.publish() } }
                .disabled(state.refreshing.contains(tool))
        }
        .font(.caption)
    }

    private var headerStatus: String {
        let sub = state.binding(tool)
        if !sub.enabled { return String(localized: "Not tracked") }
        if sub.usageMode == .manual || !tool.supportsAutoFetch { return String(localized: "Usage entered manually") }
        guard let u = state.usage[tool] else { return String(localized: "No data yet") }
        if u.error != nil && u.windows.isEmpty && u.credits == nil { return String(localized: "Not connected") }
        return String(localized: "Connected · updated \(Fmt.relative(u.fetchedAt))")
    }

    private var sourceDescription: String {
        switch tool {
        case .claude: String(localized: "Reads your Claude Code sign-in from the Keychain (5-hour and weekly limits).")
        case .codex: String(localized: "Reads your ChatGPT account's Codex limits via ~/.codex/auth.json.")
        case .gemini: String(localized: "Uses the Gemini CLI sign-in (~/.gemini/oauth_creds.json). Google may no longer report this quota for personal accounts; switch to Manual if so.")
        case .antigravity: String(localized: "Reads Antigravity model quotas from the app or your existing Antigravity sign-in.")
        case .grok: String(localized: "Reads your Grok subscription quota in the background using your Grok Build sign-in. You can also sign in with xAI here.")
        case .copilot: String(localized: "Reads your GitHub account’s monthly Copilot quota in the background.")
        case .elevenlabs: String(localized: "Reads character credits with your ElevenLabs API key. The key is stored in the Keychain.")
        case .higgsfield, .flow: ""
        case .meshy: String(localized: "Reads remaining credits with your Meshy API key. The key is stored in the Keychain. Enter your monthly credits to see a percentage.")
        }
    }
}

struct GeneralSettings: View {
    @Environment(AppState.self) private var state
    @State private var diagnosticsCopied = false

    var body: some View {
        @Bindable var state = state
        Form {
            Section("Exchange rate") {
                LabeledContent("Primary currency", value: "USD")
                Picker("Secondary currency", selection: $state.secondaryCurrency) {
                    ForEach(Currency.secondaryChoices) { Text(verbatim: Fmt.currencyName($0)).tag($0) }
                }
                LabeledContent("USD → \(state.secondaryCurrency.rawValue)") {
                    let rate = state.effectiveRates.rate(for: state.secondaryCurrency)
                    Text(verbatim: rate.map { $0.formatted(.number.precision(.fractionLength(4)).locale(Fmt.locale)) } ?? "—")
                        .monospacedDigit()
                }
                TextField("Manual USD → TRY rate (optional)", value: $state.manualUsdTry,
                          format: .number.precision(.fractionLength(0...4)).locale(Fmt.locale))
                Button("Update rate now") { Task { await state.refreshRate(); state.publish() } }
            }
            Section("Notifications") {
                Toggle("Weekly quota reminders", isOn: $state.weeklyReminders)
                Stepper("Remind me \(state.reminderDays) days before renewal", value: $state.reminderDays, in: 0...14)
            }
            Section("App") {
                Toggle("Show weekly usage in the menu bar and panel", isOn: $state.showWeeklySummary)
                Toggle("Open at login", isOn: Binding(
                    get: { state.opensAtLogin },
                    set: { state.setOpensAtLogin($0) }))
                LabeledContent("Monthly total") {
                    Text(verbatim: Fmt.costLine(state.monthlyTotal))
                }
            }
            Section("Support") {
                Button("Report a Problem…") { Feedback.open(.problem) }
                Button("Suggest a Feature…") { Feedback.open(.feature) }
                Button("Copy Diagnostics") {
                    diagnosticsCopied = Feedback.copyDiagnostics()
                }
                .alert("Diagnostics copied.", isPresented: $diagnosticsCopied) {
                    Button("OK", role: .cancel) {}
                }
            }
            Section {
                Text("Based on CodexBar by Peter Steinberger (MIT).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(Text("General"))
        .onAppear { state.refreshLoginItemStatus() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            state.refreshLoginItemStatus()
        }
    }
}
