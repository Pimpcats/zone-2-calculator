// Portions for one person. The menu sums the displayed rounded components.
// Shake estimates assume 100 kcal of powder per 20 g of protein.
struct FuelPart {
    let name: String
    let kcal: Int
    let protein: Int
    let instructions: String
    let ingredients: [String]

    init(_ name: String, _ kcal: Int, _ protein: Int, _ instructions: String, ingredients: [String] = []) {
        self.name = name
        self.kcal = kcal
        self.protein = protein
        self.instructions = instructions
        self.ingredients = ingredients
    }
}

struct FuelMeal {
    let name: String
    let parts: [FuelPart]
    var kcal: Int { parts.reduce(0) { $0 + $1.kcal } }
    var protein: Int { parts.reduce(0) { $0 + $1.protein } }

    static func breakfast(eggs: Int, side: FuelPart) -> FuelMeal {
        let scramble = FuelPart("Eggs & cottage cheese", eggs == 2 ? 260 : 330, eggs == 2 ? 30 : 36,
            "Scramble \(eggs) eggs with 3 tbsp egg whites until firm. Serve with ½ cup 2% cottage cheese.")
        let drink = FuelPart("Milk shake", 180, 33,
            "Blend 1 cup of 0% high-protein milk with enough powder for 20 g of protein. The milk adds 13 g.")
        return FuelMeal(name: "Eggs + " + side.name.lowercased(), parts: [scramble, side, drink])
    }

    static func lunch(_ name: String, _ kcal: Int, _ protein: Int, _ ingredients: [String], _ steps: String) -> FuelMeal {
        let food = FuelPart("Main dish", kcal, protein, steps, ingredients: ingredients)
        let drink = FuelPart("Lunch shake", 100, 20, "Mix one portion of powder with water for 20 g of protein.")
        return FuelMeal(name: name, parts: [food, drink])
    }
}

struct FuelGrocery: Identifiable {
    enum Aisle: String, CaseIterable {
        case protein = "Protein & dairy"
        case produce = "Fruit & vegetables"
        case pantry = "Grains & pantry"
    }
    let id: String
    let aisle: Aisle
    let name: String
    let amount: String

    init(_ id: String, _ aisle: Aisle, _ name: String, _ amount: String) {
        self.id = id
        self.aisle = aisle
        self.name = name
        self.amount = amount
    }
}

struct FuelWeek {
    let title: String
    let prep: String
    let breakfasts: [FuelMeal]
    let lunches: [FuelMeal]
    let groceries: [FuelGrocery]
}

enum FuelMenu {
    static let days = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
    static let weeks = [week1, week2, week3, week4]

    // The routine counts weeks from one, days from zero (Monday).
    static func lunchName(week: Int, day: Int) -> String {
        weeks[min(max(week, 1), weeks.count) - 1].lunches[min(max(day, 0), days.count - 1)].name
    }

