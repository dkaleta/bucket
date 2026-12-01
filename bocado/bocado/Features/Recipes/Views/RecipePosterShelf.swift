import SwiftUI

/// The Recipes tab: one poster per page, with the page colours blending as you swipe between dishes.
struct RecipePosterShelf: View {
    private let dishes = PosterDish.samples

    /// Scroll position in pages, so 1.5 is halfway between the second and third dish.
    @State private var progress: CGFloat = 0
    @State private var opened: PosterDish?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(dishes) { dish in
                        page(dish).containerRelativeFrame(.horizontal)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollIndicators(.hidden)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.containerSize.width > 0 ? geometry.contentOffset.x / geometry.containerSize.width : 0
            } action: { _, pages in
                progress = pages
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                Text("bocado")
                    .font(.tanker(size: 26, relativeTo: .title2))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 8)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { dots }
            .foregroundStyle(blended(\.foreground))
            .background(blended(\.background).ignoresSafeArea())
            #if !os(macOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
            .navigationDestination(item: $opened) { dish in
                RecipeDetailView(
                    recipe: RecipeDetailViewModel(record: dish.record, generator: OfflineKitchen(),
                                                  images: OfflineKitchen(), didUpdate: {}),
                    poster: dish.poster
                )
            }
        }
    }

    private func page(_ dish: PosterDish) -> some View {
        Button {
            opened = dish
        } label: {
            VStack(spacing: 18) {
                RecipePosterCover(poster: dish.poster)
                    .frame(maxHeight: .infinity)
                    .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                        content
                            .blur(radius: reduceMotion ? 0 : abs(phase.value) * 18)
                            .scaleEffect(reduceMotion ? 1 : 1 - abs(phase.value) * 0.18)
                            .opacity(1 - abs(phase.value) * 0.7)
                    }

                VStack(alignment: .leading, spacing: 14) {
                    Text(dish.record.idea.summary)
                        .font(.title3.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Label("\(dish.record.idea.minutes) min", systemImage: "clock")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        HStack(spacing: 8) {
                            Text("View recipe")
                            Image(systemName: "arrow.right")
                        }
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 18)
                            .frame(minHeight: 44)
                            .foregroundStyle(dish.poster.background)
                            .background(dish.poster.foreground, in: Capsule())
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                    content
                        .offset(x: reduceMotion ? 0 : phase.value * 70)
                        .blur(radius: reduceMotion ? 0 : abs(phase.value) * 8)
                        .opacity(1 - abs(phase.value))
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .foregroundStyle(dish.poster.foreground)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(dish.record.idea.name). \(dish.record.idea.summary) \(dish.record.idea.minutes) minutes.")
        .accessibilityHint("Open the full recipe")
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(dishes.indices, id: \.self) { index in
                let near = max(0, 1 - abs(progress - CGFloat(index)))
                Capsule()
                    .frame(width: 7 + 15 * near, height: 7)
                    .opacity(0.3 + 0.7 * near)
            }
        }
        .padding(.vertical, 12)
        .accessibilityRepresentation {
            Text("Recipe \(Int(progress.rounded()) + 1) of \(dishes.count)")
        }
    }

    /// The colour at the current scroll position, mixed from the two dishes it sits between.
    private func blended(_ color: KeyPath<RecipePoster, Color>) -> Color {
        let position = min(max(progress, 0), CGFloat(dishes.count - 1))
        let index = Int(position)
        let next = min(index + 1, dishes.count - 1)
        return dishes[index].poster[keyPath: color]
            .mix(with: dishes[next].poster[keyPath: color], by: position - CGFloat(index))
    }
}

#Preview("Poster shelf") {
    TabView {
        Tab("Recipes", systemImage: "book") { RecipePosterShelf() }
        Tab("Pantry", systemImage: "basket") { Color.white }
    }
}
