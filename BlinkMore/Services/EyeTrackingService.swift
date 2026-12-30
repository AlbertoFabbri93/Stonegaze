//
//  EyeTrackingService.swift
//  BlinkMore
//
//  Created by oxremy on 2/24/25.
//

import Foundation
import Combine
import AVFoundation
import Vision
import AppKit

class EyeTrackingService: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    @Published var isEyeOpen: Bool = false
    @Published var isActive: Bool = false
    @Published var availableCameras: [(id: String, name: String)] = []
    @Published var currentCameraID: String? // The camera in use, which may not be the selected one
    
    // Cached preference values
    private var cachedEARSensitivity: Double = Constants.defaultEARSensitivity
    private var cancellables = Set<AnyCancellable>()
    private var connectionCancellables = Set<AnyCancellable>()
    
    // Camera capture components
    private var captureSession: AVCaptureSession?
    private var videoDataOutput: AVCaptureVideoDataOutput?
    private let captureSessionQueue = DispatchQueue(label: "com.oxremy.blinkmore.capturesession", qos: .userInitiated)
    private let videoDataOutputQueue = DispatchQueue(label: "com.oxremy.blinkmore.videodata", qos: .userInitiated)
    
    // Vision request
    private let faceLandmarksRequest = VNDetectFaceLandmarksRequest()
    
    // Frame rate limits for performance
    private var frameCounter = 0
    private let targetFrameRate: Int32 = 15 // Enough to catch a blink
    private var lastProcessedFrameTime = CMTime.invalid
    
    // Eye Aspect Ratio (EAR) threshold - use cached value instead of direct access
    private var earThreshold: Double {
        return cachedEARSensitivity
    }
    
    // State tracking properties to prevent race conditions
    private var isCleaningUp = false
    private var isStoppingTracking = false
    private var wantsCamera = false // Only used on the session queue
    private var trackingStopTime: Date?
    
    // Reference to preferences service
    private let preferencesService = PreferencesService.shared
    
    override init() {
        super.init()
        faceLandmarksRequest.constellation = .constellation76Points // Use more detailed landmarks if available
        
        // Initialize cached values
        updateCachedPreferences()
        
        // Discover available cameras
        discoverAvailableCameras()
        observeCameraConnections()
    }
    
    deinit {
        // The last reference can go away on any queue, so clean up without using self
        videoDataOutput?.setSampleBufferDelegate(nil, queue: nil)
        if let session = captureSession {
            captureSessionQueue.async {
                if session.isRunning {
                    session.stopRunning()
                }
            }
        }
        print("EyeTrackingService deinit complete")
    }
    
    // MARK: - Setup and Configuration
    
    func startTracking() {
        // Make sure we're not in the middle of stopping
        if isStoppingTracking {
            print("Cannot start tracking while stop is in progress - try again later")
            return
        }
        
        // Update cached preferences before starting
        updateCachedPreferences()
        
        // Set up preference change listeners
        setupPreferenceListeners()
        
        // Start the camera capture session on a background queue
        let selectedID = preferencesService.selectedCameraID
        captureSessionQueue.async { [weak self] in
            guard let self = self else { return }
            
            self.wantsCamera = true
            
            // Setup camera if not already configured
            if self.captureSession == nil {
                self.setupCameraCapture()
            }
            
            self.updateCamera(selectedID: selectedID)
        }
    }
    
    func stopTracking() {
        // Prevent multiple simultaneous stop calls
        if isStoppingTracking {
            print("Stop tracking already in progress, ignoring duplicate call")
            return
        }
        
        isStoppingTracking = true
        trackingStopTime = Date()
        
        // Clear preference listeners when stopping
        cancellables.removeAll()
        
        // Stop the capture session on the session queue
        captureSessionQueue.async { [weak self] in
            guard let self = self else { return }
            
            self.wantsCamera = false
            
            if let session = self.captureSession, session.isRunning {
                session.stopRunning()
                
                // Add a small delay to ensure AVFoundation has time to release resources
                Thread.sleep(forTimeInterval: 0.1)
                
                DispatchQueue.main.async {
                    self.isActive = false
                    self.isEyeOpen = false // Reset eye state
                    self.isStoppingTracking = false
                    if let stopTime = self.trackingStopTime {
                        print("Eye tracking stopped - took \(Date().timeIntervalSince(stopTime)) seconds")
                    } else {
                        print("Eye tracking stopped")
                    }
                }
            } else {
                DispatchQueue.main.async {
                    self.isStoppingTracking = false
                }
            }
        }
    }
    
    // Public method to force synchronous cleanup for app termination
    func prepareForTermination() {
        print("Preparing eye tracking for termination")
        // Cleanup resources synchronously
        if !isCleaningUp {
            isCleaningUp = true
            
            // Cancel any pending operations
            cancellables.removeAll()
            
            // Force stop on session queue
            captureSessionQueue.sync {
                self.wantsCamera = false
                
                if let session = self.captureSession, session.isRunning {
                    session.stopRunning()
                    Thread.sleep(forTimeInterval: 0.1) // Brief pause for cleanup
                }
                
                // Clean up on session queue to avoid threading issues
                self.videoDataOutput?.setSampleBufferDelegate(nil, queue: nil)
                self.videoDataOutput = nil
                self.captureSession = nil
            }
            
            print("Eye tracking termination preparation complete")
        }
    }
    
    private func setupCameraCapture() {
        let session = AVCaptureSession()
        session.sessionPreset = .medium // Lower resolution for better performance
        
        // Create and configure video output
        let videoOutput = AVCaptureVideoDataOutput()
        videoOutput.setSampleBufferDelegate(self, queue: videoDataOutputQueue)
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        
        if session.canAddOutput(videoOutput) {
            session.addOutput(videoOutput)
            self.videoDataOutput = videoOutput
        } else {
            print("Failed to add video output")
            return
        }
        
        self.captureSession = session
    }
    
    private func startSession(_ session: AVCaptureSession) {
        session.startRunning()
        
        // Starting the session can reset the frame rate, so limit it afterward
        for case let input as AVCaptureDeviceInput in session.inputs {
            limitFrameRate(of: input.device)
        }
    }
    
    /// Ask the camera for only as many frames as we process, or as close as it can get
    private func limitFrameRate(of device: AVCaptureDevice) {
        let target = CMTime(value: 1, timescale: targetFrameRate)
        
        // Setting a duration outside the supported ranges crashes, so stay within them
        let durations = device.activeFormat.videoSupportedFrameRateRanges
            .filter { $0.minFrameDuration <= target }
            .map { CMTimeMinimum(target, $0.maxFrameDuration) }
        guard let duration = durations.max() else { return }
        
        do {
            try device.lockForConfiguration()
            device.activeVideoMinFrameDuration = duration
            device.activeVideoMaxFrameDuration = duration
            device.unlockForConfiguration()
            print("Limited camera to \(1 / duration.seconds) frames per second")
        } catch {
            print("Failed to limit camera frame rate: \(error.localizedDescription)")
        }
    }
    
    // MARK: - AVCaptureVideoDataOutputSampleBufferDelegate
    
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        // Skip extra frames from cameras that cannot run at the target rate
        let frameTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        if lastProcessedFrameTime.isValid {
            let elapsed = (frameTime - lastProcessedFrameTime).seconds
            // Allow some jitter, and ignore clock changes such as a new camera
            if elapsed >= 0 && elapsed < 0.9 / Double(targetFrameRate) {
                return
            }
        }
        lastProcessedFrameTime = frameTime
        frameCounter += 1
        
        // Convert sample buffer to pixel buffer
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return
        }
        
        // Create a request handler with the pixel buffer
        let imageRequestHandler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        
        do {
            // Perform the face landmarks request
            try imageRequestHandler.perform([faceLandmarksRequest])
            
            // Process the results
            processVisionResults(faceLandmarksRequest)
        } catch {
            print("Failed to perform Vision request: \(error.localizedDescription)")
        }
    }
    
    // MARK: - Vision Results Processing
    
    private func processVisionResults(_ request: VNRequest) {
        // Get the first face observation
        guard let observations = request.results as? [VNFaceObservation], 
              let faceObservation = observations.first else {
            pauseEyeTracking(reason: "No face detected")
            return
        }
        
        // Check if we have multiple faces - if so, pause tracking
        if observations.count > 1 {
            pauseEyeTracking(reason: "Multiple faces detected")
            return
        }
        
        // Check if we have landmarks
        guard let landmarks = faceObservation.landmarks else {
            pauseEyeTracking(reason: "No face landmarks detected")
            return
        }
        
        // Check if we have both eyes
        guard let leftEyeLandmarks = landmarks.leftEye, let rightEyeLandmarks = landmarks.rightEye else {
            pauseEyeTracking(reason: "Eyes not detected")
            return
        }
        
        // Get eye points
        let leftEyePoints = leftEyeLandmarks.normalizedPoints
        let rightEyePoints = rightEyeLandmarks.normalizedPoints
        
        // Calculate EAR for both eyes
        let leftEAR = calculateEAR(points: leftEyePoints)
        let rightEAR = calculateEAR(points: rightEyePoints)
        
        // Average the EAR values
        let avgEAR = (leftEAR + rightEAR) / 2.0
        
        // Determine if eyes are open based on EAR threshold
        let eyesOpen = avgEAR > earThreshold
        
        // Debug output occasionally
        if frameCounter % 30 == 0 {
            print("Left EAR: \(leftEAR), Right EAR: \(rightEAR), Average EAR: \(avgEAR), Eyes Open: \(eyesOpen)")
        }
        
        // Update eye state directly without temporal smoothing
        updateEyeState(eyesOpen)
    }
    
    // MARK: - Eye Aspect Ratio (EAR) calculation
    
    /// Calculate the Eye Aspect Ratio (EAR) from eye landmarks
    /// EAR = (h1 + h2) / (2 * w)
    /// where h1, h2 are the vertical distances between eye landmarks, and w is the horizontal distance
    private func calculateEAR(points: [CGPoint]) -> Double {
        guard points.count >= 6 else {
            print("Insufficient eye landmarks for EAR calculation")
            return 0.0
        }
        
        // The exact indices depend on the landmark constellation used
        // These are approximate for the standard eye landmarks
        // Adjust these indices if using a different landmark constellation
        
        // For vertical distances (height)
        let h1 = distanceBetween(points[1], points[5]) // Top to bottom landmarks
        let h2 = distanceBetween(points[2], points[4]) // Top to bottom landmarks
        
        // For horizontal distance (width)
        let w = distanceBetween(points[0], points[3]) // Corner to corner landmarks
        
        // Avoid division by zero
        guard w > 0 else { return 0.0 }
        
        // Calculate EAR
        let ear = (h1 + h2) / (2.0 * w)
        return ear
    }
    
    /// Calculate Euclidean distance between two points
    private func distanceBetween(_ point1: CGPoint, _ point2: CGPoint) -> Double {
        let xDiff = point2.x - point1.x
        let yDiff = point2.y - point1.y
        return sqrt(xDiff * xDiff + yDiff * yDiff)
    }
    
    private func updateEyeState(_ currentEyeState: Bool) {
        // Update published state on main thread if changed
        DispatchQueue.main.async { [weak self] in
            if self?.isEyeOpen != currentEyeState {
                self?.isEyeOpen = currentEyeState
                print("Eye state changed to: \(currentEyeState ? "OPEN" : "CLOSED")")
            }
        }
    }
    
    private func pauseEyeTracking(reason: String) {
        // Update published state on main thread
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            
            // Only log if we're changing from open to closed
            if self.isEyeOpen {
                print("Pausing eye tracking: \(reason)")
                self.isEyeOpen = false
            }
        }
    }
    
    // Method to update all cached preference values
    private func updateCachedPreferences() {
        cachedEARSensitivity = preferencesService.earSensitivity
        
        // Map numeric EAR value to human-readable sensitivity for logging
        let sensitivityLabel: String
        let range = Constants.maxEARSensitivity - Constants.minEARSensitivity
        let step = range / 2.0
        let relative = cachedEARSensitivity - Constants.minEARSensitivity
        
        if relative < step * 0.5 {
            sensitivityLabel = "high"
        } else if relative < step * 1.5 {
            sensitivityLabel = "medium"
        } else {
            sensitivityLabel = "low"
        }
        
        print("Cached EAR sensitivity updated to: \(cachedEARSensitivity) (\(sensitivityLabel) sensitivity)")
    }
    
    // Set up listeners for preference changes
    private func setupPreferenceListeners() {
        // Cancel any existing subscriptions first
        cancellables.removeAll()
        
        // Listen for EAR sensitivity changes
        preferencesService.$earSensitivity
            .dropFirst() // Skip initial value
            .receive(on: DispatchQueue.main)
            .sink { [weak self] newValue in
                guard let self = self else { return }
                self.cachedEARSensitivity = newValue
                print("Updated cached EAR sensitivity to: \(newValue)")
            }
            .store(in: &cancellables)
    }
    
    // MARK: - Camera Discovery and Selection
    
    private static func connectedCameras() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external],
            mediaType: .video,
            position: .unspecified
        ).devices.filter { $0.isConnected }
    }
    
    /// Discover all available cameras on the system
    private func discoverAvailableCameras() {
        let cameras = Self.connectedCameras().map { device in
            (id: device.uniqueID, name: device.localizedName)
        }
        
        DispatchQueue.main.async {
            self.availableCameras = cameras
            print("Discovered \(cameras.count) camera(s): \(cameras.map { $0.name }.joined(separator: ", "))")
        }
    }
    
    private func observeCameraConnections() {
        for name in [Notification.Name.AVCaptureDeviceWasConnected, .AVCaptureDeviceWasDisconnected] {
            NotificationCenter.default.publisher(for: name)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    self?.discoverAvailableCameras()
                    self?.refreshCamera()
                }
                .store(in: &connectionCancellables)
        }
    }
    
    /// Check whether another camera should be used, and switch to it if so
    private func refreshCamera() {
        let selectedID = preferencesService.selectedCameraID
        captureSessionQueue.async { [weak self] in
            self?.updateCamera(selectedID: selectedID)
        }
    }
    
    /// The selected camera if it is connected. Otherwise keep the current one, or
    /// prefer the built-in one. A suspended camera, as with a closed lid, comes last.
    private func chooseCamera(selectedID: String?, current: AVCaptureDevice?) -> AVCaptureDevice? {
        let cameras = Self.connectedCameras()
        if let selected = cameras.first(where: { $0.uniqueID == selectedID }) {
            return selected
        }
        if let current = cameras.first(where: { $0.uniqueID == current?.uniqueID }) {
            return current
        }
        let working = cameras.filter { !$0.isSuspended }
        return working.first(where: { $0.deviceType == .builtInWideAngleCamera }) ?? working.first ?? cameras.first
    }
    
    /// Run the session with the right camera, if there is one. Call on the session queue.
    private func updateCamera(selectedID: String?) {
        guard wantsCamera, let session = captureSession else { return }
        
        let current = session.inputs.compactMap { ($0 as? AVCaptureDeviceInput)?.device }.first
        let camera = chooseCamera(selectedID: selectedID, current: current)
        if let camera, camera.uniqueID == current?.uniqueID, session.isRunning {
            return
        }
        
        if session.isRunning {
            session.stopRunning()
        }
        session.inputs.forEach { session.removeInput($0) }
        
        // The last frame of the old camera says nothing about the eyes now. Go through
        // the frame queue, so that a frame still being processed cannot undo this.
        videoDataOutputQueue.async { [weak self] in
            self?.pauseEyeTracking(reason: "Camera changed")
        }
        
        let isRunning = camera.map { start(session, with: $0) } ?? false
        if camera == nil {
            print("No camera connected, waiting for one")
        }
        
        DispatchQueue.main.async {
            self.isActive = isRunning
            self.currentCameraID = isRunning ? camera?.uniqueID : nil
        }
    }
    
    private func start(_ session: AVCaptureSession, with camera: AVCaptureDevice) -> Bool {
        do {
            let input = try AVCaptureDeviceInput(device: camera)
            guard session.canAddInput(input) else {
                print("Failed to add camera input")
                return false
            }
            session.addInput(input)
        } catch {
            print("Failed to create camera input: \(error.localizedDescription)")
            return false
        }
        
        // Every new input gets a new connection
        videoDataOutput?.connection(with: .video)?.videoRotationAngle = 0
        
        startSession(session)
        print("Eye tracking started with camera: \(camera.localizedName)")
        return true
    }
    
    /// Use a different camera, now if tracking is on and otherwise from the next start
    func switchCamera(to cameraID: String) {
        preferencesService.selectedCameraID = cameraID
        refreshCamera()
    }
}
