import SwiftUI

/// The app's root: Boxes or Library in the sidebar, the circle in the centre, ring lanes beside it, and the tap
/// pad in a sheet. The sidebar and the tap pad hold placeholders until their own screens are built.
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Automatic keeps the sidebar open in landscape and closed in portrait, where it would cover the circle.
    @State private var columnVisibility = NavigationSplitViewVisibility.automatic
    @State private var compactColumn = NavigationSplitViewColumn.detail
    @State private var sidebarArea = SidebarArea.boxes
    /// In portrait the lanes take too much of the circle's width to be there unasked. The choice is kept for each of the two.
    @AppStorage("areRingsShownInLandscape") private var areRingsShownInLandscape = true
    @AppStorage("areRingsShownInPortrait") private var areRingsShownInPortrait = false
    /// In a compact window the lanes are a sheet over the circle.
    @State private var isRingsSheetShown = false
    @State private var isTapPadShown = false

    private var isCompact: Bool { sizeClass == .compact }
    private var areRingsBeside: Bool { !isCompact && (isLandscape ? areRingsShownInLandscape : areRingsShownInPortrait) }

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
            // Not an `.inspector`: on iPadOS 26.3 that comes back from the last launch as an empty column.
            HStack(spacing: 0) {
                CircleScreen(model: model)
                if areRingsBeside {
                    RingLaneList(model: model)
                        .frame(width: 300)
                        .transition(.move(edge: .trailing))
                }
            }
            .background { Theme.ground.ignoresSafeArea() }
            .toolbar {
                Button("Tap pad", systemImage: "hand.tap") { isTapPadShown = true }
                Button("Show rings", systemImage: "sidebar.trailing", action: toggleRings)
            }
        }
        .sheet(isPresented: Binding { isCompact && isRingsSheetShown } set: { isRingsSheetShown = $0 }) {
            RingLaneList(model: model)
                .presentationDetents([.medium, .large])
                .presentationBackground(Theme.ground)
        }
        .sheet(isPresented: $isTapPadShown) {
            Text("Tap pad")
                .presentationBackground(Theme.ground)
        }
    }

    private func toggleRings() {
        guard !isCompact else { return isRingsSheetShown.toggle() }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
            if isLandscape { areRingsShownInLandscape.toggle() } else { areRingsShownInPortrait.toggle() }
        }
    }
}
