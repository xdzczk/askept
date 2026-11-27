import SwiftUI
#if os(macOS)
import QuickLookUI
#else
import QuickLook
#endif

struct DocumentPreview: View {
    let file: DocumentFile
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if Self.canPreview(file.url) {
                    NativeDocumentPreview(url: file.url)
                } else {
                    ContentUnavailableView("Preview unavailable", systemImage: "doc")
                }
            }
            .navigationTitle("Document preview")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                        .accessibilityIdentifier("closeDocumentPreview")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 500, minHeight: 400)
        #endif
    }

    private static func canPreview(_ url: URL) -> Bool {
        #if os(macOS)
        !url.pathExtension.isEmpty
        #else
        QLPreviewController.canPreview(url as NSURL)
        #endif
    }
}

#if os(macOS)
private struct NativeDocumentPreview: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> NSView {
        guard let preview = QLPreviewView(frame: .zero, style: .normal) else {
            return NSTextField(labelWithString: String(localized: "Preview unavailable"))
        }
        preview.autostarts = false
        preview.shouldCloseWithWindow = false
        preview.previewItem = url as NSURL
        return preview
    }

    func updateNSView(_ view: NSView, context: Context) {}

    static func dismantleNSView(_ view: NSView, coordinator: ()) {
        (view as? QLPreviewView)?.close()
    }
}
#else
private struct NativeDocumentPreview: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Source { Source(url: url) }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let preview = QLPreviewController()
        preview.dataSource = context.coordinator
        return preview
    }

    func updateUIViewController(_ preview: QLPreviewController, context: Context) {}

    final class Source: NSObject, QLPreviewControllerDataSource {
        let url: URL

        init(url: URL) { self.url = url }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            url as NSURL
        }
    }
}
#endif