    private static let week1 = FuelWeek(
        title: "Tacos & wraps",
        prep: "Brown the turkey in a nonstick skillet. Dice and cook the chicken separately. Portion the rice and beans.",
        breakfasts: [
            .breakfast(eggs: 2, side: FuelPart("Berry toast", 400, 14,
                "Spread 1 tbsp peanut butter on 2 slices of whole-wheat toast. Serve with 1 cup blueberries and 1 orange.")),
            .breakfast(eggs: 3, side: FuelPart("Banana toast", 375, 12,
                "Top 2 slices of whole-wheat toast with 1½ tsp peanut butter and 1 sliced banana. Add 1 orange.")),
        ],
        lunches: [
            .lunch("BBQ chicken wrap", 730, 50,
                ["4 oz raw chicken", "1 protein wrap", "1 cup shredded cabbage", "2 tbsp salsa", "1 oz mozzarella", "1 oz Doritos Protein BBQ", "80 g avocado", "1 apple"],
                "Fill the warm wrap with sliced cooked chicken, salsa and cheese. Toss cabbage with diced avocado. Serve with the chips and apple."),
            .lunch("Turkey street tacos", 700, 45,
                ["5 oz raw ground turkey", "3 corn tortillas", "1 cup shredded cabbage", "½ cup black beans", "3 tbsp salsa", "80 g avocado", "½ cup corn"],
                "Brown turkey. Warm the tortillas and fill with meat, slaw and salsa. Mix beans, corn and diced avocado for a side."),
            .lunch("Chicken quesadillas", 780, 55,
                ["6 oz raw chicken", "4 corn tortillas", "1 oz mozzarella", "½ cup black beans", "3 tbsp salsa", "2 tsp olive oil", "75 g avocado"],
                "Divide diced cooked chicken and cheese between two tortilla pairs. Crisp both sides in oil. Serve with beans, avocado and salsa."),
            .lunch("Turkey rice skillet", 685, 39,
                ["5 oz raw ground turkey", "1½ cups brown rice", "1 cup bell pepper strips", "½ cup corn", "3 tbsp salsa", "1 tsp olive oil"],
                "Soften the peppers in oil and brown the turkey. Stir in rice, corn and salsa. Cover and heat through."),
            .lunch("Black bean tostadas", 730, 50,
                ["5 oz raw chicken", "3 corn tortillas", "¾ cup black beans", "1 cup shredded cabbage", "3 tbsp salsa", "80 g avocado", "¾ cup corn"],
                "Crisp tortillas in a dry pan. Mash the beans and spread on top. Add cooked chicken and slaw. Serve with corn, salsa and avocado."),
            .lunch("Stuffed sweet potato", 695, 44,
                ["4 oz raw ground turkey", "300 g sweet potato", "½ cup black beans", "1 oz mozzarella", "3 tbsp salsa", "1 cup shredded cabbage", "1 tsp olive oil"],
                "Fill the split baked potato with browned turkey and beans. Melt cheese on top and add salsa. Toss the slaw with oil and serve alongside."),
            .lunch("Chicken taco salad", 710, 45,
                ["5 oz raw chicken", "2 cups shredded cabbage", "1 cup brown rice", "¾ cup corn", "80 g avocado", "2 tbsp salsa", "½ oz Doritos Protein BBQ"],
                "Layer the slaw with cooked chicken, rice, corn and avocado. Spoon on salsa and crush the measured chips over the salad."),
        ],
        groceries: [
            FuelGrocery("pow", .protein, "Protein powder", "14 portions"),
            FuelGrocery("milk", .protein, "0% high-protein milk", "7 cups"),
            FuelGrocery("cot", .protein, "2% cottage cheese", "3½ cups"),
            FuelGrocery("tu", .protein, "93% lean ground turkey, raw", "14 oz"),
            FuelGrocery("bean", .protein, "Black beans", "2¼ cups"),
            FuelGrocery("ch", .protein, "Chicken drumstick medallions, raw", "20 oz"),
            FuelGrocery("egg", .protein, "Eggs", "17"),
            FuelGrocery("ew", .protein, "Liquid egg whites", "21 tbsp"),
            FuelGrocery("moz", .protein, "Part-skim mozzarella", "3 oz"),
            FuelGrocery("apple", .produce, "Apples", "1"),
            FuelGrocery("av", .produce, "Avocado", "395 g"),
            FuelGrocery("banana", .produce, "Bananas", "3"),
            FuelGrocery("pep", .produce, "Bell pepper strips", "1 cup"),
            FuelGrocery("blu", .produce, "Blueberries", "4 cups"),
            FuelGrocery("corn", .produce, "Corn", "2½ cups"),
            FuelGrocery("orange", .produce, "Oranges", "7"),
            FuelGrocery("slaw", .produce, "Shredded cabbage", "6 cups"),
            FuelGrocery("swp", .produce, "Sweet potatoes", "300 g"),
            FuelGrocery("chips", .pantry, "Doritos Protein BBQ", "1½ oz"),
            FuelGrocery("wrap", .pantry, "Simple Truth protein wraps", "1"),
            FuelGrocery("brown", .pantry, "Brown rice, cooked", "2½ cups"),
            FuelGrocery("tort", .pantry, "Corn tortillas (6-inch)", "10"),
            FuelGrocery("oil", .pantry, "Olive oil", "4 tsp"),
            FuelGrocery("pb", .pantry, "Peanut butter", "5½ tbsp"),
            FuelGrocery("salsa", .pantry, "Salsa", "19 tbsp"),
            FuelGrocery("bread", .pantry, "Whole-wheat bread", "14 slices"),
        ]
    )

