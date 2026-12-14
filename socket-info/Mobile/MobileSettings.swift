#if os(iOS)
import SwiftData
import SwiftUI


struct MobileSettings: View {
    let data: MobileData
    @Environment(\.modelContext) private var context
    @AppStorage("receiveEnergy") private var receive = true
    @AppStorage("priceEURPerKWh") private var price = ""
    @State private var confirmClear = false
    @State private var clearError: String?
    var body: some View {
        @Bindable var socket = data.socket
        Form {
            TinetzSettings(portal: data.portal)
            Section {
                Toggle("Receive socket history from Mac", isOn: $receive).onChange(of: receive) { if receive { data.share.receive() } }
                if receive {
                    Text(data.share.failure ?? data.share.status).foregroundStyle(.secondary)
                    if let stamp = data.share.updated { LabeledContent("Mac update", value: stamp.formatted()) }
                    Button("Check for updates") { data.share.receive() }
                } else if data.share.snapshot != nil {
                    Button("Clear downloaded copy", role: .destructive) { confirmClear = true }
                }
                if let clearError { Text(clearError).foregroundStyle(.orange) }
            } header: { Text("Socket backup · iCloud") } footer: {
                Text("The Mac can share saved Eve samples and your electricity rate. A paired socket takes priority. TINETZ updates independently.")
            }
            Section("Eve socket") {
                if socket.paired {
                    LabeledContent("Firmware", value: socket.firmware)
                    LabeledContent("Status", value: socket.summary)
                    Button("Read history") { Task { await socket.run(pair: false, context: context) } }.disabled(socket.busy)
                } else {
                    Text("In Apple Home, open the socket settings and turn on pairing mode. Use the temporary code here. Keep the existing pairing on your Mac.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    SecureField("Secondary pairing code", text: $socket.code).keyboardType(.numberPad)
                    Button("Pair this device") { Task { await socket.run(pair: true, context: context) } }
                        .disabled(socket.busy || socket.code.isEmpty)
                }
                if socket.busy { ProgressView(socket.summary) }
                if socket.summary == "Diagnostic stopped" { Text(socket.lines.last ?? socket.summary).foregroundStyle(.orange).font(.footnote) }
                NavigationLink("Diagnostics") {
                    List {
                        Text(socket.summary).font(.headline)
                        ForEach(socket.lines.indices, id: \.self) { Text(socket.lines[$0]).font(.caption.monospaced()).textSelection(.enabled) }
                    }.navigationTitle("Diagnostics")
                }
            }
            Section {
                TextField("Override in EUR/kWh", text: $price).keyboardType(.decimalPad)
                if let rate = ElectricityPrice.configured(price.isEmpty ? data.share.snapshot?.price ?? "" : price) {
                    LabeledContent("Applied rate", value: rate.eurosPerKWh.formatted(.number.precision(.fractionLength(0...6))) + " €/kWh")
                } else { Text("Enter a nonnegative price.").foregroundStyle(.orange) }
            } header: { Text("Electricity price") } footer: {
                Text("Leave blank for the Mac rate or the Aschau estimate. Estimated costs exclude fixed fees.")
            }
        }
        .navigationTitle("Settings")
        .confirmationDialog("Clear the Mac readings on this device?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear downloaded copy", role: .destructive) {
                do { try data.share.clear() } catch { clearError = error.localizedDescription }
            }
        }
    }
}
#endif
