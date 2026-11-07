import Foundation
import Speech
import AVFoundation

/// Wraps SFSpeechRecognizer for voice-to-text dictation in Research Chat.
/// Streams recognized text via AsyncStream, handles permissions and errors.
@MainActor
final class SpeechRecognitionService: NSObject {
    
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let audioEngine = AVAudioEngine()
    
    private var continuation: AsyncStream<String>.Continuation?
    
    enum SpeechError: LocalizedError {
        case notAuthorized
        case recognizerUnavailable
        case audioEngineFailure
        case alreadyRecording
        
        var errorDescription: String? {
            switch self {
            case .notAuthorized:
                return "Microphone or speech recognition access denied. Enable in System Settings > Privacy & Security."
            case .recognizerUnavailable:
                return "Speech recognition is not available on this device."
            case .audioEngineFailure:
                return "Could not start audio recording."
            case .alreadyRecording:
                return "Already recording."
            }
        }
    }
    
    /// Request permissions for speech recognition and microphone.
    /// Call this before starting recognition.
    func requestPermissions() async throws {
        // Request speech recognition authorization
        let authStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
        
        guard authStatus == .authorized else {
            throw SpeechError.notAuthorized
        }
        
        // Check microphone authorization status
        let micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        
        switch micStatus {
        case .notDetermined:
            // First time - request access (shows system dialog)
            let granted = await AVCaptureDevice.requestAccess(for: .audio)
            guard granted else {
                throw SpeechError.notAuthorized
            }
        case .authorized:
            // Already granted, proceed
            break
        case .denied, .restricted:
            // User denied or restricted - throw error
            throw SpeechError.notAuthorized
        @unknown default:
            throw SpeechError.notAuthorized
        }
    }
    
    /// Start speech recognition. Returns an AsyncStream that yields transcribed text.
    /// The stream emits partial results as the user speaks.
    func startRecognition() -> AsyncStream<String> {
        AsyncStream { continuation in
            self.continuation = continuation
            
            Task { @MainActor in
                do {
                    try await self.startRecording()
                } catch {
                    continuation.finish()
                }
            }
            
            continuation.onTermination = { @Sendable [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.stopRecording()
                }
            }
        }
    }
    
    /// Stop recognition and clean up resources.
    func stopRecording() {
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        
        recognitionTask?.cancel()
        recognitionTask = nil
        
        continuation?.finish()
        continuation = nil
    }
    
    // MARK: Private
    
    private func startRecording() async throws {
        guard !audioEngine.isRunning else {
            throw SpeechError.alreadyRecording
        }
        
        guard let recognizer = speechRecognizer, recognizer.isAvailable else {
            throw SpeechError.recognizerUnavailable
        }
        
        // Cancel any ongoing task
        recognitionTask?.cancel()
        recognitionTask = nil
        
        // Create recognition request
        let request = SFSpeechAudioBufferRecognitionRequest()
        recognitionRequest = request
        request.shouldReportPartialResults = true
        
        // Configure audio engine
        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { buffer, _ in
            request.append(buffer)
        }
        
        audioEngine.prepare()
        try audioEngine.start()
        
        // Start recognition task
        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self = self else { return }
            
            if let result = result {
                let transcribedText = result.bestTranscription.formattedString
                self.continuation?.yield(transcribedText)
                
                // If final result, finish the stream
                if result.isFinal {
                    self.continuation?.finish()
                }
            }
            
            if error != nil {
                self.stopRecording()
            }
        }
    }
}
