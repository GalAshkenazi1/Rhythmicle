import SwiftUI

/// The app's root: Boxes or Library in the sidebar, the circle in the centre, ring lanes in the inspector, and the
/// tap pad in a sheet. Each area holds a placeholder until its own screen is built.
struct PadRoot: View {
    private enum SidebarArea: String, CaseIterable {
        case boxes = "Boxes"
        case library = "Library"
    }

    @State private var columnVisibility = NavigationSplitViewVisibility.all
    @State private var compactColumn = NavigationSplitViewColumn.detail
    @State private var sidebarArea = SidebarArea.boxes
    @State private var isInspectorShown = true
    @State private var isTapPadShown = false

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
            .navigationSplitViewColumnWidth(320)
        } detail: {
            Text("Circle")
                .inspector(isPresented: $isInspectorShown) {
                    Text("Rings")
                }
                .toolbar {
                    Button("Tap pad", systemImage: "hand.tap") { isTapPadShown = true }
                    Button("Show rings", systemImage: "sidebar.trailing") { isInspectorShown.toggle() }
                }
        }
        .sheet(isPresented: $isTapPadShown) {
            Text("Tap pad")
        }
    }
}
