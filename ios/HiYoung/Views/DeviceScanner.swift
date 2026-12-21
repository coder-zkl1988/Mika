import SwiftUI
import Vision
import VisionKit

struct DeviceScanner: UIViewControllerRepresentable {
    let completion: @MainActor (LocalDesktop?) -> Void
    static var available: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }
    func makeCoordinator() -> Coordinator { Coordinator(completion) }
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])], recognizesMultipleItems: false, isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        let coordinator = context.coordinator
        Task { @MainActor in
            do { try scanner.startScanning() } catch { coordinator.finish(nil) }
        }
        return scanner
    }
    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}
    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) {
        controller.stopScanning()
        controller.delegate = nil
    }
    @MainActor final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        private var completion: (@MainActor (LocalDesktop?) -> Void)?
        init(_ completion: @escaping @MainActor (LocalDesktop?) -> Void) { self.completion = completion }
        func finish(_ address: LocalDesktop?) {
            let send = completion
            completion = nil
            send?(address)
        }
        func dataScanner(_ scanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in addedItems {
                if case .barcode(let code) = item, let raw = code.payloadStringValue, let address = LocalDesktop(raw) {
                    scanner.stopScanning()
                    finish(address)
                    return
                }
            }
        }
        func dataScanner(
            _ scanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable
        ) { finish(nil) }
    }
}
