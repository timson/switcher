import SwiftUI

/// Displayed when macOS Accessibility permission has not yet been granted.
struct OnboardingBannerView: View {
    let onRequestPermission: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "hand.raised.circle.fill")
                    .foregroundStyle(.orange)
                    .font(.system(size: 16))
                Text("Accessibility Permission Required")
                    .font(.system(size: 12, weight: .semibold))
            }

            Text("Switcher needs Accessibility access to capture your layout hotkey and track word boundaries across apps.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button("Grant Access") {
                    onRequestPermission()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("Open Settings") {
                    onOpenSettings()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.orange.opacity(0.12))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.orange.opacity(0.35), lineWidth: 1)
                )
        )
    }
}
