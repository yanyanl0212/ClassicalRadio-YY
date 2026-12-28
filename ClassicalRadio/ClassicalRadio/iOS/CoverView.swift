import SwiftUI

/// The square picture of what is playing. A placeholder until covers are loaded.
struct CoverView: View {
    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            RoundedRectangle(cornerRadius: side * 0.16, style: .continuous)
                .fill(AppTheme.utilityActiveBackground)
                .overlay {
                    Image(systemName: "music.note")
                        .font(.system(size: side * 0.4, weight: .medium))
                        .foregroundStyle(AppTheme.utilitySlate.opacity(0.55))
                }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}
