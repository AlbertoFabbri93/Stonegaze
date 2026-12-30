import SwiftUI

/// Explains what the app does, what the menu bar icons mean and how to fix missed blinks
struct HowItWorksView: View {
    let openEyeImage: NSImage
    let closedEyeImage: NSImage
    let disabledEyeImage: NSImage
    
    var body: some View {
        VStack(spacing: 22) {
            header
            
            HStack(alignment: .top, spacing: 12) {
                step("camera", title: "Watches your eyes", text: "The camera notices when you blink.")
                step("moon.fill", title: "Fades the screen", text: "Stare for too long and the screen slowly fades.")
                step("sun.max.fill", title: "Blink to clear it", text: "One blink brings the screen right back.")
            }
            
            card("In the menu bar") {
                row(Image(nsImage: openEyeImage).resizable(), "Tracking is on and your eyes are open")
                Divider()
                row(Image(nsImage: closedEyeImage).resizable(), "Your eyes are closed or not detected")
                Divider()
                row(Image(nsImage: disabledEyeImage).resizable(), "Tracking is off")
            }
            
            card("If blinks are missed") {
                row(Image(systemName: "eyeglasses"), "Check for reflections on your glasses")
                Divider()
                row(Image(systemName: "web.camera"), "Face the camera, not at a steep angle")
                Divider()
                row(Image(systemName: "slider.horizontal.3"), "Try another Blink Sensitivity in the menu")
            }
            
            Label("Everything stays on your Mac. No images are saved or sent.", systemImage: "lock.fill")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 26)
        .frame(width: 520)
    }
    
    private var header: some View {
        VStack(spacing: 6) {
            Image(nsImage: NSImage(named: "AppIcon") ?? NSApp.applicationIconImage)
                .resizable()
                .frame(width: 88, height: 88)
                .accessibilityHidden(true)
            Text("Stonegaze")
                .font(.title.bold())
            Text("Reminds you to blink when you stare at the screen")
                .foregroundStyle(.secondary)
        }
    }
    
    private func step(_ symbol: String, title: String, text: String) -> some View {
        VStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 24))
                .foregroundStyle(.orange)
                .frame(height: 30)
                .accessibilityHidden(true)
            Text(title)
                .font(.headline)
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }
    
    private func card(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
            VStack(alignment: .leading, spacing: 9, content: content)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        }
    }
    
    private func row(_ image: Image, _ text: String) -> some View {
        HStack(spacing: 12) {
            image
                .frame(width: 22, height: 22)
                .accessibilityHidden(true)
            Text(text)
        }
    }
}
