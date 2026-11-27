import AsKeptCore
import SwiftUI

struct DocumentDraft {
    var title: String
    var kind: String
    var date: PartialDateDraft
    var notes: String

    init(_ attachment: Attachment) {
        title = attachment.title ?? ""
        kind = attachment.kind.rawValue
        date = PartialDateDraft(attachment.documentDate)
        notes = attachment.notes ?? ""
    }

    static let kinds: [Vocabulary] = [
        .AttachmentKind.invoice, .AttachmentKind.manual, .AttachmentKind.photo,
        .AttachmentKind.warranty, .AttachmentKind.specification, .AttachmentKind.other,
    ]

    static func label(_ kind: Vocabulary) -> String {
        switch kind {
        case .AttachmentKind.invoice: String(localized: "Invoice")
        case .AttachmentKind.manual: String(localized: "Manual")
        case .AttachmentKind.photo: String(localized: "Photo")
        case .AttachmentKind.warranty: String(localized: "Warranty")
        case .AttachmentKind.specification: String(localized: "Specification")
        case .AttachmentKind.other: String(localized: "Other")
        default: kind.rawValue
        }
    }
}

struct DocumentsView: View {
    let property: PropertyScreenModel?
    @State private var kind: Vocabulary?
    @State private var scope = DocumentScope.all

    var body: some View {
        Group {
            if let property, let snapshot = property.snapshot {
                library(property, snapshot: snapshot)
            } else {
                ProgressView("Opening the record")
            }
        }
        .navigationTitle("Documents")
        .recordInlineTitle()
    }

    private func library(_ property: PropertyScreenModel, snapshot: RecordSnapshot) -> some View {
        let visible = snapshot.attachments.filter { (kind == nil || $0.kind == kind) && scope.includes($0) }
        let choices = DocumentScope.choices(snapshot)
        let kinds = Set(snapshot.attachments.map(\.kind)).sorted { $0.rawValue < $1.rawValue }
        let filters = [kind.map(DocumentDraft.label), scope.title(in: choices)].compactMap { $0 }
        return List {
            if !filters.isEmpty { RecordFilterSummary(filters: filters, clear: clearFilters) }
            if visible.isEmpty {
                ContentUnavailableView(
                    kind == nil && scope == .all ? "No documents yet" : "No matching documents",
                    systemImage: "doc",
                    description: kind == nil && scope == .all
                        ? Text("Add invoices, photos, and manuals to your property record.") : nil
                )
            }
            Section {
                ForEach(visible) { attachment in
                    NavigationLink {
                        DocumentDetail(property: property, id: attachment.id)
                    } label: {
                        DocumentRow(property: property, attachment: attachment, showsLinks: true)
                    }
                    .accessibilityIdentifier("document-\(attachment.id.rawValue)")
                    .recordRowSurface()
                }
            }
        }
        .recordList()
        .toolbar {
            if kinds.count > 1 || kind != nil || !choices.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Menu("Filter documents", systemImage: "line.3.horizontal.decrease") {
                        if kinds.count > 1 || kind != nil {
                            Picker("Kind", selection: $kind) {
                                Text("All documents").tag(Vocabulary?.none)
                                ForEach(kinds, id: \.self) { kind in
                                    Text(DocumentDraft.label(kind)).tag(Optional(kind))
                                }
                            }
                        }
                        if !choices.isEmpty {
                            Picker("Linked to", selection: $scope) {
                                Text("Everywhere").tag(DocumentScope.all)
                                Text("Property only").tag(DocumentScope.property)
                                ForEach(choices) { item in
                                    Text(item.title).tag(DocumentScope.linked(item.id))
                                }
                            }
                        }
                        if !filters.isEmpty { Button("Clear filters", action: clearFilters) }
                    }
                    .accessibilityIdentifier("documentFilters")
                }
            }
            if property.canEdit {
                ToolbarItem(placement: .primaryAction) {
                    DocumentIntake(property: property, compact: true)
                }
            }
        }
        .modifier(DocumentDrop(property: property))
        .onChange(of: choices.map(\.id)) { _, ids in
            if case .linked(let target) = scope, !ids.contains(target) { scope = .all }
        }
    }

    private func clearFilters() {
        kind = nil
        scope = .all
    }

}

private enum DocumentScope: Hashable {
    case all
    case property
    case linked(AttachmentLinkTarget)

