import SwiftUI

/// The app's root: Boxes or Library in the sidebar, the circle in the centre, ring lanes beside it, and the tap
/// pad in a sheet. The library and the tap pad are placeholders until their own screens are built.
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

    /// Automatic keeps the sidebar open in landscape and closed in portrait, where it would take too much of the circle's width.
    @State private var columnVisibility = NavigationSplitViewVisibility.automatic
    @State private var compactColumn = NavigationSplitViewColumn.detail
    @State private var sidebarArea = SidebarArea.boxes

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility, preferredCompactColumn: $compactColumn) {
            VStack(spacing: 0) {
                Picker("Sidebar", selection: $sidebarArea) {
                    ForEach(SidebarArea.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .padding(16)
                switch sidebarArea {
                case .boxes: BoxesScreen(model: model)
                case .library: Spacer()
                }
            }
            .background { Theme.ground.ignoresSafeArea() }
            .navigationSplitViewColumnWidth(320)
        } detail: {
            CircleArea(model: model, isLandscape: isLandscape)
        }
    }
}

/// The circle, and the rings: beside it if there is room for both, otherwise in a sheet.
private struct CircleArea: View {
    private static let ringsWidth: CGFloat = 300
    /// With less, the transport's tiles can no longer be read.
    private static let circleMinWidth: CGFloat = 360

    let model: AppModel
    let isLandscape: Bool

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// In portrait the lanes take too much of the circle's width to be there unasked. The choice is kept for each of the
    /// two, also while there is no room for the column.
    @AppStorage("areRingsShownInLandscape") private var areRingsShownInLandscape = true
    @AppStorage("areRingsShownInPortrait") private var areRingsShownInPortrait = false
    @State private var isRingsSheetShown = false
    @State private var isTapPadShown = false

    var body: some View {
        GeometryReader { geometry in
            let hasRoom = sizeClass != .compact && geometry.size.width >= Self.circleMinWidth + Self.ringsWidth
            let areRingsBeside = hasRoom && (isLandscape ? areRingsShownInLandscape : areRingsShownInPortrait)
            // Not an `.inspector`: on iPadOS 26.3 that comes back from the last launch as an empty column.
            HStack(spacing: 0) {
                CircleScreen(model: model)
                if areRingsBeside {
                    RingLaneList(model: model)
                        .frame(width: Self.ringsWidth)
                        .transition(.move(edge: .trailing))
                }
            }
            .toolbar {
                Button("Tap pad", systemImage: "hand.tap") { isTapPadShown = true }
                Button(areRingsBeside ? "Hide rings" : "Show rings", systemImage: "sidebar.trailing") {
                    if hasRoom { toggleColumn() } else { isRingsSheetShown = true }
                }
            }
            .sheet(isPresented: Binding { !hasRoom && isRingsSheetShown } set: { isRingsSheetShown = $0 }) {
                RingsSheet(model: model)
            }
            // Or it would come back by itself with the next lack of room.
            .onChange(of: hasRoom) { isRingsSheetShown = false }
        }
        .background { Theme.ground.ignoresSafeArea() }
        .sheet(isPresented: $isTapPadShown) {
            Text("Tap pad")
                .presentationBackground(Theme.ground)
        }
    }

    private func toggleColumn() {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
            if isLandscape { areRingsShownInLandscape.toggle() } else { areRingsShownInPortrait.toggle() }
        }
    }
}

private struct RingsSheet: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: 4) {
            SheetHeader("Rings")
                .padding([.horizontal, .top], 24)
            RingLaneList(model: model)
                .padding(.horizontal, 12)
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.ground)
    }
}
