import SwiftUI

/// The app's root: Boxes or Library in the sidebar, the circle in the centre, ring lanes in the inspector, and the
/// tap pad in a sheet. Each area holds a placeholder until its own screen is built.
struct PadRoot: View {
    private enum SidebarArea: String, CaseIterable {
        case boxes = "Boxes"
        case library = "Library"
    }

    let engine: EngineController

    @Environment(\.horizontalSizeClass) private var sizeClass
    /// Automatic keeps the sidebar open in landscape and closed in portrait, where it would cover the circle.
    @State private var columnVisibility = NavigationSplitViewVisibility.automatic
    @State private var compactColumn = NavigationSplitViewColumn.detail
    @State private var sidebarArea = SidebarArea.boxes
    @State private var isInspectorShown = true
    /// In a compact window the inspector is a sheet over the circle, so there it waits to be asked for.
    @State private var isInspectorSheetShown = false
    @State private var isTapPadShown = false

    private var showsRings: Binding<Bool> {
        sizeClass == .compact ? $isInspectorSheetShown : $isInspectorShown
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility, preferredCompactColumn: $compactColumn) {
            VStack {
                Picker("Sidebar", selection: $sidebarArea) {
                    ForEach(SidebarArea.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
                Spacer()
            }
            .padding()
            .background { Theme.ground.ignoresSafeArea() }
            .navigationSplitViewColumnWidth(320)
        } detail: {
            VStack {
                Text("Circle")
                    .font(Theme.Typography.title())
                DebugPlayer(engine: engine)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Temporary: the tint of the Amen break, as in the mock-up, until the circle screen shows the box's own.
            .background { Theme.background(tint: 0x3A1020).ignoresSafeArea(edges: .vertical) }
            .background { Theme.ground.ignoresSafeArea() }
            .toolbar {
                Button("Tap pad", systemImage: "hand.tap") { isTapPadShown = true }
                Button("Show rings", systemImage: "sidebar.trailing") { showsRings.wrappedValue.toggle() }
            }
        }
        // Around the split view, not inside the detail column: there it takes away the button that opens the sidebar.
        .inspector(isPresented: showsRings) {
            Text("Rings")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { Theme.ground.ignoresSafeArea() }
        }
        .sheet(isPresented: $isTapPadShown) {
            Text("Tap pad")
                .presentationBackground(Theme.ground)
        }
    }
}
