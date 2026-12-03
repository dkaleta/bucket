import SwiftUI

struct RecipeDetailView: View {
    let recipe: RecipeDetailViewModel
    var poster: RecipePoster?

    /// Ingredients ticked off while cooking, by position in the list. Not saved.
    @State private var checked: Set<Int> = []

    private var ink: Color { poster?.foreground ?? KitchenTheme.ink }
    private var paper: Color { poster?.background ?? KitchenTheme.paper }
    private var muted: Color { poster?.foreground.opacity(0.78) ?? KitchenTheme.muted }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let poster {
                    RecipePosterCover(poster: poster)
                        .accessibilityElement()
                        .accessibilityLabel(recipe.name)
                        .accessibilityAddTraits(.isHeader)
                    Text(recipe.summary)
                        .font(.title3.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    RecipePhoto(recipe: recipe, height: 230)
                        .clipShape(.rect(cornerRadius: 20))
                    KitchenHeading(title: Text(recipe.name), subtitle: recipe.summary)
                }

                HStack(spacing: 18) {
                    Label("\(recipe.minutes) min", systemImage: "clock")
                    Label("2 servings", systemImage: "person.2")
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(muted)

                if let method = recipe.record.method {
                    VStack(alignment: .leading, spacing: 0) {
                        sectionTitle("Ingredients")
                            .padding(.bottom, 8)
                        let names = recipe.record.foods.map(\.name) + recipe.record.idea.extras
                        ForEach(Array(names.enumerated()), id: \.offset) { index, name in
                            let onHand = index < recipe.record.foods.count
                            let done = checked.contains(index)
                            Button {
                                checked.formSymmetricDifference([index])
                            } label: {
                                Label("\(method.amounts[index]) \(name)\(onHand ? "" : " · to buy")",
                                      systemImage: done ? "checkmark.circle.fill" : "circle")
                                    .font(.body)
                                    .opacity(done ? 0.55 : 1)
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(done ? .isSelected : [])
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        sectionTitle("Method")
                        ForEach(Array(method.steps.enumerated()), id: \.offset) { index, step in
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text("\(index + 1).")
                                    .font(.body.weight(.semibold))
                                Text(step)
                                    .font(.body)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                } else if let error = recipe.methodError {
                    Text(error)
                    Button("Retry recipe") { Task { await recipe.loadMethod() } }
                } else {
                    ProgressView("Writing your recipe…").padding(.vertical)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
            .padding(.top, poster == nil ? 24 : 0)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .onAppear { Task { await recipe.loadMethod() } }
        .foregroundStyle(ink)
        .tint(ink)
        .background(paper.ignoresSafeArea())
        #if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        #endif
    }

    @ViewBuilder private func sectionTitle(_ title: String) -> some View {
        if poster != nil {
            Text(title.uppercased())
                .font(.tanker(size: 30, relativeTo: .title2))
                .accessibilityLabel(title)
                .accessibilityAddTraits(.isHeader)
        } else {
            Text(title)
                .font(.system(.title2, design: .serif, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// Oversized title above the dish, which sits on a disc of the accent colour.
struct RecipePosterCover: View {
    let poster: RecipePoster

    var body: some View {
        VStack(spacing: 10) {
            Text(poster.title.uppercased())
                .font(.posterTitle)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .foregroundStyle(poster.foreground)

            ZStack(alignment: .bottom) {
                Circle()
                    .fill(poster.accent)
                    .scaleEffect(0.76, anchor: .top)
                Image(poster.illustration)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(0.92, anchor: .bottom)
            }
            .aspectRatio(1, contentMode: .fit)
        }
    }
}

/// Stands in for the network services where every recipe is already complete.
nonisolated struct OfflineKitchen: RecipeGenerating, ImageGenerating {
    func ideas(for foods: [PantryFood], previous: [String]) async throws -> [RecipeIdea] { [] }
    func method(for recipe: RecipeRecord) async throws -> RecipeMethod { throw KitchenError("This recipe has no method.") }
    func generate(prompt: String, transparent: Bool, maxPixels: Int) async throws -> Data { Data() }
}

#Preview("Ramen poster") {
    let dish = PosterDish.samples[0]
    NavigationStack {
        Color.clear.navigationDestination(isPresented: .constant(true)) {
            RecipeDetailView(recipe: RecipeDetailViewModel(record: dish.record, generator: OfflineKitchen(),
                                                           images: OfflineKitchen(), didUpdate: {}),
                             poster: dish.poster)
        }
    }
}
