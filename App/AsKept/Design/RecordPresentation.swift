import SwiftUI

struct AsKeptSignature: View {
    var prominent = false
    @ScaledMetric(relativeTo: .headline) private var sidebarMark: CGFloat = 22
    @ScaledMetric(relativeTo: .largeTitle) private var welcomeMark: CGFloat = 54

    var body: some View {
        HStack(spacing: prominent ? RecordSpacing.label : RecordSpacing.row) {
            Image("FloorPlan")
                .resizable()
                .scaledToFit()
                .frame(width: prominent ? welcomeMark : sidebarMark)
                .accessibilityHidden(true)
            Text(verbatim: "AsKept")
                .font((prominent ? Font.largeTitle : .headline).weight(.semibold))
        }
        .foregroundStyle(BrandColor.primaryText)
        .accessibilityAddTraits(.isHeader)
    }
}

struct RecordHeading<Metadata: View>: View {
    let title: String
    var compact = false
    @ViewBuilder let metadata: Metadata

    var body: some View {
        VStack(alignment: .leading, spacing: RecordSpacing.tight) {
            Text(title)
                .font((compact ? Font.title : .largeTitle).weight(.semibold))
                .foregroundStyle(BrandColor.primaryText)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: RecordSpacing.tight) {
                metadata
            }
            .font(.subheadline)
            .foregroundStyle(BrandColor.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, compact ? RecordSpacing.tight : RecordSpacing.row)
    }
}

struct RecordRow<Metadata: View>: View {
    let title: Text
    @ViewBuilder let metadata: Metadata

    var body: some View {
        VStack(alignment: .leading, spacing: RecordSpacing.tight) {
            title.font(.body.weight(.medium))
            VStack(alignment: .leading, spacing: RecordSpacing.tight) {
                metadata
            }
            .font(.subheadline)
            .foregroundStyle(BrandColor.secondaryText)
        }
        .padding(.vertical, RecordSpacing.tight)
        .accessibilityElement(children: .combine)
    }
}

struct RecordSectionHeading: View {
    let title: Text

    var body: some View {
        title
            .font(.headline)
            .foregroundStyle(BrandColor.primaryText)
            .textCase(nil)
            .accessibilityAddTraits(.isHeader)
    }
}

struct RecordStatus: View {
    let title: Text
    let icon: String
    let color: Color

    var body: some View {
        Label {
            title
                .font(.body.weight(.semibold))
        } icon: {
            Image(systemName: icon)
                .foregroundStyle(color)
                .accessibilityHidden(true)
        }
    }
}


struct RecordFilterSummary: View {
    let filters: [String]
    let clear: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack { summary.fixedSize(); Spacer(); reset }
            VStack(alignment: .leading, spacing: RecordSpacing.tight) { summary; reset }
        }
        .font(.subheadline)
        .recordHeadingRow()
    }

    private var summary: some View {
        Label(filters.joined(separator: " · "), systemImage: "line.3.horizontal.decrease")
            .foregroundStyle(BrandColor.secondaryText)
            .accessibilityLabel("Active filters: \(filters.joined(separator: ", "))")
    }

    private var reset: some View {
        Button("Clear filters", action: clear).buttonStyle(.borderless)
    }
}

enum RecordOrder {
    /// Finder-style order for the reader's locale, including "Room 2" before "Room 10".
    /// Names that collate together fall back to code-point order so the result is total.
    static func ascending(_ lhs: String, _ rhs: String, locale: Locale = .current) -> Bool {
        let order = lhs.compare(rhs, options: [.caseInsensitive, .numeric], locale: locale)
        if order == .orderedSame { return lhs < rhs }
        return order == .orderedAscending
    }
}

extension View {
    @ViewBuilder
    func recordInlineTitle() -> some View {
        #if os(iOS)
        toolbarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}
