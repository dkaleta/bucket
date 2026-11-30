import SwiftUI

struct SettingsView: View {
    @State private var apiKey = ""
    @State private var hasSavedKey = false
    @State private var model = RewritePreferences.model
    @State private var prompt = RewritePreferences.prompt
    @State private var status = ""
    @State private var hasError = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Text("OpenAI API key")
                        .gridColumnAlignment(.trailing)
                    HStack {
                        SecureField(hasSavedKey ? "Saved in Keychain" : "Enter an API key", text: $apiKey)
                            .accessibilityLabel("OpenAI API key")
                        if hasSavedKey {
                            Button("Remove Key", action: removeKey)
                        }
                    }
                }
                GridRow {
                    Text("Model")
                    TextField("Model ID", text: $model)
                        .accessibilityLabel("Model")
                }
            }
            .textFieldStyle(.roundedBorder)

            VStack(alignment: .leading, spacing: 6) {
                Text("Rewrite instructions")
                TextEditor(text: $prompt)
                    .accessibilityLabel("Rewrite instructions")
                    .font(.body)
                    .padding(5)
                    .background(.background)
                    .clipShape(.rect(cornerRadius: 5))
                    .overlay {
                        RoundedRectangle(cornerRadius: 5)
                            .strokeBorder(.tertiary)
                    }
            }

            HStack {
                Text(status)
                    .foregroundStyle(hasError ? Color.red : Color.secondary)
                    .accessibilityAddTraits(.updatesFrequently)
                Spacer()
                Button("Save Settings", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                              prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .onAppear {
            do {
                hasSavedKey = try APIKeychain.hasKey()
            } catch {
                showError(error)
            }
        }
    }

    private func save() {
        do {
            let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if !key.isEmpty {
                try APIKeychain.save(key)
                hasSavedKey = true
                apiKey = ""
            }
            model = model.trimmingCharacters(in: .whitespacesAndNewlines)
            RewritePreferences.model = model
            RewritePreferences.prompt = prompt
            status = "Settings saved."
            hasError = false
        } catch {
            showError(error)
        }
    }

    private func removeKey() {
        do {
            try APIKeychain.remove()
            hasSavedKey = false
            apiKey = ""
            status = "API key removed."
            hasError = false
        } catch {
            showError(error)
        }
    }

    private func showError(_ error: Error) {
        status = error.localizedDescription
        hasError = true
    }
}