    private static let week2 = FuelWeek(
        title: "Lemon & herbs",
        prep: "Cook quinoa and pasta separately. Bake potatoes until tender. Chop the vegetables as you need them.",
        breakfasts: [
            .breakfast(eggs: 2, side: FuelPart("Strawberry toast", 435, 15,
                "Top 2 slices of whole-wheat toast with 1 cup sliced strawberries and ¾ oz chopped almonds. Add 1 cup grapes.")),
            .breakfast(eggs: 3, side: FuelPart("Tomato pita", 400, 11,
                "Fill 1 whole-wheat pita with 3 tbsp hummus, ½ cup tomatoes and ½ cup cucumber. Serve with 1 cup grapes.")),
        ],
        lunches: [
            .lunch("Lemon chicken quinoa", 745, 51,
                ["6 oz raw chicken", "1½ cups quinoa", "1 cup cucumber", "1 cup cherry tomatoes", "1 oz feta", "2 tbsp lemon juice", "3 tsp olive oil"],
                "Whisk lemon juice with oil. Toss through the quinoa with chopped cucumber and tomatoes. Add cooked chicken and feta."),
            .lunch("Turkey hummus pita", 690, 46,
                ["5 oz raw ground turkey", "1 whole-wheat pita", "3 tbsp hummus", "1 cup cucumber", "1 cup cherry tomatoes", "½ cup chickpeas", "1 tsp olive oil"],
                "Brown the turkey in oil. Fill a warm pita with hummus and turkey. Serve the chickpeas, cucumber and tomatoes alongside."),
            .lunch("Chicken pasta salad", 730, 49,
                ["5 oz raw chicken", "2 cups whole-wheat pasta", "1 cup cherry tomatoes", "2 cups baby spinach", "1 oz feta", "2 tbsp lemon juice", "3 tsp olive oil"],
                "Toss the cooked chicken and pasta with tomatoes and spinach. Dress with olive oil and lemon juice. Crumble feta over the top."),
            .lunch("Turkey pepper potatoes", 695, 46,
                ["6 oz raw ground turkey", "280 g baked potato", "1 cup bell pepper strips", "1 cup green beans", "2 tsp olive oil", "½ oz feta"],
                "Brown turkey with pepper strips in oil. Add diced baked potato and green beans. Heat through and finish with crumbled feta."),
            .lunch("Hummus chicken plate", 705, 47,
                ["5 oz raw chicken", "1 whole-wheat pita", "4 tbsp hummus", "½ cup chickpeas", "1 cup cucumber", "1 cup cherry tomatoes", "2 tsp olive oil", "1 tbsp lemon juice"],
                "Slice the cooked chicken and warm the pita. Toss the vegetables and chickpeas with lemon and oil. Serve with the hummus."),
            .lunch("Turkey feta bowl", 705, 47,
                ["5 oz raw ground turkey", "1½ cups quinoa", "2 cups baby spinach", "1 cup cherry tomatoes", "1 oz feta", "1 tbsp balsamic vinegar", "1 tsp olive oil"],
                "Brown turkey in oil and wilt the spinach in the same pan. Spoon over quinoa. Top with tomatoes, feta and balsamic."),
            .lunch("Chicken & lemon potatoes", 770, 54,
                ["4 oz raw chicken", "300 g baked potato", "1½ cups green beans", "2 tbsp lemon juice", "2 tsp olive oil", "1 Oikos Pro (150 g)", "1 apple"],
                "Toss hot potato chunks and green beans with oil and lemon. Add the cooked chicken. Finish the meal with the yogurt and apple."),
        ],
        groceries: [
            FuelGrocery("pow", .protein, "Protein powder", "14 portions"),
            FuelGrocery("milk", .protein, "0% high-protein milk", "7 cups"),
            FuelGrocery("cot", .protein, "2% cottage cheese", "3½ cups"),
            FuelGrocery("tu", .protein, "93% lean ground turkey, raw", "16 oz"),
            FuelGrocery("oik", .protein, "Oikos Pro", "1 cup (150 g)"),
            FuelGrocery("ch", .protein, "Chicken drumstick medallions, raw", "20 oz"),
            FuelGrocery("pea", .protein, "Chickpeas", "1 cup"),
            FuelGrocery("egg", .protein, "Eggs", "17"),
            FuelGrocery("fet", .protein, "Feta", "3½ oz"),
            FuelGrocery("ew", .protein, "Liquid egg whites", "21 tbsp"),
            FuelGrocery("apple", .produce, "Apples", "1"),
            FuelGrocery("spi", .produce, "Baby spinach", "4 cups"),
            FuelGrocery("spud", .produce, "Baking potatoes", "580 g"),
            FuelGrocery("pep", .produce, "Bell pepper strips", "1 cup"),
            FuelGrocery("tom", .produce, "Cherry tomatoes", "6½ cups"),
            FuelGrocery("cu", .produce, "Cucumber", "4½ cups"),
            FuelGrocery("grapes", .produce, "Grapes", "7 cups"),
            FuelGrocery("gb", .produce, "Green beans", "2½ cups"),
            FuelGrocery("lemon", .produce, "Lemon juice", "7 tbsp"),
            FuelGrocery("straw", .produce, "Strawberries", "4 cups"),
            FuelGrocery("bals", .pantry, "Balsamic vinegar", "1 tbsp"),
            FuelGrocery("hum", .pantry, "Hummus", "1 cup"),
            FuelGrocery("oil", .pantry, "Olive oil", "14 tsp"),
            FuelGrocery("quinoa", .pantry, "Quinoa, cooked", "3 cups"),
            FuelGrocery("alm", .pantry, "Unsalted almonds", "3 oz"),
            FuelGrocery("bread", .pantry, "Whole-wheat bread", "8 slices"),
            FuelGrocery("pasta", .pantry, "Whole-wheat pasta, cooked", "2 cups"),
            FuelGrocery("pita", .pantry, "Whole-wheat pitas", "5"),
        ]
    )

