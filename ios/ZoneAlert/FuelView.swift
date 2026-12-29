import SwiftUI

/// Browsing other menus here leaves the selected workout and plan date alone.
struct FuelView: View {
    @State private var week: Int
    @State private var day: Int

    init(week: Int, day: Int) {
        _week = State(initialValue: min(max(week, 1), FuelMenu.weeks.count))
        _day = State(initialValue: min(max(day, 0), FuelMenu.days.count - 1))
    }

    private var menu: FuelWeek { FuelMenu.weeks[week - 1] }
    private var breakfast: FuelMeal { menu.breakfasts[day % 2] }
    private var lunch: FuelMeal { menu.lunches[day] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                calendar
                summary
                FuelRecipe(meal: breakfast, title: "Breakfast", icon: "sunrise.fill", accent: ZA.orange)
                FuelRecipe(meal: lunch, title: "Lunch", icon: "fork.knife", accent: ZA.lilac)
                kitchenNotes
                NavigationLink {
                    FuelGroceries(week: week).id(week)
                } label: {
                    Label("Week \(week) grocery list", systemImage: "cart.fill")
                }
                .buttonStyle(StudioCTA())
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 20)
        }
        .background(ZA.ink.ignoresSafeArea())
        .toolbar(.visible, for: .navigationBar)
        .navigationTitle("Meal guide")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                NavigationLink {
                    FuelGroceries(week: week).id(week)
                } label: {
                    Image(systemName: "cart").foregroundColor(ZA.lime)
                }
                .accessibilityLabel("Grocery list for week \(week)")
            }
        }
    }

    private var calendar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(FuelMenu.days[day]).font(.system(.largeTitle, design: .rounded).bold())
                Spacer(minLength: 8)
                Menu {
                    Picker("Choose a week", selection: $week) {
                        ForEach(FuelMenu.weeks.indices, id: \.self) { index in
                            Text("Week \(index + 1) · \(FuelMenu.weeks[index].title)").tag(index + 1)
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text("Week \(week)").font(.headline)
                        Image(systemName: "chevron.down").font(.caption.bold())
                    }
                    .foregroundColor(ZA.lime).frame(minHeight: 44)
                }
            }
            Text(menu.title).foregroundColor(ZA.muted)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    ForEach(FuelMenu.days.indices, id: \.self) { index in
                        Button { day = index } label: {
                            Text(String(FuelMenu.days[index].prefix(3)))
                                .font(.system(.subheadline, design: .rounded).bold())
                                .foregroundColor(index == day ? .black : ZA.muted)
                                .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
                                .background(index == day ? ZA.lime : .clear, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(FuelMenu.days[index])
                        .accessibilityAddTraits(day == index ? .isSelected : [])
                    }
                }
                Picker("Day", selection: $day) {
                    ForEach(FuelMenu.days.indices, id: \.self) { i in
                        Text(FuelMenu.days[i]).tag(i)
                    }
                }
                .pickerStyle(.menu)
                .tint(ZA.lime)
            }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Estimated total").studioCaption()
            Text("\(breakfast.kcal + lunch.kcal) kcal  ·  \(breakfast.protein + lunch.protein) g protein")
                .font(.system(.title2, design: .rounded).bold()).foregroundColor(ZA.lime)
            Text("Both shakes are included. Adjust portions to suit your needs and check your labels.")
                .font(.subheadline).foregroundColor(ZA.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var kitchenNotes: some View {
        VStack(alignment: .leading, spacing: 14) {
            DisclosureGroup("How much powder?") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Each shake uses enough powder to provide 20 g of protein, for 40 g total from powder. The menu assumes 100 kcal per portion of powder.")
                    Text("If 30 g of powder contains 24 g of protein, use 25 g of powder per shake.")
                    Text("For another brand, multiply the serving weight by 20 and divide by the grams of protein per serving.")
                }
                .padding(.top, 8).font(.subheadline).foregroundColor(ZA.muted)
            }
            Divider()
            DisclosureGroup("Prep & storage") {
                VStack(alignment: .leading, spacing: 10) {
                    Text(menu.prep)
                    Text("Freeze raw poultry you won’t use in 1–2 days. Thaw in the refrigerator.")
                    Text("Refrigerate leftovers in shallow containers within 2 hours, or 1 hour above 90°F. Use within 3–4 days or freeze. Reheat to 165°F.")
                    if let url = URL(string: "https://www.foodsafety.gov/keep-food-safe/4-steps-to-food-safety") {
                        Link("FoodSafety.gov guide", destination: url).foregroundColor(ZA.lime)
                    }
                }
                .padding(.top, 8).font(.subheadline).foregroundColor(ZA.muted)
            }
        }
        .font(.headline).tint(ZA.lime)
    }
}

