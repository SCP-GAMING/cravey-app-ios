import AVFoundation
import ImageIO
import CraveyCore
import PDFKit
import QuickLook
import Speech
import SwiftUI
import UniformTypeIdentifiers

struct CameraPicker: UIViewControllerRepresentable {
    enum Mode: String, Identifiable {
        case photo, video
        var id: String { rawValue }
    }

    let mode: Mode
    var onImage: (UIImage) -> Void
    var onVideo: (URL) -> Void
    /// Called when the camera is closed without taking anything.
    var onCancel: () -> Void = {}
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraDevice = .rear
        picker.mediaTypes = mode == .photo ? ["public.image"] : ["public.movie"]
        picker.cameraCaptureMode = mode == .photo ? .photo : .video
        picker.videoQuality = .typeHigh
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.onCancel()
            parent.dismiss()
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage {
                parent.onImage(image)
            } else if let url = info[.mediaURL] as? URL {
                parent.onVideo(url)
            }
            parent.dismiss()
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let urls: [URL]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: urls, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct ExportPicker: UIViewControllerRepresentable {
    let urls: [URL]
    var onDone: (Bool) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forExporting: urls, asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onDone: (Bool) -> Void
        init(onDone: @escaping (Bool) -> Void) { self.onDone = onDone }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { onDone(false) }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { onDone(true) }
    }
}

struct FilesPicker: UIViewControllerRepresentable {
    let url: URL
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(dismiss: dismiss) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let dismiss: DismissAction
        init(dismiss: DismissAction) { self.dismiss = dismiss }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { dismiss() }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { dismiss() }
    }
}

struct QuickLookPreview: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator(url: url) }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: QLPreviewController, context: Context) {}

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            url as NSURL
        }
    }
}

struct GallerySlides: Identifiable {
    let urls: [URL]
    let start: Int
    let id = UUID()
}

/// The job's photos and videos in Apple's built-in viewer: swipe between them,
/// pinch to zoom, and videos play in place. Opened full screen with a Done button.
struct QuickLookGallery: UIViewControllerRepresentable {
    let urls: [URL]
    let start: Int
    let onDone: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(urls: urls, onDone: onDone) }

    func makeUIViewController(context: Context) -> UINavigationController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        controller.currentPreviewItemIndex = min(max(start, 0), max(urls.count - 1, 0))
        controller.navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .done,
            target: context.coordinator,
            action: #selector(Coordinator.done)
        )
        return UINavigationController(rootViewController: controller)
    }

    func updateUIViewController(_ controller: UINavigationController, context: Context) {}

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let urls: [URL]
        let onDone: () -> Void
        init(urls: [URL], onDone: @escaping () -> Void) {
            self.urls = urls
            self.onDone = onDone
        }
        @objc func done() { onDone() }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { urls.count }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            urls[index] as NSURL
        }
    }
}

enum ThumbnailLoader {
    static func image(for url: URL, kind: MediaKind) async -> UIImage? {
        switch kind {
        case .photo, .receipt:
            // A small copy for the list. Loading every full-size photo to draw a thumbnail
            // used a lot of memory in a job with many photos.
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 360,
            ]
            if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
               let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                return UIImage(cgImage: small)
            }
            return UIImage(contentsOfFile: url.path)
        case .video:
            let asset = AVURLAsset(url: url)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 192, height: 192)
            let time = CMTime(seconds: 0, preferredTimescale: 600)
            return (try? generator.copyCGImage(at: time, actualTime: nil)).map(UIImage.init)
        case .pdf:
            guard let document = PDFDocument(url: url), let page = document.page(at: 0) else { return nil }
            let bounds = page.bounds(for: .mediaBox)
            let scale = 192 / max(bounds.width, bounds.height)
            let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
            return page.thumbnail(of: size, for: .mediaBox)
        }
    }
}

/// One dictation for the whole app. It lives outside the screens, so a screen redrawing while
/// someone talks (every keystroke in the work order or rewrite saves the job and redraws it)
/// can't stop it or lose the words. Words show in the field while you speak; tapping Stop keeps
/// everything heard so far; a short pause ends it on its own.
@MainActor
final class Dictation: ObservableObject {
    static let shared = Dictation()

    /// The field that is listening right now, or nil.
    @Published private(set) var activeField: String?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")) ?? SFSpeechRecognizer()
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var tapInstalled = false
    private var write: ((String) -> Void)?
    private var base = ""
    private var heard = ""
    private var silence: Task<Void, Never>?
    private var limit: Task<Void, Never>?
    private var generation = 0

    func isListening(_ field: String) -> Bool { activeField == field }

    /// Starts listening for `field`, or stops if that field is already listening.
    /// `current` is the field's text when Speak is tapped; `write` puts the new text back.
    func toggle(field: String, current: String, write: @escaping (String) -> Void, fail: @escaping (String) -> Void) {
        if activeField == field {
            finish()
            return
        }
        finish()
        SFSpeechRecognizer.requestAuthorization { status in
            Task { @MainActor in
                guard status == .authorized else {
                    fail("Speech is turned off for this app. Turn on Speech Recognition in Settings > The Cravey App.")
                    return
                }
                AVAudioSession.sharedInstance().requestRecordPermission { allowed in
                    Task { @MainActor in
                        guard allowed else {
                            fail("The microphone is turned off for this app. Turn it on in Settings > The Cravey App.")
                            return
                        }
                        self.start(field: field, current: current, write: write, fail: fail)
                    }
                }
            }
        }
    }

    private func start(field: String, current: String, write: @escaping (String) -> Void, fail: @escaping (String) -> Void) {
        guard let recognizer, recognizer.isAvailable else {
            fail("Speech input isn't available right now. Check the internet connection and try again.")
            return
        }
        generation += 1
        let mine = generation
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        self.request = request
        self.write = write
        base = current
        heard = ""
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0 else {
                fail("Speech input isn't available on this phone.")
                teardown()
                return
            }
            if tapInstalled { input.removeTap(onBus: 0) }
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                request.append(buffer)
            }
            tapInstalled = true
            engine.prepare()
            try engine.start()
        } catch {
            fail("Couldn't start speech input.")
            teardown()
            return
        }
        activeField = field
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let final = result?.isFinal ?? false
            Task { @MainActor [weak self] in
                guard let self, self.generation == mine else { return }
                if let text, !text.isEmpty {
                    self.heard = text
                    self.write?(appendSpoken(current: self.base, spoken: text))
                    self.restartSilenceTimer(mine)
                }
                if final || error != nil {
                    self.teardown()
                }
            }
        }
        // Nobody talks for a full minute into one box; stop so the mic doesn't stay on.
        limit = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            guard let self, self.generation == mine else { return }
            self.finish()
        }
        restartSilenceTimer(mine)
    }

    /// Stops listening and keeps every word heard so far.
    func finish() {
        guard activeField != nil else { return }
        if !heard.isEmpty { write?(appendSpoken(current: base, spoken: heard)) }
        teardown()
    }

    private func restartSilenceTimer(_ mine: Int) {
        silence?.cancel()
        // Wait longer before anything is heard, so there's time to start talking.
        let wait: UInt64 = heard.isEmpty ? 8_000_000_000 : 2_500_000_000
        silence = Task { [weak self] in
            try? await Task.sleep(nanoseconds: wait)
            if Task.isCancelled { return }
            guard let self, self.generation == mine else { return }
            self.finish()
        }
    }

    private func teardown() {
        generation += 1
        silence?.cancel()
        limit?.cancel()
        silence = nil
        limit = nil
        if engine.isRunning { engine.stop() }
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        write = nil
        heard = ""
        activeField = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