    private static let week3 = FuelWeek(
        title: "Rice bowls & stir-fries",
        prep: "Cook rice in batches. Cool quickly in shallow portions and freeze the extras. Steam vegetables before measuring.",
        breakfasts: [
            .breakfast(eggs: 2, side: FuelPart("Peanut butter toast", 420, 14,
                "Spread 1 tbsp peanut butter on 2 slices of whole-wheat toast. Serve with 1 banana and 1 orange.")),
            .breakfast(eggs: 3, side: FuelPart("Mango & almonds", 405, 13,
                "Serve 1 cup diced mango and 1 oz almonds with 1 slice of whole-wheat toast and 1 orange.")),
        ],
        lunches: [
            .lunch("Chicken teriyaki", 770, 49,
                ["6 oz raw chicken", "1¾ cups rice", "1½ cups broccoli", "2 tbsp teriyaki sauce", "2 tsp olive oil", "½ cup diced mango"],
                "Stir-fry chicken in oil until cooked. Add broccoli and teriyaki. Serve over rice with mango on the side."),
            .lunch("Turkey cabbage wrap", 685, 45,
                ["4 oz raw ground turkey", "1 protein wrap", "1 cup shredded cabbage", "½ cup shredded carrots", "1 tbsp teriyaki sauce", "½ cup edamame", "¾ cup rice", "2 tsp olive oil"],
                "Dress slaw with oil. Toss browned turkey in teriyaki. Wrap with slaw. Serve rice, carrots and edamame on the side."),
            .lunch("Peanut chicken stir-fry", 750, 46,
                ["5 oz raw chicken", "1½ cups mixed vegetables", "1½ cups rice", "1½ tbsp peanut butter", "1 tbsp soy sauce", "1 tsp olive oil"],
                "Thin peanut butter and soy sauce with warm water. Cook the chicken and vegetables in oil. Toss with the sauce and serve over rice."),
            .lunch("Mango turkey bowl", 650, 45,
                ["5 oz raw ground turkey", "1¼ cups rice", "½ cup edamame", "¾ cup diced mango", "1 cup cucumber", "1 tbsp soy sauce"],
                "Brown turkey and season with soy sauce. Build the rice bowl with turkey, edamame, chopped cucumber and mango."),
            .lunch("Chicken fried rice", 720, 47,
                ["5 oz raw chicken", "1½ cups rice", "1 egg", "1½ cups mixed vegetables", "2 tsp olive oil", "1 tbsp soy sauce"],
                "Cook diced chicken in oil. Push to one side and scramble the egg until set. Add cooked vegetables, rice and soy. Heat through."),
            .lunch("Curry turkey potatoes", 705, 47,
                ["5 oz raw ground turkey", "300 g sweet potato", "1 cup broccoli", "1 tsp curry powder", "2 tsp olive oil", "½ cup edamame"],
                "Sauté turkey and curry powder in oil until cooked. Spoon over the hot split sweet potato. Serve with broccoli and edamame."),
            .lunch("Crunchy chicken slaw", 775, 46,
                ["5 oz raw chicken", "2 cups shredded cabbage", "1 cup shredded carrots", "1½ cups rice", "2 tbsp peanut butter", "1 tbsp soy sauce", "½ cup diced mango"],
                "Thin peanut butter and soy with water. Toss the slaw, carrots, mango and cooked chicken with the dressing. Serve over rice."),
        ],
        groceries: [
            FuelGrocery("pow", .protein, "Protein powder", "14 portions"),
            FuelGrocery("milk", .protein, "0% high-protein milk", "7 cups"),
            FuelGrocery("cot", .protein, "2% cottage cheese", "3½ cups"),
            FuelGrocery("tu", .protein, "93% lean ground turkey, raw", "14 oz"),
            FuelGrocery("ch", .protein, "Chicken drumstick medallions, raw", "21 oz"),
            FuelGrocery("egg", .protein, "Eggs", "18"),
            FuelGrocery("ew", .protein, "Liquid egg whites", "21 tbsp"),
            FuelGrocery("ed", .protein, "Shelled edamame", "1½ cups"),
            FuelGrocery("banana", .produce, "Bananas", "4"),
            FuelGrocery("broc", .produce, "Broccoli", "2½ cups"),
            FuelGrocery("cu", .produce, "Cucumber", "1 cup"),
            FuelGrocery("mango", .produce, "Diced mango", "4¾ cups"),
            FuelGrocery("veg", .produce, "Frozen mixed vegetables", "3 cups"),
            FuelGrocery("orange", .produce, "Oranges", "7"),
            FuelGrocery("slaw", .produce, "Shredded cabbage", "3 cups"),
            FuelGrocery("car", .produce, "Shredded carrots", "1½ cups"),
            FuelGrocery("swp", .produce, "Sweet potatoes", "300 g"),
            FuelGrocery("wrap", .pantry, "Simple Truth protein wraps", "1"),
            FuelGrocery("curry", .pantry, "Curry powder", "1 tsp"),
            FuelGrocery("soy", .pantry, "Low-sodium soy sauce", "4 tbsp"),
            FuelGrocery("oil", .pantry, "Olive oil", "3 tbsp"),
            FuelGrocery("pb", .pantry, "Peanut butter", "7½ tbsp"),
            FuelGrocery("rice", .pantry, "Rice, cooked", "8¼ cups"),
            FuelGrocery("teri", .pantry, "Teriyaki sauce", "3 tbsp"),
            FuelGrocery("alm", .pantry, "Unsalted almonds", "3 oz"),
            FuelGrocery("bread", .pantry, "Whole-wheat bread", "11 slices"),
        ]
    )

