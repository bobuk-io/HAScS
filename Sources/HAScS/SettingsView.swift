import SwiftUI
import HAScSCore

struct SettingsView: View {
    let repository: ConfigurationRepository
    let onSaved: () -> Void
    let onCancel: () -> Void

    @State private var address = ""
    @State private var newToken = ""
    @State private var hasSavedToken = false
    @State private var message: String?
    @State private var isSaving = false
    @State private var language = InterfaceLanguage.selected()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "house.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(.tint)
                    .frame(width: 46, height: 46)
                    .background(.tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Home Assistant").font(.title3.weight(.semibold))
                    Text(L("Connection to your home")).font(.callout).foregroundStyle(.secondary)
                }
            }
            .padding(.bottom, 24)

            Form {
                TextField(text: $address, prompt: Text(verbatim: "https://homeassistant.local:8123")) {
                    Text(L("Server URL"))
                }
                .textContentType(.URL)
                SecureField(text: $newToken, prompt: tokenPrompt) {
                    Text(L("Access token"))
                }
                .textContentType(.password)
                if hasSavedToken {
                    Text(L("Leave this field empty to keep the current token."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Picker(selection: $language) {
                    ForEach(InterfaceLanguage.allCases) { choice in
                        Text(choice.displayName).tag(choice)
                    }
                } label: {
                    Text(L("Language"))
                }
                Text(L("Language changes take effect after restarting HAScS."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .frame(height: hasSavedToken ? 245 : 215)

            Label {
                Text(L("The URL and token are stored in macOS Keychain, not inside the app."))
            } icon: {
                Image(systemName: "lock.shield")
            }
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 20)
                .padding(.top, 4)

            if let message {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
            }
            Spacer(minLength: 20)
            Divider()
            HStack {
                Spacer()
                Button(action: onCancel) { Text(L("Cancel")) }.keyboardShortcut(.cancelAction)
                Button(action: save) { Text(L("Save")) }.keyboardShortcut(.defaultAction).disabled(isSaving)
            }
            .padding(.top, 16)
        }
        .padding(24)
        .frame(width: 540, height: 485)
        .onAppear(perform: load)
        .onDisappear { newToken = "" }
    }

    private var tokenPrompt: Text {
        if hasSavedToken {
            Text(L("Saved in Keychain"))
        } else {
            Text(L("Long-lived access token"))
        }
    }

    private func load() {
        newToken = ""
        message = nil
        do {
            let config = try repository.load()
            address = config.baseURL.absoluteString
            hasSavedToken = true
        } catch ConfigurationError.notFound {
            hasSavedToken = false
        } catch {
            hasSavedToken = false
            message = error.localizedDescription
        }
    }

    private func save() {
        isSaving = true
        defer { isSaving = false }
        do {
            let addressString = address.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let url = URL(string: addressString) else { throw ConfigurationError.invalidURL }
            let token: String
            if newToken.isEmpty && hasSavedToken {
                token = try repository.load().token
            } else {
                token = newToken.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let configuration = try Configuration(baseURL: url, token: token)
            try repository.save(configuration)
            language.save()
            newToken = ""
            message = nil
            onSaved()
        } catch {
            message = error.localizedDescription
        }
    }
}
