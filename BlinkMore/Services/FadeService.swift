//
//  FadeService.swift
//  BlinkMore
//
//  Created by oxremy on 2/24/25.
//

import Foundation
import SwiftUI
import Combine

class FadeService: ObservableObject {
    static let shared = FadeService()
    
    @Published var isFaded: Bool = false
    private var fadeWindows: [NSWindow] = []
    private var preferencesService = PreferencesService.shared
    private var cancellables = Set<AnyCancellable>()
    private var screenChangeDebounceTimer: Timer?
    private let screenChangeDebounceInterval: TimeInterval = 0.5 // Half-second debounce
    
    // Timeout timer for extended fade states
    private var fadeTimeoutTimer: Timer?
    private let fadeTimeoutInterval: TimeInterval = Constants.fadeTimeoutDuration
    
    private init() {
        updateFadeWindows()
        
        // Listen for screen configuration changes
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        
        // Keep the fade on top when switching spaces, full-screen apps or apps
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(
                self, selector: #selector(keepFadeOnTop), name: name, object: nil)
        }
        
        // Listen for color changes
        preferencesService.$fadeColor
            .dropFirst()
            .sink { [weak self] newColor in
                // If currently faded, update the color immediately
                if self?.isFaded == true {
                    self?.updateFadeColor(newColor)
                }
            }
            .store(in: &cancellables)
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        cancellables.removeAll()
        screenChangeDebounceTimer?.invalidate()
        fadeTimeoutTimer?.invalidate()
    }
    
    @objc private func screensChanged() {
        // Cancel any pending timer
        screenChangeDebounceTimer?.invalidate()
        
        // Start a new debounce timer
        screenChangeDebounceTimer = Timer.scheduledTimer(withTimeInterval: screenChangeDebounceInterval, repeats: false) { [weak self] _ in
            self?.updateFadeWindows()
        }
    }
    
    /// Make sure there is one fade window for each screen, covering all of it
    private func updateFadeWindows() {
        let frames = NSScreen.screens.map { $0.frame }
        guard fadeWindows.map({ $0.frame }) != frames else { return }
        
        fadeWindows.forEach { $0.close() }
        fadeWindows = frames.map { makeFadeWindow(frame: $0) }
        
        // Restore the fade if it was active, without restarting its timeout
        if isFaded {
            showFade(duration: 0.1)
        }
    }
    
    private func makeFadeWindow(frame: NSRect) -> NSWindow {
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false // The array already keeps track of it
        
        // Configure the window - Set a higher level to ensure visibility
        window.level = NSWindow.Level(Int(CGWindowLevelForKey(.maximumWindow)))
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.ignoresMouseEvents = true
        
        // Create the fade view with binding to control opacity
        let fadeView = FadeView(opacity: .constant(0.0), color: preferencesService.fadeColor)
        window.contentView = NSHostingView(rootView: fadeView)
        window.setFrame(frame, display: false)
        return window
    }
    
    func applyFade() {
        // Remove guard since we want to be able to call this repeatedly while holding
        
        // The screens may have changed since the last fade
        updateFadeWindows()
        
        isFaded = true
        
        let fadeDuration = preferencesService.fadeSpeed
        showFade(duration: fadeDuration)
        
        // Start the timeout timer, counting from when the screen is fully faded
        startFadeTimeoutTimer(fadeInDuration: fadeDuration)
        
        // Log the action
        print("Applying fade on \(fadeWindows.count) screen(s) with duration \(fadeDuration)")
    }
    
    private func showFade(duration: Double) {
        fadeWindows.forEach { window in
            // Force window to be on top of everything
            window.level = NSWindow.Level(Int(CGWindowLevelForKey(.maximumWindow)))
            window.orderFrontRegardless()
            
            // Update the view with new content including animation
            if let hostingView = window.contentView as? NSHostingView<FadeView> {
                let newView = FadeView(
                    opacity: .constant(1.0), 
                    color: preferencesService.fadeColor,
                    animationDuration: duration
                )
                hostingView.rootView = newView
            }
        }
    }
    
