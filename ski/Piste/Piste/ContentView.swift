import SwiftUI
import RealityKit

#if os(iOS) || os(macOS)
struct ContentView: View {
    private enum Screen { case ceramic, terrain, chalet, map, fullScale }
    @State private var screen: Screen = .ceramic

    var body: some View {
        switch screen {
        case .ceramic:
            CeramicStudy { screen = .map }
        case .terrain:
            TerrainStudy { screen = .map }
        case .chalet:
            SplatPreview { screen = .map }
        case .fullScale:
            FullScaleLiftView()
                .overlay(alignment: .trailing) {
                    Button { screen = .map } label: {
                        Image(systemName: "map.fill").padding(12)
                    }
                    .background(.regularMaterial, in: Circle()).padding(12)
                    .accessibilityLabel("Return to piste map")
                }
        case .map:
            PenkenGuideView(openFullScale: { screen = .fullScale }, openChalet: { screen = .chalet }, openTerrain: { screen = .terrain }, openCeramic: { screen = .ceramic })
        }
    }
}

struct FullScaleLiftView: View {
    @State private var map = LiftMap()
    @State private var showGuide = false
    private let pine = Color(red: 0.10, green: 0.24, blue: 0.22)

    var body: some View {
        @Bindable var map = map
        ZStack {
            LinearGradient(colors: [Color(red: 0.65, green: 0.75, blue: 0.84), Color(red: 0.88, green: 0.92, blue: 0.94)],
                           startPoint: .top, endPoint: .bottom)
            RealityView { content in
                await map.load(into: &content)
            } placeholder: {
                Color.clear
            }
            .realityViewCameraControls(.none)
            MapGestures(map: map)
                .accessibilityHidden(true)
        }
        .ignoresSafeArea()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            map.resize(width: size.width, height: size.height)
        }
        .overlay(alignment: .top) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Penkenbahn").font(.system(.title, design: .rounded, weight: .bold))
                    Text("Mayrhofen · Zillertal").font(.subheadline)
                }
                .foregroundStyle(pine)
                .padding(.horizontal, 15).padding(.vertical, 9)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 19))
                Spacer()
                Button { showGuide = true } label: {
                    Image(systemName: "info.circle").font(.title3).frame(width: 44, height: 44)
                }
                .background(.regularMaterial, in: Circle())
                .accessibilityLabel("Map controls and credits")
            }
            .padding(.horizontal, 17).padding(.top, 6)
        }
        .overlay(alignment: .bottom) {
            if map.ready {
                VStack(spacing: 8) {
                    Picker("Drag mode", selection: $map.dragMode) {
                        ForEach(MapDragMode.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 164)
                    .background(.regularMaterial, in: Capsule())
                    HStack(spacing: 8) {
                        Button { map.toggleFollow() } label: {
                            Label(map.following ? "Leave cabin" : "Follow cabin", systemImage: "cablecar.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .foregroundStyle(.white)
                        .background(pine, in: Capsule())
                        Button { map.changeSpeed() } label: {
                            Text("\(map.speed)×").monospacedDigit().frame(minWidth: 52)
                        }
                        .accessibilityLabel("Lift speed, \(map.speed) times. Change speed")
                        .background(.regularMaterial, in: Capsule())
                    }
                    HStack(spacing: 3) {
                        ForEach(MapPlace.allCases, id: \.self) { place in
                            Button { map.go(to: place) } label: {
                                Text(place.rawValue).frame(maxWidth: .infinity)
                            }
                            .foregroundStyle(map.place == place ? .white : pine)
                            .background(map.place == place ? pine : .clear, in: Capsule())
                            .accessibilityAddTraits(map.place == place ? .isSelected : [])
                        }
                    }
                    .padding(3).background(.regularMaterial, in: Capsule())
                }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(MapButtonStyle())
                .frame(maxWidth: 350).padding(.horizontal, 20).padding(.bottom, 7)
            }
        }
        .overlay {
            if let failure = map.failure {
                ContentUnavailableView("Map unavailable", systemImage: "mountain.2", description: Text(failure))
            } else if !map.ready {
                ProgressView("Opening Penkenbahn").padding().background(.regularMaterial, in: Capsule())
            }
        }
        .foregroundStyle(pine)
        .sheet(isPresented: $showGuide) {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Explore Penkenbahn").font(.title2.bold())
                    Spacer()
                    Button("Done") { showGuide = false }
                }
                #if os(iOS)
                Text("Drag with one finger to pan. Choose Rotate to orbit with one finger. A two-finger drag always pans, and a pinch zooms.")
                #if targetEnvironment(simulator)
                Text("On your Mac, hold ⌘ and drag up to zoom in or down to zoom out.")
                #endif
                #else
                Text("Drag to pan. Choose Rotate to orbit. Shift-drag or scroll with two fingers to pan in either mode. Hold ⌘ and drag up to zoom in or down to zoom out.")
                #endif
                Text("Follow cabin tracks the nearest gondola. Tap the speed to switch between 1×, 8× and 32×.")
                Divider()
                Text("Terrain by Land Tirol · CC BY 4.0\nLift alignment © OpenStreetMap contributors")
                    .font(.footnote).foregroundStyle(.secondary)
                HStack {
                    Link("Land Tirol", destination: URL(string: "https://data.tirol.gv.at")!)
                    Link("CC BY 4.0", destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!)
                    Link("OpenStreetMap", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                }.font(.footnote)
            }
            .padding(24).frame(maxWidth: 520)
            .presentationDetents([.medium, .large])
        }
    }
}

private struct MapButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}
#else
struct ContentView: View {
    var body: some View { Model3D(named: "PenkenMap") { $0.resizable().aspectRatio(contentMode: .fit) } placeholder: { ProgressView() } }
}
#endif
