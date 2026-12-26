import SwiftUI

struct AccountSection: View {
    let openLogin: () -> Void
    private let service = ExampleService.shared

    var body: some View {
        Section {
            if let email = service.email {
                Text(email)
                Button("登出", role: .destructive) { Task { await service.logout() } }
                    .disabled(service.busy)
            } else if service.configured {
                Button("登入", systemImage: "person.crop.circle", action: openLogin)
                    .accessibilityIdentifier("openLogin")
            } else {
                Text(ExampleFailure.setup.message).foregroundStyle(.secondary)
            }
        } header: {
            Text("AI 例句帳號")
        } footer: {
            Text("只用於雲端例句。此裝置共用詞庫，登出不會清除或同步資料。")
        }
    }
}

struct ExampleView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    var term = ""
    var meaning = ""
    var adopt: ((ExampleDraft, String) -> Void)?
    private let service = ExampleService.shared
    @State private var address = ""
    @State private var password = ""
    @State private var includeMeaning = false
    @State private var output = ""
    @State private var hasResult = false
    @State private var failure: ExampleFailure?
    @State private var generation: Task<Void, Never>?
    @State private var loggingIn = false

    private var draft: ExampleDraft {
        ExampleDraft(term: term, meaning: includeMeaning ? meaning : nil,
                     language: locale.language.languageCode?.identifier == "en" ? "en" : "zh-Hant")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if !term.isEmpty {
                    Label(term, systemImage: "sparkles").font(.title2.bold()).foregroundStyle(Paper.tint)
                }
                if !service.configured {
                    Text(ExampleFailure.setup.message).paperCard()
                } else if service.email == nil {
                    login
                } else if !term.isEmpty {
                    preview
                }
                if let failure {
                    Text(failure.message).foregroundStyle(.secondary).accessibilityIdentifier("cloudError")
                }
            }.pageWidth().padding(.vertical)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Paper.page)
        .navigationTitle("AI 例句").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") {
                    generation?.cancel()
                    password = ""
                    dismiss()
                }
                    .disabled(loggingIn).accessibilityIdentifier("closeExample")
            }
        }
        .tint(Paper.tint)
        .interactiveDismissDisabled(loggingIn)
        .onDisappear { generation?.cancel() }
    }

    private var login: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("登入以使用雲端例句").font(.headline)
            Text("請使用管理者提供的帳號。一般收字與複習不需登入。")
                .font(.subheadline).foregroundStyle(.secondary)
            TextField("電子郵件", text: $address)
                .keyboardType(.emailAddress).textContentType(.username)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            Divider()
            SecureField("密碼", text: $password).textContentType(.password)
            Button("登入") {
                loggingIn = true
                failure = nil
                Task {
                    defer { password = ""; loggingIn = false }
                    do {
                        try await service.login(address, password: password)
                        if term.isEmpty { dismiss() }
                    } catch { failure = error as? ExampleFailure ?? .offline }
                }
            }.buttonStyle(FillButton()).disabled(address.clean.isEmpty || password.isEmpty || service.busy)
                .accessibilityIdentifier("submitLogin")
            if loggingIn { ProgressView() }
        }.paperCard()
    }

    @ViewBuilder private var preview: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !meaning.isEmpty {
                Toggle("附上這裡的意思", isOn: $includeMeaning).disabled(service.busy)
                    .onChange(of: includeMeaning) { output = ""; hasResult = false; failure = nil }
                if includeMeaning { Text(meaning) }
            }
            Text("只傳送上方的詞、勾選的意思與語言至 Supabase 和 Groq。請勿輸入病患或私人資料。")
                .font(.footnote).foregroundStyle(.secondary)
            if !draft.valid { Text(ExampleFailure.invalid.message).font(.footnote) }
            if service.busy {
                ProgressView("正在產生例句…")
            } else {
                Button(output.isEmpty ? String(localized: "產生例句", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "重新產生", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale)) { generate() }
                    .buttonStyle(FillButton(quiet: !output.isEmpty)).disabled(!draft.valid)
                    .accessibilityIdentifier("generate")
            }
        }.paperCard()
        if hasResult {
            VStack(alignment: .leading, spacing: 12) {
                Text("AI 產生，請依課本核對。").font(.footnote.bold()).foregroundStyle(Paper.tint)
                TextField("例句與提示", text: $output, axis: .vertical).lineLimit(2...10)
                Button("加入筆記") {
                    adopt?(draft, output)
                    dismiss()
                }.buttonStyle(FillButton()).disabled(output.clean.isEmpty)
            }.paperCard().disabled(service.busy)
        }
    }

    private func generate() {
        guard generation == nil else { return }
        let request = draft
        failure = nil
        generation = Task {
            defer { generation = nil }
            do {
                let result = try await service.generate(request)
                if !Task.isCancelled, request == draft {
                    output = result
                    hasResult = true
                }
            } catch {
                if !Task.isCancelled { failure = error as? ExampleFailure ?? .offline }
            }
        }
    }
}
