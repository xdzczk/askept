#if os(iOS)
@preconcurrency import AVFoundation
import SwiftUI
import UIKit

struct DocumentCamera: View {
    let complete: (Result<PickedPhoto, Error>) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var camera = PhotoCapture()
    @State private var ready = false
    @State private var capturing = false

    static var isAvailable: Bool { AVCaptureDevice.default(for: .video) != nil }

    var body: some View {
        NavigationStack {
            CameraPreview(session: camera.session)
                .accessibilityHidden(true)
                .overlay {
                    if !ready { ProgressView("Starting camera") }
                }
                .navigationTitle("Take a photo")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }.disabled(capturing)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Capture", systemImage: "camera") {
                            capturing = true
                            camera.capture { result in
                                Task { @MainActor in complete(result) }
                            }
                        }
                        .disabled(!ready || capturing)
                    }
                }
        }
        .interactiveDismissDisabled(capturing)
        .task {
            guard await AVCaptureDevice.requestAccess(for: .video) else {
                complete(.failure(FormError.cameraPermission))
                return
            }
            do {
                try await camera.start()
                if Task.isCancelled { camera.stop() } else { ready = true }
            } catch {
                if !Task.isCancelled { complete(.failure(error)) }
            }
        }
        .onDisappear { camera.stop() }
    }
}

private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> Preview {
        let view = Preview()
        view.preview.videoGravity = .resizeAspect
        view.preview.session = session
        return view
    }

    func updateUIView(_ view: Preview, context: Context) {}

    final class Preview: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer {
            guard let preview = layer as? AVCaptureVideoPreviewLayer else {
                return AVCaptureVideoPreviewLayer()
            }
            return preview
        }
    }
}

/// Session configuration and capture requests run on one serial queue.
private final class PhotoCapture: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "AsKept camera")
    private let output = AVCapturePhotoOutput()
    private var completion: (@Sendable (Result<PickedPhoto, Error>) -> Void)?

    func start() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
                        ?? AVCaptureDevice.default(for: .video) else { throw FormError.cameraUnavailable }
                    let input = try AVCaptureDeviceInput(device: device)
                    guard self.session.canAddInput(input), self.session.canAddOutput(self.output) else {
                        throw FormError.cameraUnavailable
                    }
                    self.session.beginConfiguration()
                    self.session.sessionPreset = .photo
                    self.session.addInput(input)
                    self.session.addOutput(self.output)
                    self.session.commitConfiguration()
                    self.session.startRunning()
                    guard self.session.isRunning else { throw FormError.cameraUnavailable }
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func stop() {
        queue.async { self.session.stopRunning() }
    }

    func capture(_ complete: @escaping @Sendable (Result<PickedPhoto, Error>) -> Void) {
        queue.async {
            guard self.session.isRunning else {
                complete(.failure(FormError.cameraUnavailable))
                return
            }
            self.completion = complete
            let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
            self.output.capturePhoto(with: settings, delegate: self)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let result = Result {
            if let error { throw error }
            guard let bytes = photo.fileDataRepresentation() else { throw FormError.cameraUnavailable }
            return try PickedPhoto(captured: bytes, filename: "Photo-\(UUID().uuidString.prefix(8)).jpg")
        }
        queue.async {
            self.completion?(result)
            self.completion = nil
        }
    }
}
#endif