    func title(in choices: [Choice]) -> String? {
        switch self {
        case .all: nil
        case .property: String(localized: "Property only")
        case .linked(let id): choices.first { $0.id == id }?.title
        }
    }

    func includes(_ attachment: Attachment) -> Bool {
        switch self {
        case .all: true
        case .property: attachment.links.isEmpty
        case .linked(let target): attachment.links.contains { $0.target == target }
        }
    }

    struct Choice: Identifiable {
        let id: AttachmentLinkTarget
        let title: String
    }

    static func choices(_ snapshot: RecordSnapshot) -> [Choice] {
        let targets = Set(snapshot.attachments.lazy.flatMap { $0.links.lazy.map(\.target) })
        if targets.isEmpty { return [] }
        let choices = snapshot.spaces.map { Choice(id: .space($0.id), title: $0.name) }
            + snapshot.systems.map { Choice(id: .system($0.id), title: $0.name) }
            + snapshot.components.map { Choice(id: .component($0.id), title: $0.name) }
            + snapshot.events.lazy.filter { targets.contains(.event($0.id)) }
                .map { Choice(id: .event($0.id), title: "\($0.title) · \(RecordDate.label($0.occurredOn))") }
        return choices.filter { targets.contains($0.id) }
    }
}

struct DocumentRow: View {
    let property: PropertyScreenModel
    let attachment: Attachment
    var showsLinks = false

