import SwiftUI

struct TinetzConnection: View {
    @Bindable var portal: TinetzPortal
    @State private var email = ""
    @State private var password = ""
    @FocusState private var focus: Field?
    private enum Field { case email, password }
    private var valid: Bool {
        !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !password.isEmpty && MeterLink(portal.linkText) != nil
    }

    private func submit() {
        guard valid, !portal.busy else { return }
        focus = nil
        portal.signIn(email: email, password: password)
        password = ""
    }

    var body: some View {
        NavigationStack {
            Form {
                if portal.choices.isEmpty {
                    Section {
                        TextField("Email", text: $email)
                            .textContentType(.username).autocorrectionDisabled().focused($focus, equals: .email)
                            #if os(iOS)
                            .keyboardType(.emailAddress).textInputAutocapitalization(.never)
                            #endif
                            .submitLabel(.next).onSubmit { focus = .password }
                        SecureField("Password", text: $password)
                            .textContentType(.password).focused($focus, equals: .password)
                            .submitLabel(.go).onSubmit(submit)
                    } header: {
                        Label("TINETZ account", systemImage: "person.crop.circle")
                    } footer: {
                        Text("Energy saves your verified login and meter selection in Keychain. With iCloud Passwords & Keychain enabled, each device signs in automatically and downloads its own readings.")
                    }.disabled(portal.busy)
                    Section {
                        if let archive = portal.archive {
                            LabeledContent("Meter", value: "…\(archive.link.meter.uuidString.suffix(8))")
                            LabeledContent("Grid imports", value: archive.seriesName)
                        } else {
                            TextField("Meter link", text: $portal.linkText)
                                .autocorrectionDisabled()
                                #if os(iOS)
                                .keyboardType(.URL).textInputAutocapitalization(.never)
                                #endif
                            Text("Copy the meter page address from Zähler in your TINETZ account.").font(.caption).foregroundStyle(.secondary)
                        }
                    }.disabled(portal.busy)
                    if !portal.busy {
                        Button(action: submit) {
                            Label("Sign in and save", systemImage: "key.fill").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent).controlSize(.large).disabled(!valid)
                        if portal.savedEmail != nil && portal.archive == nil {
                            Button("Use saved Keychain login") { portal.useSaved() }
                        }
                    }
                } else {
                    Section("Choose grid imports") {
                        Text("Select consumption (Bezug or Verbrauch). Einspeisung is electricity sent to the grid.")
                        ForEach(portal.choices) { series in
                            Button { portal.confirm(series) } label: {
                                VStack(alignment: .leading) {
                                    Text(series.title).bold()
                                    if let day = series.values.keys.max(), let wh = series.values[day] {
                                        Text("\(HomeRange.day.title(day)) · \(EnergyText.amount(wh))")
                                    }
                                }
                            }
                        }
                    }
                }
                if portal.busy { ProgressView(portal.status) }
                if let error = portal.error { Text(error).foregroundStyle(.orange) }
                Link("TINETZ account help", destination: URL(string: MeterLink.origin)!)
                    .font(.callout)
            }
            .formStyle(.grouped)
            .navigationTitle("Sign in to TINETZ")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { password = ""; portal.cancel(); portal.presenting = false }
                }
            }
        }
        #if os(macOS)
        .frame(width: 490, height: 565)
        #endif
        .interactiveDismissDisabled()
        .onAppear {
            email = portal.savedEmail ?? ""
            focus = email.isEmpty ? .email : .password
        }
    }
}

struct TinetzSettings: View {
    let portal: TinetzPortal
    @State private var removing = false

    var body: some View {
        Section("Whole home · TINETZ") {
            if let email = portal.savedEmail {
                LabeledContent("Account", value: email)
            }
            if let archive = portal.archive {
                LabeledContent("Meter", value: "…\(archive.link.meter.uuidString.suffix(8)) · \(archive.seriesName)")
                LabeledContent("Local history", value: "\(archive.days.count) days")
                LabeledContent("Last direct sync", value: archive.lastSync?.formatted() ?? "Pending")
                if let note = archive.historyNote { Text(note).font(.caption).foregroundStyle(.secondary) }
                Button("Sync now") { portal.sync() }.disabled(portal.busy)
                Button("Reload 13 months") { portal.sync(full: true) }.disabled(portal.busy)
            }
            Button(portal.savedEmail == nil || portal.needsLogin ? "Sign in to TINETZ" : "Update login") {
                portal.connect()
            }.disabled(portal.busy)
            if portal.busy { ProgressView(portal.status) }
            if let error = portal.error { Text(error).foregroundStyle(.orange) }
            Text("This device connects directly to TINETZ. Meter readings usually arrive the next day. Keychain keeps your login available for automatic updates.")
                .font(.caption).foregroundStyle(.secondary)
            if portal.link != nil || portal.savedEmail != nil {
                Button("Disconnect TINETZ…", role: .destructive) { removing = true }.disabled(portal.busy)
                    .confirmationDialog("Disconnect TINETZ?", isPresented: $removing, titleVisibility: .visible) {
                        Button("Disconnect this device", role: .destructive) { portal.disconnect() }
                        Button("Disconnect and delete shared login", role: .destructive) { portal.disconnect(everywhere: true) }
                    } message: {
                        Text("Both options remove this device’s meter history. Deleting the shared login also stops automatic sign-in on your other devices after Keychain syncs. Socket history is preserved.")
                    }
            }
        }
    }
}
