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
    }

    private func library(_ property: PropertyScreenModel, snapshot: RecordSnapshot) -> some View {
        let visible = snapshot.attachments.filter { (kind == nil || $0.kind == kind) && scope.includes($0) }
        let choices = DocumentScope.choices(snapshot)
        let kinds = Set(snapshot.attachments.map(\.kind)).sorted { $0.rawValue < $1.rawValue }
        return List {
            if property.canEdit {
                Section {
                    DocumentIntake(property: property)
                }
            }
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
            if visible.isEmpty {
                ContentUnavailableView(
                    kind == nil && scope == .all ? "No documents yet" : "No matching documents",
                    systemImage: "doc",
                    description: kind == nil && scope == .all
                        ? Text("Add invoices, photos, and manuals to your property record.") : nil
                )
            }
            ForEach(visible) { attachment in
                NavigationLink {
                    DocumentDetail(property: property, id: attachment.id)
                } label: {
                    DocumentRow(property: property, attachment: attachment, showsLinks: true)
                }
                .accessibilityIdentifier("document-\(attachment.id.rawValue)")
            }
        }
        .modifier(DocumentDrop(property: property))
        .onChange(of: choices.map(\.id)) { _, ids in
            if case .linked(let target) = scope, !ids.contains(target) { scope = .all }
        }
    }
}

private enum DocumentScope: Hashable {
    case all
    case property
    case linked(AttachmentLinkTarget)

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
    @State private var thumbnail: CGImage?

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let thumbnail {
                    Image(decorative: thumbnail, scale: 1).resizable().scaledToFit()
                } else {
                    Image(systemName: "doc").font(.title3).foregroundStyle(.secondary)
                }
            }
            .frame(width: 36, height: 40)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(attachment.title ?? attachment.filename)
                Text(DocumentDraft.label(attachment.kind))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let date = attachment.documentDate {
                    Text(RecordDate.label(date)).font(.caption).foregroundStyle(.secondary)
                }
                if showsLinks && !attachment.links.isEmpty {
                    let count = attachment.links.count
                    Text(count == 1 ? "Linked to one item" : "Linked to \(count) items")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .task(id: attachment.sha256) {
            thumbnail = nil
            do { thumbnail = try await DocumentThumbnail.load(attachment, property: property) }
            catch {
                // The document remains available through the row even when a thumbnail is unavailable.
            }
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
        .disabled(working)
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
