@preconcurrency import AVFoundation
import SwiftUI

/// The camera behind the alarm: how soon the first frame comes after the button on the lock screen.
final class Lens: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "lens")
    private var asked = Date()
    private var seen = false

    func open(asked: Date) {
        queue.async { [self] in
            self.asked = asked
            seen = false
            if session.inputs.isEmpty {
                guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                      let input = try? AVCaptureDeviceInput(device: device)
                else { return Journal.note("камеры нет") }
                let output = AVCaptureVideoDataOutput()
                output.setSampleBufferDelegate(self, queue: queue)
                session.beginConfiguration()
                session.sessionPreset = .photo
                if session.canAddInput(input) { session.addInput(input) }
                if session.canAddOutput(output) { session.addOutput(output) }
                session.commitConfiguration()
            }
            if !session.isRunning { session.startRunning() }
        }
    }

    func close() { queue.async { [self] in if session.isRunning { session.stopRunning() } } }

    func captureOutput(_: AVCaptureOutput, didOutput _: CMSampleBuffer, from _: AVCaptureConnection) {
        guard !seen else { return }
        seen = true
        Journal.note("камера: первый кадр через \(Int(Date().timeIntervalSince(asked) * 1000)) мс")
    }
}

struct Preview: UIViewRepresentable {
    let session: AVCaptureSession

    final class Screen: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    }

    func makeUIView(context _: Context) -> Screen {
        let view = Screen()
        let layer = view.layer as? AVCaptureVideoPreviewLayer
        layer?.session = session
        layer?.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_: Screen, context _: Context) {}
}
