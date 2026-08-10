//
//  ScannerSheet.swift
//  myDeviceRecords
//
//  Camera capture for the three identifiers that arrive as barcodes: the two
//  IMEIs and the ICCID. Typing fifteen digits off a box by hand is where wrong
//  records come from, and a mistyped IMEI passes the Luhn check one time in
//  ten — often enough that it can't be relied on to catch the slip.
//
//  Two implementations behind one view. iOS and iPadOS get VisionKit's
//  DataScannerViewController, which brings its own guidance, highlighting and
//  autofocus behaviour. AppKit has no equivalent, so macOS runs the capture
//  session itself and puts each frame through Vision — which also means a Mac
//  scans through Continuity Camera, since an iPhone acting as one is just
//  another capture device.
//
//  Neither accepts "whatever it read": both hand every payload to
//  `ScanField.value(in:)` and keep looking until one has the shape of the field
//  being filled. See ScanField for why that matters on a label carrying five
//  barcodes.
//

import SwiftUI

#if os(iOS)
import VisionKit
#elseif os(macOS)
import AVFoundation
import Vision
#endif

struct ScannerSheet: View {
    let field: ScanField
    /// Handed the finished value — already digits, already validated.
    var onCapture: (String) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var captured: String?
    /// Set when the camera can't be used at all, and shown in place of it.
    @State private var unavailable: String?

    var body: some View {
        NavigationStack {
            ZStack {
                if let unavailable {
                    unavailableView(unavailable)
                } else {
                    LiveScanner(field: field, onFound: accept) { reason in
                        self.unavailable = reason
                    }
                    .ignoresSafeArea(edges: .bottom)

                    VStack {
                        Spacer()
                        guidance
                    }
                    .padding(20)
                }
            }
            .navigationTitle(field.title)
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .sensoryFeedback(.success, trigger: captured) { _, new in new != nil }
        }
    }

    // MARK: - Overlays

    /// States what is being looked for, so a scan that isn't landing reads as
    /// "this is the wrong barcode" rather than "the camera is broken".
    private var guidance: some View {
        VStack(spacing: 4) {
            if let captured {
                Label(captured, systemImage: "checkmark.circle.fill")
                    .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                    .foregroundStyle(.green)
            } else {
                Text(field.prompt).font(.subheadline.weight(.semibold))
                Text(field.expectation).font(.caption).foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(.thinMaterial, in: .rect(cornerRadius: 16, style: .continuous))
    }

    private func unavailableView(_ reason: String) -> some View {
        EmptyStateView(
            title: "Camera unavailable",
            message: reason,
            symbol: "video.slash",
            actionTitle: "Enter It by Hand",
            action: { dismiss() }
        )
        .padding(24)
    }

    // MARK: - Capture

    /// First valid read wins and closes the sheet. Holding it open for a
    /// confirmation tap would mean the next frame could overwrite what is on
    /// screen while the user is deciding.
    private func accept(_ value: String) {
        guard captured == nil else { return }
        captured = value
        onCapture(value)
        // Long enough for the value to register as read, short enough not to
        // feel like a wait.
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            dismiss()
        }
    }
}

// MARK: - iOS / iPadOS

#if os(iOS)

/// VisionKit's scanner, which owns its own camera session and overlay.
private struct LiveScanner: UIViewControllerRepresentable {
    let field: ScanField
    let onFound: (String) -> Void
    let onUnavailable: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(field: field, onFound: onFound) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            // Text as well as barcodes: plenty of labels print the number
            // legibly and let the barcode wear off. A misread digit fails the
            // shape check, so the looser source can't produce a wrong value —
            // barcodes are still preferred within each batch.
            recognizedDataTypes: [.barcode(symbologies: ScanSymbology.supported), .text()],
            qualityLevel: .accurate,
            recognizesMultipleItems: true,
            isHighFrameRateTrackingEnabled: false,
            isGuidanceEnabled: true,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        guard !context.coordinator.isScanning else { return }

        guard DataScannerViewController.isSupported else {
            onUnavailable("This device can't run the live scanner. Type the number in instead.")
            return
        }
        guard DataScannerViewController.isAvailable else {
            onUnavailable("Camera access is off for this app. Turn it on in Settings, or type the number in.")
            return
        }

        do {
            try scanner.startScanning()
            context.coordinator.isScanning = true
        } catch {
            onUnavailable(error.localizedDescription)
        }
    }

    static func dismantleUIViewController(
        _ scanner: DataScannerViewController,
        coordinator: Coordinator
    ) {
        scanner.stopScanning()
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        private let field: ScanField
        private let onFound: (String) -> Void
        var isScanning = false
        private var hasFound = false

        init(field: ScanField, onFound: @escaping (String) -> Void) {
            self.field = field
            self.onFound = onFound
        }

        func dataScanner(
            _ scanner: DataScannerViewController,
            didAdd addedItems: [RecognizedItem],
            allItems: [RecognizedItem]
        ) {
            consider(allItems)
        }

        func dataScanner(
            _ scanner: DataScannerViewController,
            didUpdate updatedItems: [RecognizedItem],
            allItems: [RecognizedItem]
        ) {
            consider(allItems)
        }

        /// Barcodes first: a decoded barcode is exact, where recognised text is
        /// a reading. Both still have to match the field's shape.
        private func consider(_ items: [RecognizedItem]) {
            guard !hasFound else { return }

            let barcodes = items.compactMap { item -> String? in
                if case .barcode(let barcode) = item { return barcode.payloadStringValue }
                return nil
            }
            let texts = items.compactMap { item -> String? in
                if case .text(let text) = item { return text.transcript }
                return nil
            }

            for payload in barcodes + texts {
                if let value = field.value(in: payload) {
                    hasFound = true
                    onFound(value)
                    return
                }
            }
        }
    }
}

