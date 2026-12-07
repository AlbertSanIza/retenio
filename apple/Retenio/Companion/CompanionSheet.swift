import AVFoundation
import SwiftUI
import Vision
import VisionKit

struct CompanionSheet: View {
    let companion: CompanionConnection
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var scansCode = false
    @State private var screenId: String?
    @State private var cameraError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let screenId {
                        Button("Connect this screen") {
                            Task {
                                if await companion.pair(screenId, theme: AppSettings.shared.theme) {
                                    self.screenId = nil
                                }
                            }
                        }
                    }
                    Button("Scan QR code", systemImage: "qrcode.viewfinder", action: scan)
                } footer: {
                    if screenId == nil {
                        Text("Open the Retenio website on the screen you want to connect.")
                    } else {
                        Text("Your Retenio theme will appear on this screen. Connecting it replaces the previous screen.")
                    }
                }
                if companion.isPaired {
                    Section {
                        Button("Disconnect screen", role: .destructive) { Task { await companion.disconnect() } }
                    } header: {
                        Text("Screen paired")
                    }
                }
                if let message = cameraError ?? companion.errorMessage {
                    Section {
                        Text(message)
                        if AVCaptureDevice.authorizationStatus(for: .video) == .denied,
                            let url = URL(string: UIApplication.openSettingsURLString)
                        {
                            Button("Open Settings") { openURL(url) }
                        }
                    }
                }
            }
            .disabled(companion.isUpdating)
            .navigationTitle("Web companion")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $scansCode) {
                NavigationStack {
                    CompanionScanner { id in
                        screenId = id
                        scansCode = false
                    } onFailure: {
                        scansCode = false
                        cameraError = "The QR scanner couldn't start. Try again."
                    }
                    .ignoresSafeArea(edges: .bottom)
                    .navigationTitle("Scan Retenio QR code")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { scansCode = false } }
                    }
                }
            }
        }
        .onAppear { companion.clearError() }
        .task { await companion.syncTheme(AppSettings.shared.theme) }
    }

    private func scan() {
        cameraError = nil
        companion.clearError()
        Task {
            guard DataScannerViewController.isSupported else {
                cameraError = "QR scanning is unavailable on this device."
                return
            }
            guard await AVCaptureDevice.requestAccess(for: .video) else {
                cameraError = "Allow camera access to scan the pairing code."
                return
            }
            guard DataScannerViewController.isAvailable else {
                cameraError = "The camera is unavailable. Try again."
                return
            }
            scansCode = true
        }
    }
}

private struct CompanionScanner: UIViewControllerRepresentable {
    let onScreenID: (String) -> Void
    let onFailure: () -> Void

    func makeUIViewController(context: Context) -> ScannerHost {
        ScannerHost(onScreenID: onScreenID, onFailure: onFailure)
    }

    func updateUIViewController(_ controller: ScannerHost, context: Context) {}

    final class ScannerHost: UIViewController, DataScannerViewControllerDelegate {
        private let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            isHighlightingEnabled: true,
        )
        private let onScreenID: (String) -> Void
        private let onFailure: () -> Void

        init(onScreenID: @escaping (String) -> Void, onFailure: @escaping () -> Void) {
            self.onScreenID = onScreenID
            self.onFailure = onFailure
            super.init(nibName: nil, bundle: nil)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidLoad() {
            super.viewDidLoad()
            scanner.delegate = self
            addChild(scanner)
            scanner.view.frame = view.bounds
            scanner.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(scanner.view)
            scanner.didMove(toParent: self)
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            do { try scanner.startScanning() } catch { onFailure() }
        }

        override func viewWillDisappear(_ animated: Bool) {
            scanner.stopScanning()
            super.viewWillDisappear(animated)
        }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            guard scanner.isScanning else { return }
            let prefix = "retenio:companion:"
            for case .barcode(let barcode) in items {
                guard let code = barcode.payloadStringValue, code.hasPrefix(prefix) else { continue }
                let screenID = code.dropFirst(prefix.count)
                guard !screenID.isEmpty else { continue }
                scanner.stopScanning()
                onScreenID(String(screenID))
                return
            }
        }
    }
}
