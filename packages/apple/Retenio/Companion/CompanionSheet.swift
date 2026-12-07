import AVFoundation
import SwiftUI
import Vision
import VisionKit

struct CompanionSheet: View {
    let companion: CompanionConnection
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var cameraReady = false
    @State private var cameraError: String?

    var body: some View {
        let shouldPrepareCamera = scenePhase == .active && companion.screenID == nil
        NavigationStack {
            Group {
                if let screenID = companion.screenID {
                    connection(screenID: screenID)
                } else if let message = cameraError ?? companion.errorMessage {
                    ContentUnavailableView {
                        Label("Companion", systemImage: "qrcode.viewfinder")
                    } description: {
                        Text(message)
                    } actions: {
                        if AVCaptureDevice.authorizationStatus(for: .video) == .denied,
                            let url = URL(string: UIApplication.openSettingsURLString)
                        {
                            Button("Open Settings") { openURL(url) }
                        } else if cameraReady {
                            Button("Try Again") {
                                cameraError = nil
                                companion.clearError()
                            }
                        }
                    }
                } else if companion.isUpdating {
                    ProgressView()
                } else if cameraReady {
                    CompanionScanner { screenID in
                        Task {
                            if await companion.pair(screenID, theme: AppSettings.shared.theme) {
                                dismiss()
                            }
                        }
                    } onFailure: {
                        cameraError = "The QR scanner couldn’t start. Try again."
                    }
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 24))
                    .padding(24)
                } else {
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("Companion")
            .navigationBarTitleDisplayMode(.inline)
        }
        .retenioSheet(.fraction(0.55))
        .onAppear { companion.clearError() }
        .task(id: shouldPrepareCamera) {
            if shouldPrepareCamera {
                await prepareCamera()
            }
        }
    }

    private func connection(screenID: String) -> some View {
        Form {
            Section("Connection") {
                Label("Connected", systemImage: "checkmark.circle")
                LabeledContent("ID") {
                    Text(screenID.suffix(8)).monospaced()
                }
                Button("Disconnect", role: .destructive) {
                    Task { await companion.disconnect() }
                }
                .disabled(companion.isUpdating)
                if let message = companion.errorMessage {
                    Text(message).foregroundStyle(.secondary)
                }
            }
            .listRowBackground(Rectangle().fill(.fill.quaternary))
        }
        .scrollContentBackground(.hidden)
    }

    private func prepareCamera() async {
        cameraError = nil
        cameraReady = false
        guard DataScannerViewController.isSupported else {
            cameraError = "QR scanning is unavailable on this device."
            return
        }
        let granted = await AVCaptureDevice.requestAccess(for: .video)
        guard !Task.isCancelled else { return }
        guard granted else {
            cameraError = "Allow camera access to scan the pairing code."
            return
        }
        guard DataScannerViewController.isAvailable else {
            cameraError = "The camera is unavailable."
            return
        }
        cameraReady = true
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
            for case .barcode(let barcode) in items {
                guard let code = barcode.payloadStringValue,
                    let match = code.wholeMatch(of: #/retenio:companion:([0-9a-f]{64})/#)
                else { continue }
                scanner.stopScanning()
                onScreenID(String(match.1))
                return
            }
        }
    }
}