    private static let week4 = FuelWeek(
        title: "Pesto & pepper skillets",
        prep: "Bake the potatoes, drain canned lentils and portion out the sauce. Keep pesto chilled until serving.",
        breakfasts: [
            .breakfast(eggs: 2, side: FuelPart("Apple toast", 455, 13,
                "Top 2 slices of whole-wheat toast with 1 tbsp peanut butter and 1 sliced apple. Serve with 1 cup grapes.")),
            .breakfast(eggs: 3, side: FuelPart("Tomato toast", 420, 12,
                "Top 2 slices of whole-wheat toast with 80 g avocado and 1 cup tomatoes. Serve with 1 cup grapes.")),
        ],
        lunches: [
            .lunch("Pesto chicken melts", 665, 50,
                ["5 oz raw chicken", "3 slices whole-wheat bread", "1 tbsp pesto", "1 oz mozzarella", "1 cup cherry tomatoes", "1 cup baby spinach", "1 apple"],
                "Spread pesto on toast. Add the cooked chicken, spinach, tomatoes and cheese. Broil until melted. Have the apple with the meal."),
            .lunch("Turkey pepper skillet", 675, 44,
                ["5 oz raw ground turkey", "1 cup bell pepper strips", "1¼ cups rice", "1 oz mozzarella", "¾ cup marinara"],
                "Brown turkey with the peppers. Stir in rice and marinara. Scatter mozzarella on top and cover until melted."),
            .lunch("Chicken lentil soup", 740, 53,
                ["4 oz raw chicken", "1 cup lentils", "¾ cup marinara", "2 cups baby spinach", "2 slices whole-wheat bread", "3 tsp olive oil"],
                "Simmer lentils, cooked chicken and marinara in 1 cup water. Wilt in spinach. Drizzle with oil and serve with toast."),
            .lunch("Turkey pasta bake", 670, 45,
                ["4 oz raw ground turkey", "1¾ cups whole-wheat pasta", "½ cup marinara", "1 oz mozzarella", "2 cups baby spinach", "1 tsp olive oil"],
                "Brown turkey in oil. Mix with hot pasta, spinach and sauce. Tip into a broiler-safe dish. Top with mozzarella and broil until bubbling."),
            .lunch("Chicken pesto potatoes", 745, 46,
                ["6 oz raw chicken", "320 g baked potato", "2 tbsp pesto", "1 cup green beans", "2 tsp olive oil"],
                "Cut the hot baked potato into chunks. Crisp in oil with green beans. Add cooked chicken, take off the heat and toss with pesto."),
            .lunch("Turkey lentil chili", 675, 46,
                ["3 oz raw ground turkey", "¾ cup lentils", "¾ cup marinara", "1 cup bell pepper strips", "2 slices whole-wheat bread", "½ oz mozzarella", "1 tsp olive oil"],
                "Brown turkey in oil with pepper strips. Simmer with lentils, marinara and a splash of water until thick. Add mozzarella and serve with toast."),
            .lunch("Chicken pepper pasta", 750, 46,
                ["5 oz raw chicken", "2 cups whole-wheat pasta", "1 cup bell pepper strips", "1 cup cherry tomatoes", "1½ tbsp pesto", "2 tsp olive oil"],
                "Sauté chicken, peppers and tomatoes in oil until cooked. Toss with hot pasta, pesto and a splash of pasta water."),
        ],
        groceries: [
            FuelGrocery("pow", .protein, "Protein powder", "14 portions"),
            FuelGrocery("milk", .protein, "0% high-protein milk", "7 cups"),
            FuelGrocery("cot", .protein, "2% cottage cheese", "3½ cups"),
            FuelGrocery("tu", .protein, "93% lean ground turkey, raw", "12 oz"),
            FuelGrocery("ch", .protein, "Chicken drumstick medallions, raw", "20 oz"),
            FuelGrocery("egg", .protein, "Eggs", "17"),
            FuelGrocery("lent", .protein, "Lentils", "1¾ cups"),
            FuelGrocery("ew", .protein, "Liquid egg whites", "21 tbsp"),
            FuelGrocery("moz", .protein, "Part-skim mozzarella", "3½ oz"),
            FuelGrocery("apple", .produce, "Apples", "5"),
            FuelGrocery("av", .produce, "Avocado", "240 g"),
            FuelGrocery("spi", .produce, "Baby spinach", "5 cups"),
            FuelGrocery("spud", .produce, "Baking potatoes", "320 g"),
            FuelGrocery("pep", .produce, "Bell pepper strips", "3 cups"),
            FuelGrocery("tom", .produce, "Cherry tomatoes", "5 cups"),
            FuelGrocery("grapes", .produce, "Grapes", "7 cups"),
            FuelGrocery("gb", .produce, "Green beans", "1 cup"),
            FuelGrocery("mari", .pantry, "Marinara", "2¾ cups"),
            FuelGrocery("oil", .pantry, "Olive oil", "3 tbsp"),
            FuelGrocery("pb", .pantry, "Peanut butter", "4 tbsp"),
            FuelGrocery("pesto", .pantry, "Pesto", "4½ tbsp"),
            FuelGrocery("rice", .pantry, "Rice, cooked", "1¼ cups"),
            FuelGrocery("bread", .pantry, "Whole-wheat bread", "21 slices"),
            FuelGrocery("pasta", .pantry, "Whole-wheat pasta, cooked", "3¾ cups"),
        ]
    )
}
