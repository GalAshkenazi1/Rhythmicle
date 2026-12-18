import SwiftUI

/// The iPhone's root: four tabs. Each one holds a placeholder until its own screen is built.
struct PhoneRoot: View {
    var body: some View {
        TabView {
            Tab("Circle", systemImage: "circle.circle") {
                Text("Circle")
            }
            Tab("Boxes", systemImage: "square.grid.2x2") {
                Text("Boxes")
            }
            Tab("Tap pad", systemImage: "hand.tap") {
                Text("Tap pad")
            }
            Tab("Library", systemImage: "books.vertical") {
                Text("Library")
            }
        }
    }
}
