#if os(iOS)
import SwiftUI
import SwiftData

@main struct EnergyApp: App {
    private let store = Result {
        try ModelContainer(for: EnergyMeasurement.self, HistoryPosition.self,
                           configurations: ModelConfiguration(cloudKitDatabase: .none))
    }
    var body: some Scene {
        WindowGroup {
            switch store {
            case .success(let container): MobileRoot().modelContainer(container)
            case .failure(let error):
                ContentUnavailableView("Couldn’t open energy history", systemImage: "externaldrive.badge.exclamationmark",
                                       description: Text(error.localizedDescription))
            }
        }
    }
}

enum EnergyTab { case home, socket, settings }

@Observable @MainActor final class MobileData {
    let share = EnergyShare()
    let socket = DashboardViewModel()
    let portal = TinetzPortal()
    var tab = EnergyTab.home
    var syncing = false
    var usesMacSocket: Bool { !socket.paired && !share.rows.isEmpty }
    var rows: [EnergyMeasurement] { usesMacSocket ? share.rows : socket.rows }
    var buckets: [ChartRange: [EnergyBucket]] { usesMacSocket ? share.buckets : socket.buckets }
    var archive: HouseholdArchive? { portal.archive }
    var hasDirectSources: Bool { socket.paired || portal.archive != nil }
    var busy: Bool { syncing || portal.busy || socket.busy }

    func connectMeter() { portal.connect() }

    func refresh(context: ModelContext, receive: Bool) async {
        guard !syncing else { return }
        syncing = true
        defer { syncing = false }
        if receive { share.receive() }
        if !portal.presenting { portal.sync() }
        if socket.paired { await socket.run(pair: false, context: context) }
    }
}

struct MobileRoot: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @State private var data = MobileData()
    @AppStorage("receiveEnergy") private var receive = true
    @AppStorage("priceEURPerKWh") private var override = ""
    @State private var ready = false

    var body: some View {
        @Bindable var data = data
        @Bindable var portal = data.portal
        let price = ElectricityPrice.configured(override.isEmpty ? data.share.snapshot?.price ?? "" : override)
        TabView(selection: $data.tab) {
            Tab("Home", systemImage: "house.fill", value: EnergyTab.home) {
                NavigationStack { MobileHome(data: data, price: price) }
            }
            Tab("Socket", systemImage: "powerplug.fill", value: EnergyTab.socket) {
                NavigationStack { MobileSocket(data: data, price: price) }
            }
            Tab("Settings", systemImage: "gearshape.fill", value: EnergyTab.settings) {
                NavigationStack { MobileSettings(data: data) }
            }
        }
        .tint(.energy)
        .sheet(isPresented: $portal.presenting) { TinetzConnection(portal: portal) }
        .task {
            if receive { data.share.receive() }
            do { try data.socket.refresh(context) } catch { data.socket.failure(error) }
            if data.portal.link == nil, let prior = data.share.snapshot?.archive {
                data.portal.linkText = prior.link.url.absoluteString
            }
            data.portal.sync()
            await data.socket.prepare(context)
            ready = true
        }
        .task(id: data.socket.routeIssue != nil) { await data.socket.reconnect(context) }
        .task(id: phase) {
            guard phase == .active else { return }
            if ready { await data.refresh(context: context, receive: receive) }
            // Keychain and the encrypted update may arrive in either order.
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                data.portal.checkLoginChange()
                if receive { data.share.receive() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSUbiquitousKeyValueStore.didChangeExternallyNotification)) { _ in
            if receive { data.share.receive() }
        }
    }
}

extension Color {
    static let energy = Color(red: 0.27, green: 0.37, blue: 0.97)
    static let socket = Color(red: 0.0, green: 0.64, blue: 0.58)
    static let mintLight = Color(red: 0.40, green: 0.98, blue: 0.84)
}

extension View {
    func panel() -> some View {
        self.padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 23))
    }
}

struct EnergyScreen<Content: View>: View {
    @Environment(\.modelContext) private var context
    @AppStorage("receiveEnergy") private var receive = true
    let title: String
    let data: MobileData
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16, content: content)
                .frame(maxWidth: 690).padding(.horizontal, 16).padding(.vertical, 8)
                .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(title)
        .refreshable { await data.refresh(context: context, receive: receive) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if data.busy { ProgressView() }
                else {
                    Button("Refresh", systemImage: "arrow.clockwise") {
                        Task { await data.refresh(context: context, receive: receive) }
                    }
                }
            }
        }
    }
}

func mobileAmount(_ wh: Double) -> String {
    if abs(wh) < 1000 { return EnergyText.amount(wh) }
    return (wh / 1000).formatted(.number.precision(.fractionLength(0...3))) + " kWh"
}

struct EnergyHero<Content: View>: View {
    let title: String
    let symbol: String
    let amount: String
    let secondary: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(Color.mintLight)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) { figure; subtitle }
                VStack(alignment: .leading, spacing: 5) { figure; subtitle }
            }
            content()
        }
        .monospacedDigit().foregroundStyle(.white)
        .padding(21).frame(maxWidth: .infinity, alignment: .leading)
        .background {
            LinearGradient(colors: [Color(red: 0.08, green: 0.13, blue: 0.31),
                                    Color(red: 0.14, green: 0.22, blue: 0.52)], startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay(alignment: .topTrailing) {
                Image(systemName: symbol).font(.system(size: 135, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.045)).rotationEffect(.degrees(-12)).offset(x: 24, y: -14)
                    .accessibilityHidden(true)
            }.clipShape(.rect(cornerRadius: 26))
        }
    }
    private var figure: some View {
        Text(amount).font(.system(.largeTitle, design: .rounded, weight: .bold)).minimumScaleFactor(0.68).lineLimit(1)
            .contentTransition(.numericText())
    }
    private var subtitle: some View { Text(secondary).font(.headline).foregroundStyle(.white.opacity(0.8)) }
}
#endif