    var body: some View {
        HStack(alignment: .top, spacing: RecordSpacing.label) {
            RecordThumbnail(property: property, attachment: attachment)
            RecordRow(title: Text(attachment.title ?? attachment.filename)) {
                if let date = attachment.documentDate {
                    Text("\(DocumentDraft.label(attachment.kind)) · \(RecordDate.label(date))")
                } else {
                    Text(DocumentDraft.label(attachment.kind))
                }
                if attachment.title != nil && attachment.title != attachment.filename {
                    Text(attachment.filename).font(.caption).foregroundStyle(BrandColor.tertiaryText)
                }
                if showsLinks, let first = attachment.links.first {
                    let title = property.linkTitle(first.target)
                    let additional = attachment.links.count - 1
                    if additional == 0 {
                        Text(title).font(.caption).foregroundStyle(BrandColor.tertiaryText)
                    } else {
                        Text("\(title) and \(additional) more").font(.caption).foregroundStyle(BrandColor.tertiaryText)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct RecordThumbnail: View {
    let property: PropertyScreenModel
    let attachment: Attachment
    @State private var thumbnail: CGImage?
    @ScaledMetric(relativeTo: .body) private var width: CGFloat = 38

    var body: some View {
        Group {
            if let thumbnail {
                Image(decorative: thumbnail, scale: 1)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: attachment.kind == .AttachmentKind.photo ? "photo" : "doc")
                    .font(.title3)
                    .foregroundStyle(BrandColor.secondaryText)
            }
        }
        .frame(width: width, height: width * 1.15)
        .background(BrandColor.secondaryBackground, in: RoundedRectangle(cornerRadius: RecordSpacing.thumbnailRadius))
        .clipShape(RoundedRectangle(cornerRadius: RecordSpacing.thumbnailRadius))
        .accessibilityHidden(true)
        .task(id: attachment.sha256) {
            thumbnail = nil
            let image = try? await DocumentThumbnail.load(attachment, property: property)
            if !Task.isCancelled { thumbnail = image }
        }
    }
}

struct DocumentDetail: View {
    let property: PropertyScreenModel
    let id: EntityID
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var linking = false
    @State private var deleting = false
    @State private var previewFile: DocumentFile?
    @State private var working = false
    @State private var message: String?

    var body: some View {
        Group {
            if let attachment = property.snapshot?.attachments.first(where: { $0.id == id }) {
                detail(attachment)
            } else {
                ContentUnavailableView("Document unavailable", systemImage: "doc")
            }
        }
    }

    private func detail(_ attachment: Attachment) -> some View {
        List {
            Section {
                HStack(alignment: .center, spacing: RecordSpacing.label) {
                    RecordThumbnail(property: property, attachment: attachment)
                    RecordHeading(title: attachment.title ?? attachment.filename) {
                        Text(DocumentDraft.label(attachment.kind))
                    }
                }
                .recordHeadingRow()
            }
            Section {
                Button("Preview document", systemImage: "eye") { preview(attachment) }
                    .accessibilityIdentifier("previewDocument")
                LabeledContent("Original filename", value: attachment.filename)
                LabeledContent("Kind", value: DocumentDraft.label(attachment.kind))
                if let date = attachment.documentDate {
                    LabeledContent("Document date", value: RecordDate.label(date))
                }
                if let notes = attachment.notes { Text(notes) }
            }
            Section("Linked to") {
                if attachment.links.isEmpty {
                    Label("Property record", systemImage: "house")
                }
                ForEach(attachment.links, id: \.id) { link in
                    VStack(alignment: .leading) {
                        Text(property.linkTitle(link.target))
                        if property.canEdit {
                            Button("Unlink", systemImage: "link.badge.minus") {
                                perform { try await property.unlinkDocument(link.id) }
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Unlink \(property.linkTitle(link.target))")
                        }
                    }
                }
                if property.canEdit {
                    Button("Link to another item", systemImage: "link") { linking = true }
                }
            }
            if property.canEdit {
                Section {
                    Button("Delete document…", role: .destructive) { deleting = true }
                }
            }
        }
        .recordList()
        .disabled(working)
        #if os(iOS)
        .toolbarTitleDisplayMode(.inline)
        .toolbar(removing: .title)
        #endif
        .navigationTitle(attachment.title ?? attachment.filename)
        .toolbar {
            if property.canEdit {
                Button("Edit details") { editing = true }
                    .disabled(working)
            }
        }
        .sheet(item: $previewFile) { DocumentPreview(file: $0) }
        .sheet(isPresented: $editing) {
            DocumentDetailsForm(property: property, attachment: attachment, draft: DocumentDraft(attachment))
        }
        .sheet(isPresented: $linking) {
            LinkDocumentForm(property: property, attachment: attachment)
        }
        .confirmationDialog("Delete this document?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete document", role: .destructive) {
                perform {
                    try await property.deleteDocument(id)
                    dismiss()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the document and all its links from this property.")
        }
        .alert("Document unavailable", isPresented: $message.isPresent) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    private func preview(_ attachment: Attachment) {
        perform {
            do {
                let file = try await property.documentFile(attachment)
                previewFile = file
            } catch {
                message = String(localized: "AsKept could not read this file. Use Verify record in Settings to check its stored copy.")
            }
        }
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            do { try await action() }
            catch { message = Phrasing.message(for: error) }
        }
    }
}

struct RelatedDocuments: View {
    let property: PropertyScreenModel
    var target: AttachmentLinkTarget?
    var kind: Vocabulary?
    var excludingKind: Vocabulary?
    var allowsAdding = true
    @State private var linking = false

    private var historyTargets: Set<AttachmentLinkTarget> {
        let subject: SubjectRef
        switch target {
        case .component(let id): subject = .component(id)
        case .space(let id): subject = .space(id)
        case .system(let id): subject = .system(id)
        default: return []
        }
        if kind != nil { return [] }
        return Set((property.snapshot?.events ?? []).lazy.filter { $0.subject == subject }.map { .event($0.id) })
    }

    var body: some View {
        let related = historyTargets
        let items = property.snapshot?.attachments.filter { attachment in
            (kind == nil || attachment.kind == kind) && attachment.kind != excludingKind &&
                (target.map { anchor in attachment.links.contains { $0.target == anchor || related.contains($0.target) } }
                 ?? attachment.links.isEmpty)
        } ?? []
        if !items.isEmpty || (property.canEdit && allowsAdding) {
            Section(kind == .AttachmentKind.warranty ? "Warranty documents" : "Documents") {
                ForEach(items) { attachment in
                    NavigationLink {
                        DocumentDetail(property: property, id: attachment.id)
                    } label: {
                        DocumentRow(property: property, attachment: attachment)
                    }
                }
                if allowsAdding { DocumentIntake(property: property, target: target, kind: kind) }
                if let target, property.canEdit, allowsAdding {
                    Button("Link an existing document", systemImage: "link") { linking = true }
                        .sheet(isPresented: $linking) {
                            ChooseDocumentToLink(property: property, target: target, kind: kind)
                        }
                }
            }
        }
    }
}

private struct DocumentDetailsForm: View {
    let property: PropertyScreenModel
    let attachment: Attachment
    @State var draft: DocumentDraft
    @State private var working = false
    @State private var message: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField("Title", text: $draft.title)
                    .accessibilityIdentifier("documentTitle")
                LabeledContent("Original filename", value: attachment.filename)
                OpenVocabularyPicker("Kind", value: $draft.kind, choices: DocumentDraft.kinds.map(\.rawValue),
                                     label: { Vocabulary($0).map(DocumentDraft.label) ?? $0 })
                Section("Document date (optional)") {
                    PartialDateFields(draft: $draft.date)
                }
                TextField("Notes", text: $draft.notes, axis: .vertical)
            }
            .recordForm()
            .disabled(working)
            .navigationTitle("Edit document")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(working)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(working)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .alert("Could not save document", isPresented: $message.isPresent) {
                Button("OK", role: .cancel) {}
            } message: { Text(message ?? "") }
        }
        .interactiveDismissDisabled(working)
    }

    private func save() {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            do {
                try await property.updateDocument(attachment.id, draft: draft)
                dismiss()
            } catch {
                message = Phrasing.message(for: error)
            }
        }
    }
}

private struct LinkDocumentForm: View {
    let property: PropertyScreenModel
    let attachment: Attachment

    var body: some View {
        let linked = Set((property.snapshot?.attachments.first { $0.id == attachment.id } ?? attachment).links.map(\.target))
        LinkPicker(title: "Link document") {
            choices("Components", property.components.map { ($0.name, .component($0.id)) }, linked: linked)
            choices("Systems", property.systems.map { ($0.name, .system($0.id)) }, linked: linked)
            choices("Spaces", property.spaces.map { ($0.name, .space($0.id)) }, linked: linked)
            choices("Events", (property.snapshot?.events ?? []).reversed().map {
                ("\($0.title) · \(RecordDate.label($0.occurredOn))", .event($0.id))
            }, linked: linked)
        }
    }

    private func choices(_ title: LocalizedStringKey, _ rows: [(String, AttachmentLinkTarget)], linked: Set<AttachmentLinkTarget>) -> some View {
        let available = rows.filter { !linked.contains($0.1) }
        return Section(title) {
            if available.isEmpty { Text("No additional items").foregroundStyle(.secondary) }
            ForEach(available, id: \.1) { name, target in
                LinkChoice(title: name) { try await property.linkDocument(attachment.id, to: target) }
            }
        }
    }
}

private struct ChooseDocumentToLink: View {
    let property: PropertyScreenModel
    let target: AttachmentLinkTarget
    var kind: Vocabulary?

    var body: some View {
        let available = property.snapshot?.attachments.filter {
            (kind == nil || $0.kind == kind) && !$0.links.contains { $0.target == target }
        } ?? []
        LinkPicker(title: "Link an existing document") {
            if available.isEmpty { Text("No documents available to link.").foregroundStyle(.secondary) }
            ForEach(available) { attachment in
                LinkChoice(title: attachment.title ?? attachment.filename) {
                    try await property.linkDocument(attachment.id, to: target)
                }
            }
        }
    }
}

private struct LinkPicker<Choices: View>: View {
    var title: LocalizedStringKey
    @ViewBuilder var choices: Choices
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List { choices }
                .navigationTitle(title)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                }
        }
    }
}

private struct LinkChoice: View {
    let title: String
    let link: () async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var working = false
    @State private var message: String?

    var body: some View {
        Button(title) {
            working = true
            Task {
                defer { working = false }
                do {
                    try await link()
                    dismiss()
                } catch {
                    message = Phrasing.message(for: error)
                }
            }
        }
        .disabled(working)
        .alert("Could not link document", isPresented: $message.isPresent) {
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? "") }
    }
}

extension PropertyScreenModel {
    func linkTitle(_ target: AttachmentLinkTarget) -> String {
        switch target {
        case .component(let id): snapshot?.components.first { $0.id == id }?.name ?? String(localized: "Component")
        case .system(let id): snapshot?.systems.first { $0.id == id }?.name ?? String(localized: "System")
        case .space(let id): snapshot?.spaces.first { $0.id == id }?.name ?? String(localized: "Space")
        case .event(let id): snapshot?.events.first { $0.id == id }?.title ?? String(localized: "Event")
        }
    }
}
