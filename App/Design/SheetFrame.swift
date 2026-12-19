import SwiftUI

/// A title, a way out, and no more height than needed.
struct SheetFrame<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 16) {
            SheetHeader(title)
            content
        }
        .padding(24)
        .frame(idealWidth: 400)
        .presentationSizing(.fitted)
    }
}

struct SheetHeader: View {
    let title: String

    @Environment(\.dismiss) private var dismiss

    init(_ title: String) { self.title = title }

    var body: some View {
        HStack {
            Text(title).font(Theme.Typography.title())
            Spacer()
            Button("Done") { dismiss() }
                .bold()
                .frame(minWidth: Theme.hitSize, minHeight: Theme.hitSize)
        }
    }
}