    func removeFade() {
        // Remove guard since we want to be able to call this repeatedly when releasing
        
        isFaded = false
        
        // Cancel timeout timer
        cancelFadeTimeoutTimer()
        
        fadeWindows.forEach { window in
            // Update the view with zero opacity and quick animation
            if let hostingView = window.contentView as? NSHostingView<FadeView> {
                let newView = FadeView(
                    opacity: .constant(0.0), 
                    color: preferencesService.fadeColor,
                    animationDuration: Constants.fadeOutDuration,
                    onAnimationComplete: { [weak self, weak window] in
                        // Only execute when animation is complete
                        guard let self = self, !self.isFaded, let window = window else { return }
                        
                        // Lower window level after animation completes
                        window.level = NSWindow.Level(Int(CGWindowLevelForKey(.normalWindow)) - 1)
                        
                        if window.isVisible {
                            window.orderOut(nil)
                            print("Fade window hidden after animation completed")
                        }
                    }
                )
                hostingView.rootView = newView
            } else {
                // Fallback if hosting view is not available
                print("Warning: Could not access FadeView - forcing window to hide")
                window.alphaValue = 0
                window.orderOut(nil)
            }
        }
        
        print("Removing fade with duration \(Constants.fadeOutDuration)")
    }
    
    func updateFadeColor(_ color: NSColor, animated: Bool = true) {
        // Update even if not currently faded so it's ready for next fade
        
        fadeWindows.forEach { window in
            if let hostingView = window.contentView as? NSHostingView<FadeView> {
                // Get the current opacity value
                let currentOpacity = hostingView.rootView.opacity
                
                // Calculate appropriate animation duration based on context
                let animationDuration: Double
                if animated {
                    animationDuration = isFaded ? 0.2 : 0.0 // Only animate if visible
                } else {
                    animationDuration = 0.0 // No animation on demand
                }
                
                // Create a new view with current opacity but new color
                let newView = FadeView(
                    opacity: .constant(currentOpacity), 
                    color: color,
                    animationDuration: animationDuration
                )
                hostingView.rootView = newView
            }
        }
        
        print("Updated fade color to \(color), animated: \(animated)")
    }
    
    @objc private func keepFadeOnTop() {
        // Small delay to let the switch finish
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self = self, self.isFaded else { return }
            self.fadeWindows.forEach { $0.orderFrontRegardless() }
        }
    }
    
    // MARK: - Fade Timeout Handling
    
    private func startFadeTimeoutTimer(fadeInDuration: Double) {
        // Cancel any existing timer first
        cancelFadeTimeoutTimer()
        
        // Create new timer
        fadeTimeoutTimer = Timer.scheduledTimer(withTimeInterval: fadeInDuration + fadeTimeoutInterval, repeats: false) { [weak self] _ in
            self?.handleFadeTimeout()
        }
        
        print("Started fade timeout timer (\(fadeInDuration)s fade-in + \(fadeTimeoutInterval)s)")
    }
    
    private func cancelFadeTimeoutTimer() {
        if let timer = fadeTimeoutTimer, timer.isValid {
            timer.invalidate()
            fadeTimeoutTimer = nil
            print("Cancelled fade timeout timer")
        }
    }
    
    private func handleFadeTimeout() {
        print("Fade timeout reached \(fadeTimeoutInterval)s after full fade - disabling eye tracking")
        
        // Remove fade
        removeFade()
        
        // Disable eye tracking in preferences
        DispatchQueue.main.async {
            self.preferencesService.eyeTrackingEnabled = false
        }
    }
}

// Improved FadeView implementation using proper SwiftUI animation with completion callback
struct FadeView: View {
    @Binding var opacity: Double
    var color: NSColor
    var animationDuration: Double = 1.0
    var onAnimationComplete: (() -> Void)? = nil
    
    var body: some View {
        Color(color)
            .opacity(opacity)
            .edgesIgnoringSafeArea(.all)
            .animation(.easeInOut(duration: animationDuration), value: opacity)
            .onChange(of: opacity) {
                // If we have a completion handler, call it after animation
                if let completion = onAnimationComplete {
                    DispatchQueue.main.asyncAfter(deadline: .now() + animationDuration + 0.05) {
                        completion()
                    }
                }
            }
    }
} 