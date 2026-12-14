import SwiftUI

/// Retro editorial cover for a dish: three palette colours, a short display title and an isolated illustration.
struct RecipePoster {
    /// Display title, with a line break where the cover should break it.
    let title: String
    let background: Color
    let foreground: Color
    let accent: Color
    let illustration: ImageResource
}

/// A poster with its recipe. Hardcoded while the look is being prototyped; a palette and image engine
/// would produce these later.
struct PosterDish: Identifiable, Hashable {
    let poster: RecipePoster
    let record: RecipeRecord
    var id: UUID { record.id }

    static func == (lhs: PosterDish, rhs: PosterDish) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    private init(_ title: String, name: String, summary: String, minutes: Int, colors: (UInt32, UInt32, UInt32),
                 illustration: ImageResource, ingredients: KeyValuePairs<String, String>, steps: [String]) {
        poster = RecipePoster(title: title, background: Color(hex: colors.0), foreground: Color(hex: colors.1),
                              accent: Color(hex: colors.2), illustration: illustration)
        let foods = ingredients.map { PantryFood(name: $0.key, quantity: $0.value, useSoon: false) }
        record = RecipeRecord(
            id: UUID(),
            idea: RecipeIdea(name: name, summary: summary, minutes: minutes, pantryNames: foods.map(\.name), extras: []),
            foods: foods,
            method: RecipeMethod(amounts: foods.map(\.quantity), steps: steps)
        )
    }

    static let samples: [PosterDish] = [
        PosterDish(
            "Curry\nRamen", name: "Coconut Curry Beef Ramen",
            summary: "Ramen noodles in a creamy Thai red curry broth with browned beef, jammy eggs and lime.",
            minutes: 25, colors: (0xFFF0D9, 0x920C26, 0xF34C14), illustration: .ramenPoster,
            ingredients: [
                "ramen noodles": "2 portions of", "beef mince": "250 g", "eggs": "2",
                "beef broth": "500 ml", "coconut milk": "200 ml", "Thai red curry paste": "1–1½ tbsp",
                "garlic cloves": "2", "grated ginger": "1 tsp", "soy sauce": "1 tbsp",
                "fish sauce (optional)": "½ tsp", "lime": "1", "bok choy or a handful of spinach": "1 small",
                "sliced spring onions": "Some", "chili oil": "A drizzle of", "neutral oil": "A little"
            ],
            steps: [
                "Boil the eggs for about 7 minutes. Cool in cold water, then peel and halve.",
                "Heat a little neutral oil in a pan. Brown the beef mince, breaking it up as it cooks. Stir in 1 tsp soy sauce and set aside.",
                "Heat a little neutral oil in a saucepan. Mince the garlic and cook it with the ginger for 30 seconds. Stir in the curry paste and cook for another 30 seconds.",
                "Add the beef broth and coconut milk. Simmer gently for 6–8 minutes, then season with the remaining soy sauce, fish sauce if using, and lime juice to taste.",
                "Cook the noodles separately according to the package. Add the sliced bok choy or spinach for the last minute, then drain.",
                "Divide the noodles and greens between two bowls. Pour over the broth, add the beef and eggs, and finish with sliced spring onions and chili oil."
            ]
        ),
        PosterDish(
            "Linguine\nal Pesto", name: "Linguine al Pesto",
            summary: "Silky linguine tossed in a bright basil pesto with pine nuts and parmesan.",
            minutes: 20, colors: (0xF1F0D8, 0x234C35, 0xA8BC42), illustration: .pestoPoster,
            ingredients: ["Linguine": "200 g", "Basil": "2 large bunches", "Pine nuts": "30 g", "Parmesan": "40 g",
                          "Garlic": "1 clove", "Olive oil": "80 ml"],
            steps: [
                "Toast the pine nuts in a dry pan until golden.",
                "Blend the basil, garlic, most of the pine nuts and the parmesan, pouring in the oil until smooth. Season.",
                "Boil the linguine in well-salted water until al dente, keeping a cup of the cooking water.",
                "Toss the pasta with the pesto off the heat, loosening it with splashes of the cooking water.",
                "Serve with the remaining pine nuts, basil leaves and parmesan shavings."
            ]
        ),
        PosterDish(
            "Carne Asada\nTacos", name: "Carne Asada Tacos",
            summary: "Charred steak in warm corn tortillas with onion, cilantro and a squeeze of lime.",
            minutes: 30, colors: (0xFFF0D1, 0x9F321C, 0xF6B822), illustration: .tacosPoster,
            ingredients: ["Skirt steak": "350 g", "Corn tortillas": "6", "White onion": "½", "Cilantro": "1 small bunch",
                          "Limes": "2", "Red salsa": "4 tbsp"],
            steps: [
                "Rub the steak with salt, pepper and the juice of one lime and leave it for 10 minutes.",
                "Cook it in a very hot pan for 3 minutes a side, then rest it for 5 minutes.",
                "Warm the tortillas in the dry pan until soft and lightly blistered.",
                "Slice the steak thinly across the grain and finely dice the onion.",
                "Fill the tortillas with steak, onion, cilantro and salsa, and serve with lime wedges."
            ]
        ),
        PosterDish(
            "Blueberry\nPancakes", name: "Blueberry Pancakes",
            summary: "A tall, fluffy stack with butter, fresh blueberries and plenty of maple syrup.",
            minutes: 25, colors: (0xF1E7F5, 0x48266B, 0xB48BD6), illustration: .pancakesPoster,
            ingredients: ["Flour": "200 g", "Baking powder": "2 tsp", "Milk": "250 ml", "Egg": "1",
                          "Butter": "40 g", "Blueberries": "150 g", "Maple syrup": "to serve"],
            steps: [
                "Whisk the flour, baking powder and a pinch of salt in a bowl.",
                "Melt half the butter and whisk it into the milk and egg, then stir into the flour until just combined.",
                "Fry ladlefuls in a lightly buttered pan over medium heat until bubbles appear, then flip and cook 1 minute more.",
                "Stack the pancakes and top with the remaining butter and the blueberries.",
                "Pour over the maple syrup."
            ]
        ),
        PosterDish(
            "Greek\nSalad", name: "Greek Salad",
            summary: "Ripe tomatoes, crisp cucumber and olives under a slab of feta with oregano.",
            minutes: 10, colors: (0xE8EFF5, 0x174A83, 0xE9B83E), illustration: .saladPoster,
            ingredients: ["Tomatoes": "4", "Cucumber": "1", "Red onion": "½", "Kalamata olives": "12",
                          "Feta": "200 g", "Olive oil": "3 tbsp", "Dried oregano": "1 tsp"],
            steps: [
                "Cut the tomatoes into wedges and the cucumber into thick half-moons.",
                "Slice the onion into thin rings and soak them in cold water for 5 minutes.",
                "Toss the vegetables and olives with the oil and a pinch of salt.",
                "Lay the feta on top and finish with oregano and a little more oil."
            ]
        )
    ]
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
