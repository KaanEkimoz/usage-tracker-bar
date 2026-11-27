import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Environment(AppState.self) private var state
    @State private var selection: Selection? = .tool(.claude)

    enum Selection: Hashable { case general, tool(ToolID) }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("Araçlar") {
                    ForEach(ToolID.allCases) { tool in
                        HStack {
                            Label { Text(tool.displayName) } icon: { ToolTile(tool: tool, size: 20) }
                            Spacer()
                            if state.binding(tool).enabled, state.binding(tool).price > 0 {
                                Text(Fmt.price(state.binding(tool).price, state.binding(tool).currency))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                        .opacity(state.binding(tool).enabled ? 1 : 0.5)
                        .tag(Selection.tool(tool))
                    }
                }
                Section {
                    Label {
                        Text("Genel")
                    } icon: {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 20, height: 20)
                            .background(Color.gray, in: RoundedRectangle(cornerRadius: 4.7, style: .continuous))
                    }
                    .tag(Selection.general)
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

    /// The panel's "Bağlan / Gir / Ayarlar…" buttons land on the right page.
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

    private func bind<T>(_ keyPath: WritableKeyPath<Subscription, T>) -> Binding<T> {
        Binding(get: { state.binding(tool)[keyPath: keyPath] },
                set: { value in state.update(tool) { $0[keyPath: keyPath] = value } })
    }

    var body: some View {
        let sub = state.binding(tool)
        Form {
            Section {
                HStack(spacing: 14) {
                    ToolTile(tool: tool, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tool.displayName)
                            .font(.system(size: 17, weight: .semibold))
                        Text(headerStatus)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("Takip et", isOn: bind(\.enabled))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .help("\(tool.displayName) panelde ve widget'ta gösterilsin")
                }
                .padding(.vertical, 4)
            }

            Section("Abonelik") {
                TextField("Plan", text: bind(\.plan), prompt: Text(state.usage[tool]?.detectedPlan ?? "örn. Pro"))
                HStack {
                    TextField("Ücret", value: bind(\.price), format: .number.precision(.fractionLength(0...2)).locale(Fmt.tr))
                    Picker("", selection: bind(\.currency)) {
                        ForEach(Currency.allCases) { Text("\($0.symbol) \($0.rawValue)").tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                Picker("Faturalama", selection: bind(\.period)) {
                    ForEach(BillingPeriod.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Yenileme tarihi var", isOn: Binding(
                    get: { sub.nextRenewal != nil },
                    set: { on in state.update(tool) { $0.nextRenewal = on ? ($0.nextRenewal ?? .now) : nil } }))
                if sub.nextRenewal != nil {
                    DatePicker("Yenileme tarihi", selection: Binding(
                        get: { sub.nextRenewal ?? .now },
                        set: { d in state.update(tool) { $0.nextRenewal = d } }), displayedComponents: .date)
                        .environment(\.locale, Fmt.tr)
                    if let up = sub.upcomingRenewal() {
                        LabeledContent("Sıradaki yenileme", value: "\(Fmt.shortDate(up)) · \(Fmt.renewalPhrase(up))")
                    }
                }
                if sub.price > 0 {
                    LabeledContent("Aylık karşılığı", value: Fmt.tryAmount(sub.monthlyCostTRY(usdTry: state.effectiveUsdTry), fractionDigits: 2))
                }
            }

            Section("Kullanım") {
                if tool.supportsAutoFetch {
                    Picker("Kaynak", selection: bind(\.usageMode)) {
                        Text("Otomatik").tag(UsageMode.automatic)
                        Text("Elle").tag(UsageMode.manual)
                    }
                    .pickerStyle(.segmented)
                }
                if sub.usageMode == .automatic && tool.supportsAutoFetch {
                    Text(sourceDescription).font(.caption).foregroundStyle(.secondary)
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
        TextField("Kalan kredi", value: Binding(
            get: { sub.manualCreditsRemaining },
            set: { v in state.update(tool) { $0.manualCreditsRemaining = v; $0.manualUpdatedAt = .now } }),
            format: .number.locale(Fmt.tr), prompt: Text("örn. 850"))
        TextField("Toplam kredi (isteğe bağlı)", value: Binding(
            get: { sub.manualCreditsTotal },
            set: { v in state.update(tool) { $0.manualCreditsTotal = v; $0.manualUpdatedAt = .now } }),
            format: .number.locale(Fmt.tr), prompt: Text("örn. 1000"))
        if sub.manualCreditsRemaining == nil {
            TextField("ya da kullanılan yüzde", value: Binding(
                get: { sub.manualUsedPercent },
                set: { v in state.update(tool) { $0.manualUsedPercent = v.map { min(100, max(0, $0)) }; $0.manualUpdatedAt = .now } }),
                format: .number.locale(Fmt.tr), prompt: Text("0–100"))
        }
        if let at = sub.manualUpdatedAt {
            LabeledContent("Son güncelleme", value: at.formatted(.relative(presentation: .named).locale(Fmt.tr)))
        }
    }

    @ViewBuilder private var credentialFields: some View {
        switch tool {
        case .elevenlabs:
            secretField(account: SecretStore.elevenLabsKey, title: "API anahtarı", prompt: "sk_…")
        case .meshy:
            secretField(account: SecretStore.meshyKey, title: "API anahtarı", prompt: "msy_…")
            TextField("Aylık kredi (isteğe bağlı)", value: Binding(
                get: { state.binding(tool).manualCreditsTotal },
                set: { v in state.update(tool) { $0.manualCreditsTotal = v } }),
                format: .number.locale(Fmt.tr), prompt: Text("örn. 1000"))
        case .grok:
            secretField(account: SecretStore.grokToken, title: "Token (isteğe bağlı)", prompt: "~/.grok/auth.json yoksa Bearer token")
        default:
            EmptyView()
        }
    }

    private func secretField(account: String, title: String, prompt: String) -> some View {
        HStack {
            SecureField(title, text: $secret, prompt: Text(SecretStore.get(account) != nil ? "•••••• kayıtlı" : prompt))
            Button("Kaydet") {
                SecretStore.set(secret, for: account)
                secret = ""
                Task { await state.refresh(tool); state.publish() }
            }
            .disabled(secret.isEmpty)
            if SecretStore.get(account) != nil {
                Button("Sil", role: .destructive) { SecretStore.set(nil, for: account) }
            }
        }
    }

    @ViewBuilder private var statusRow: some View {
        HStack {
            if let u = state.usage[tool] {
                if let error = u.error {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                } else {
                    Label("Bağlı · \(u.windows.map { "\($0.label) \(Fmt.percent($0.usedPercent)) kullanıldı" }.joined(separator: ", "))",
                          systemImage: "checkmark.circle").foregroundStyle(.green)
                }
            } else {
                Text("Henüz veri yok").foregroundStyle(.secondary)
            }
            Spacer()
            Button("Test et") { Task { await state.refresh(tool); state.publish() } }
                .disabled(state.refreshing.contains(tool))
        }
        .font(.caption)
    }

    private var headerStatus: String {
        let sub = state.binding(tool)
        if !sub.enabled { return "Takip edilmiyor" }
        if sub.usageMode == .manual || !tool.supportsAutoFetch { return "Kullanım elle giriliyor" }
        guard let u = state.usage[tool] else { return "Henüz veri yok" }
        if u.error != nil && u.windows.isEmpty { return "Bağlı değil" }
        return "Bağlı · \(u.fetchedAt.formatted(.relative(presentation: .named).locale(Fmt.tr))) güncellendi"
    }

    private var sourceDescription: String {
        switch tool {
        case .claude: "Claude Code'un Keychain'deki oturumu okunur (5 saatlik ve haftalık limit)."
        case .codex: "~/.codex/auth.json üzerinden ChatGPT hesabınızın Codex limitleri okunur."
        case .gemini: "Gemini CLI girişi (~/.gemini/oauth_creds.json) kullanılır. Bireysel Google hesaplarında Google bu kotayı artık vermiyor olabilir; o zaman Elle seçin."
        case .antigravity: "Antigravity açıkken yerel dil sunucusundan model kotaları okunur."
        case .grok: "`grok login` ile oluşan ~/.grok/auth.json ya da buraya yapıştırılan token kullanılır."
        case .elevenlabs: "ElevenLabs API anahtarıyla karakter kredisi okunur. Anahtar Keychain'de saklanır."
        case .higgsfield: ""
        case .meshy: "Meshy API anahtarıyla kalan kredi okunur. Anahtar Keychain'de saklanır. Aylık kredi miktarını girerseniz yüzde de gösterilir."
        }
    }
}

struct GeneralSettings: View {
    @Environment(AppState.self) private var state
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        @Bindable var state = state
        Form {
            Section("Bildirimler") {
                Stepper("Yenilemeden \(state.reminderDays) gün önce hatırlat", value: $state.reminderDays, in: 0...14)
            }
            Section("Döviz kuru") {
                LabeledContent("USD → TRY (TCMB)") {
                    Text(state.usdTry > 0 ? state.usdTry.formatted(.number.precision(.fractionLength(4)).locale(Fmt.tr)) : "—")
                        .monospacedDigit()
                }
                TextField("Elle kur (boş = otomatik)", value: $state.manualUsdTry,
                          format: .number.precision(.fractionLength(0...4)).locale(Fmt.tr))
                Button("Kuru şimdi güncelle") { Task { await state.refreshRate(); state.publish() } }
            }
            Section("Uygulama") {
                Toggle("Oturum açılınca başlat", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                LabeledContent("Toplam aylık", value: Fmt.tryAmount(state.totalMonthlyTRY, fractionDigits: 2))
            }
            Section {
                Text("CodexBar (Peter Steinberger, MIT) temel alınarak yapılmıştır.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Genel")
    }
}
