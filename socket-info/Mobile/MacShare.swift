#if os(macOS)
import SwiftUI

struct MacSharingSettings: View {
    @AppStorage("publishEnergy") var enabled = true
    let share: EnergyShare
    let send: () -> Void
    var body: some View {
        Section("Apple devices") {
            Toggle("Share socket history through iCloud", isOn: $enabled)
            Text("Share encrypted Eve samples and your electricity rate. Each device signs in to TINETZ independently using Keychain. Turning this off removes the cloud update. Downloaded copies remain on other devices.")
                .font(.caption).foregroundStyle(.secondary)
            if enabled {
                LabeledContent("Status", value: share.failure ?? share.status)
                Button("Send current readings", action: send)
            }
        }
        .onChange(of: enabled) { enabled ? send() : share.pause() }
    }
}
#endif
