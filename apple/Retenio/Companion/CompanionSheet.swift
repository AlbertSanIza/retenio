import AVFoundation
import SwiftUI
import Vision
import VisionKit

struct CompanionSheet: View {
    let companion: CompanionConnection
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var scansCode = false
    @State private var pairingToken: String?
    @State private var cameraError: String?

    var body: some View {
        NavigationStack {
            Form {
                if let pairingToken {
                    Section {
                        Button("Connect this screen") {
                            Task {
                                if await companion.pair(pairingToken, theme: AppSettings.shared.theme) {
                                    self.pairingToken = nil
                                }
                            }
                        }
                        Button("Scan another code") { scan() }
                    } footer: {
                        Text("Your Retenio theme will appear on this screen. Connecting it replaces the previous screen.")
                    }
                } else {
                    Section {
                        Button(companion.isPaired ? "Scan a new screen" : "Scan QR code", systemImage: "qrcode.viewfinder") { scan() }
                    } footer: {
                        Text("Open the Retenio website on the screen you want to connect.")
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
                    CompanionScanner { token in
                        pairingToken = token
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
    let onToken: (String) -> Void
    let onFailure: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onToken: onToken) }

    func makeUIViewController(context: Context) -> ScannerHost {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighlightingEnabled: true,
        )
        scanner.delegate = context.coordinator
        return ScannerHost(scanner: scanner, onFailure: onFailure)
    }

    func updateUIViewController(_ controller: ScannerHost, context: Context) {}

    static func dismantleUIViewController(_ controller: ScannerHost, coordinator: Coordinator) {
        controller.scanner.stopScanning()
    }

    final class ScannerHost: UIViewController {
        let scanner: DataScannerViewController
        private let onFailure: () -> Void

        init(scanner: DataScannerViewController, onFailure: @escaping () -> Void) {
            self.scanner = scanner
            self.onFailure = onFailure
            super.init(nibName: nil, bundle: nil)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidLoad() {
            super.viewDidLoad()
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
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onToken: (String) -> Void
        private var finished = false
        init(onToken: @escaping (String) -> Void) { self.onToken = onToken }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !finished else { return }
            for case .barcode(let barcode) in items {
                let prefix = "retenio:companion:"
                guard let code = barcode.payloadStringValue, code.hasPrefix(prefix) else { continue }
                let token = code.dropFirst(prefix.count)
                guard token.utf8.count == 64, token.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
                else { continue }
                finished = true
                scanner.stopScanning()
                onToken(String(token))
                return
            }
        }
    }
}