#endif

// MARK: - macOS

#if os(macOS)

/// A capture session and a Vision pass per sampled frame.
private struct LiveScanner: NSViewControllerRepresentable {
    let field: ScanField
    let onFound: (String) -> Void
    let onUnavailable: (String) -> Void

    func makeNSViewController(context: Context) -> MacScannerController {
        MacScannerController(field: field, onFound: onFound, onUnavailable: onUnavailable)
    }

    func updateNSViewController(_ controller: MacScannerController, context: Context) {}

    static func dismantleNSViewController(_ controller: MacScannerController, coordinator: ()) {
        controller.stop()
    }
}

/// Hosts the preview layer and owns the session's lifetime.
final class MacScannerController: NSViewController {
    private let field: ScanField
    private let onFound: (String) -> Void
    private let onUnavailable: (String) -> Void

    private let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let queue = DispatchQueue(label: "com.onekube.myDeviceRecords.scanner")
    private var reader: BarcodeFrameReader?

    init(
        field: ScanField,
        onFound: @escaping (String) -> Void,
        onUnavailable: @escaping (String) -> Void
    ) {
        self.field = field
        self.onFound = onFound
        self.onUnavailable = onUnavailable
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func loadView() { view = PreviewView() }

    override func viewDidAppear() {
        super.viewDidAppear()
        Task { await start() }
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        stop()
    }

    func stop() {
        guard session.isRunning else { return }
        // The session's own stop blocks until the last frame is drained, which
        // is long enough to hitch a sheet dismissal if done on the main thread.
        let session = session
        queue.async { session.stopRunning() }
    }

    private func start() async {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            break
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .video) else {
                onUnavailable("Camera access was declined. Type the number in instead.")
                return
            }
        default:
            onUnavailable(
                "Camera access is off for this app. Turn it on in System Settings › Privacy & Security › Camera."
            )
            return
        }

        guard let device = AVCaptureDevice.default(for: .video) else {
            onUnavailable(
                "No camera found. Connect one — an iPhone works over Continuity Camera — or type the number in."
            )
            return
        }

        guard
            let input = try? AVCaptureDeviceInput(device: device),
            session.canAddInput(input),
            session.canAddOutput(output)
        else {
            onUnavailable("That camera couldn't be opened. Type the number in instead.")
            return
        }

        let reader = BarcodeFrameReader(field: field) { [weak self] value in
            self?.onFound(value)
        }
        self.reader = reader

        session.beginConfiguration()
        session.sessionPreset = .high
        session.addInput(input)
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(reader, queue: queue)
        session.addOutput(output)
        session.commitConfiguration()

        (view as? PreviewView)?.attach(session)

        let session = session
        queue.async { session.startRunning() }
    }
}

/// The preview layer *is* the view's backing layer, so it resizes with the
/// window without a layout pass of our own.
private final class PreviewView: NSView {
    private let previewLayer = AVCaptureVideoPreviewLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        previewLayer.videoGravity = .resizeAspectFill
        previewLayer.backgroundColor = NSColor.black.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func makeBackingLayer() -> CALayer { previewLayer }

    func attach(_ session: AVCaptureSession) { previewLayer.session = session }
}

/// Runs Vision over sampled frames off the main thread.
///
/// `nonisolated` and its own class rather than a method on the controller: the
/// delegate callback arrives on the capture queue, and everything it touches —
/// the request, the seen flag — stays on that queue.
private nonisolated final class BarcodeFrameReader: NSObject,
                                                    AVCaptureVideoDataOutputSampleBufferDelegate {
    private let field: ScanField
    private let onFound: @MainActor (String) -> Void
    private var hasFound = false
    private var frameIndex = 0

    /// Vision is run on roughly every sixth frame. At capture rate it would
    /// burn a core for no gain — a barcode stays in shot far longer than
    /// 200ms, and a missed frame costs nothing.
    private static let sampleEvery = 6

    init(field: ScanField, onFound: @escaping @MainActor (String) -> Void) {
        self.field = field
        self.onFound = onFound
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard !hasFound else { return }
        frameIndex += 1
        guard frameIndex % Self.sampleEvery == 0 else { return }
        guard let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let request = VNDetectBarcodesRequest()
        request.symbologies = ScanSymbology.supported

        let handler = VNImageRequestHandler(cvPixelBuffer: pixels, orientation: .up)
        guard (try? handler.perform([request])) != nil else { return }

        for observation in request.results ?? [] {
            guard let payload = observation.payloadStringValue,
                  let value = field.value(in: payload) else { continue }
            hasFound = true
            let onFound = onFound
            Task { @MainActor in onFound(value) }
            return
        }
    }
}

#endif
