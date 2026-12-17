import AVFoundation
import Photos
import SwiftUI

final class CameraManager: NSObject, ObservableObject, AVCaptureFileOutputRecordingDelegate {
    let session = AVCaptureSession()
    private let movieOutput = AVCaptureMovieFileOutput()
    private let sessionQueue = DispatchQueue(label: "tennis.camera.session")

    @Published var isRecording = false
    @Published var statusText = "Ready"

    override init() {
        super.init()
        configurePermissionsAndSession()
    }

    private func configurePermissionsAndSession() {
        AVCaptureDevice.requestAccess(for: .video) { granted in
            guard granted else {
                DispatchQueue.main.async { self.statusText = "Camera denied" }
                return
            }
            AVCaptureDevice.requestAccess(for: .audio) { audioGranted in
                guard audioGranted else {
                    DispatchQueue.main.async { self.statusText = "Mic denied" }
                    return
                }
                self.sessionQueue.async {
                    self.setupSession()
                }
            }
        }
    }

    private func setupSession() {
        session.beginConfiguration()
        session.sessionPreset = .hd1920x1080

        guard
            let videoDevice = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
            let videoInput = try? AVCaptureDeviceInput(device: videoDevice),
            session.canAddInput(videoInput)
        else {
            DispatchQueue.main.async { self.statusText = "No back camera" }
            session.commitConfiguration()
            return
        }
        session.addInput(videoInput)

        if let audioDevice = AVCaptureDevice.default(for: .audio),
           let audioInput = try? AVCaptureDeviceInput(device: audioDevice),
           session.canAddInput(audioInput) {
            session.addInput(audioInput)
        }

        if session.canAddOutput(movieOutput) {
            session.addOutput(movieOutput)
        }

        session.commitConfiguration()
        session.startRunning()
    }

    func toggleRecording() {
        sessionQueue.async {
            if self.movieOutput.isRecording {
                self.movieOutput.stopRecording()
            } else {
                let outputURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("tennis_\(Int(Date().timeIntervalSince1970)).mov")
                self.movieOutput.startRecording(to: outputURL, recordingDelegate: self)
                DispatchQueue.main.async {
                    self.isRecording = true
                    self.statusText = "Recording..."
                }
            }
        }
    }

    func fileOutput(_ output: AVCaptureFileOutput,
                    didFinishRecordingTo outputFileURL: URL,
                    from connections: [AVCaptureConnection],
                    error: Error?) {
        DispatchQueue.main.async {
            self.isRecording = false
            self.statusText = error == nil ? "Saving to Photos..." : "Error: \(error!.localizedDescription)"
        }

        guard error == nil else { return }

        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async { self.statusText = "Photos access denied" }
                return
            }
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: outputFileURL)
            } completionHandler: { success, saveError in
                DispatchQueue.main.async {
                    self.statusText = success ? "Saved to Photos!" : "Save failed: \(saveError?.localizedDescription ?? "unknown")"
                }
                try? FileManager.default.removeItem(at: outputFileURL)
            }
        }
    }
}