private struct FuelRecipe: View {
    let meal: FuelMeal
    let title: String
    let icon: String
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Label(title, systemImage: icon).studioCaption(accent)
                Text(meal.name).font(.system(.title2, design: .rounded).bold())
                Text("\(meal.kcal) kcal  ·  \(meal.protein) g protein").font(.subheadline.bold()).foregroundColor(accent)
            }
            ForEach(meal.parts, id: \.name) { part in
                Divider()
                VStack(alignment: .leading, spacing: 7) {
                    Text(part.name).font(.headline)
                    Text("\(part.kcal) kcal  ·  \(part.protein) g protein").font(.footnote).foregroundColor(ZA.muted)
                    if !part.ingredients.isEmpty {
                        ForEach(part.ingredients, id: \.self) { ingredient in
                            HStack(alignment: .firstTextBaseline, spacing: 9) {
                                Text("•").foregroundColor(accent)
                                Text(ingredient)
                            }
                        }
                        Text("Weigh meat raw. Measure grains, pasta and potatoes cooked. Drain beans, chickpeas and lentils.")
                            .font(.footnote).foregroundColor(ZA.muted).padding(.vertical, 4)
                        Text("Cook poultry to 165°F.").font(.subheadline.bold()).foregroundColor(accent)
                    }
                    Text(part.instructions).lineSpacing(3)
                }
                .font(.body)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .studioTile()
    }
}

private struct FuelGroceries: View {
    let week: Int
    @AppStorage private var checkedIDs: String
    @State private var confirmReset = false

    init(week: Int) {
        self.week = week
        _checkedIDs = AppStorage(wrappedValue: "", "fuel.grocery.v1.week.\(week)")
    }

    private var items: [FuelGrocery] { FuelMenu.weeks[week - 1].groceries }
    private var checked: Set<String> { Set(checkedIDs.split(separator: ",").map(String.init)) }
    private var remaining: [FuelGrocery] { items.filter { !checked.contains($0.id) } }
    private var shareText: String {
        let lines = remaining.map { "\($0.name) — \($0.amount)" }
        return (["Week \(week) groceries"] + lines + ["One powder portion provides 20 g protein."]).joined(separator: "\n")
    }

    var body: some View {
        List {
            VStack(alignment: .leading, spacing: 10) {
                Text(remaining.isEmpty ? "All set" : "\(remaining.count) items left")
                    .font(.system(.title, design: .rounded).bold())
                ProgressView(value: Double(items.count - remaining.count), total: Double(items.count)).tint(ZA.lime)
                Text("Seven days for one person. Each portion of powder provides 20 g of protein. Grain, pasta and potato quantities are cooked weights or volumes.")
                    .font(.subheadline).foregroundColor(ZA.muted)
            }
            .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            ForEach(FuelGrocery.Aisle.allCases, id: \.self) { aisle in
                Section(aisle.rawValue) {
                    ForEach(items.filter { $0.aisle == aisle }) { item in
                        groceryRow(item)
                    }
                    .listRowBackground(ZA.panel)
                }
            }
            Section {
                if !remaining.isEmpty {
                    ShareLink(item: shareText) {
                        Label("Share remaining items", systemImage: "square.and.arrow.up")
                    }
                }
                Button("Reset checkmarks", role: .destructive) { confirmReset = true }
                    .disabled(checked.isEmpty)
            }
            .listRowBackground(ZA.panel)
        }
        .scrollContentBackground(.hidden)
        .background(ZA.ink.ignoresSafeArea())
        .navigationTitle("Week \(week) groceries")
        .navigationBarTitleDisplayMode(.inline)
        .tint(ZA.lime)
        .confirmationDialog("Clear the checkmarks for week \(week)?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Clear checkmarks", role: .destructive) { checkedIDs = "" }
        }
    }

    private func groceryRow(_ item: FuelGrocery) -> some View {
        let selected = checked.contains(item.id)
        return Button {
            var updated = checked
            if selected { updated.remove(item.id) } else { updated.insert(item.id) }
            checkedIDs = updated.sorted().joined(separator: ",")
        } label: {
            HStack(spacing: 12) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundColor(selected ? ZA.lime : ZA.muted)
                    .accessibilityHidden(true)
                Text(item.name).strikethrough(selected).foregroundColor(selected ? ZA.muted : .primary)
                Spacer(minLength: 0)
                Text(item.amount).font(.subheadline.bold()).foregroundColor(ZA.muted)
                    .multilineTextAlignment(.trailing).layoutPriority(1)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.name), \(item.amount)")
        .accessibilityValue(selected ? "Checked" : "Unchecked")
    }
}
