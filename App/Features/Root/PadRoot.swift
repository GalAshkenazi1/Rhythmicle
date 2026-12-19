import SwiftUI

/// The app's root: Boxes or Library in the sidebar, the circle in the centre, ring lanes in the inspector, and the
/// tap pad in a sheet. The sidebar and the tap pad hold placeholders until their own screens are built.
struct PadRoot: View {
    let model: AppModel

    var body: some View {
        GeometryReader { geometry in
            PadLayout(model: model, isLandscape: geometry.size.width > geometry.size.height)
        }
        .ignoresSafeArea()
    }
}

private struct PadLayout: View {
    private enum SidebarArea: String, CaseIterable {
        case boxes = "Boxes"
        case library = "Library"
    }

    let model: AppModel
    let isLandscape: Bool

    @Environment(\.horizontalSizeClass) private var sizeClass
    /// Automatic keeps the sidebar open in landscape and closed in portrait, where it would cover the circle.
    @State private var columnVisibility = NavigationSplitViewVisibility.automatic
    @State private var compactColumn = NavigationSplitViewColumn.detail
    @State private var sidebarArea = SidebarArea.boxes
    /// Open in landscape. In portrait it would take too much of the circle's width, so there it waits to be asked for.
    @State private var isInspectorShown = false
    @State private var areLanesOnScreen = false
    /// In a compact window the inspector is a sheet over the circle, so there too.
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
            CircleScreen(model: model)
                .toolbar {
                    Button("Tap pad", systemImage: "hand.tap") { isTapPadShown = true }
                    Button("Show rings", systemImage: "sidebar.trailing") { showsRings.wrappedValue.toggle() }
                }
        }
        // Around the split view, not inside the detail column: there it takes away the button that opens the sidebar.
        .inspector(isPresented: showsRings) {
            RingLaneList(model: model)
                .onAppear { areLanesOnScreen = true }
                .onDisappear { areLanesOnScreen = false }
                .background { Theme.ground.ignoresSafeArea() }
                .inspectorColumnWidth(300)
        }
        .task(id: isLandscape) { await arrangeInspector() }
        .sheet(isPresented: $isTapPadShown) {
            Text("Tap pad")
                .presentationBackground(Theme.ground)
        }
    }

    /// Opens or closes the inspector as suits the orientation, at launch and each time the iPad turns.
    ///
    /// Two faults of iPadOS 26.3 at launch are got round here. If the inspector opens as part of the first layout, together
    /// with the sidebar, it lies over the circle instead of beside it; so this waits. And an inspector that was open when the
    /// app was last on screen comes back as an empty column, which only closes after it has been closed and opened.
    private func arrangeInspector() async {
        func pause(_ milliseconds: Int) async -> Bool {
            try? await Task.sleep(for: .milliseconds(milliseconds))
            return !Task.isCancelled
        }
        guard await pause(200) else { return }
        if isInspectorShown, !areLanesOnScreen {
            isInspectorShown = false
            guard await pause(50) else { return }
            isInspectorShown = true
            guard await pause(50) else { return }
        }
        isInspectorShown = isLandscape
    }
}
