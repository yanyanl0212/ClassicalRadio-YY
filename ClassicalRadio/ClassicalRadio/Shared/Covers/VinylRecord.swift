import SwiftUI

/// An album cover as the label of a record, with the station's tile at its corner.
/// Only the label turns: the disc looks the same at every angle.
struct VinylRecord: View {
    let cover: Cover
    let isTurning: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("vinylRecordIsStopped") private var isStopped = false
    @State private var spin = RecordSpin()

    var body: some View {
        let turns = isTurning && !isStopped && !reduceMotion && scenePhase == .active

        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            let label = CoverView(cover: cover)
                .frame(width: side * 0.46, height: side * 0.46)
                .clipShape(Circle())

            ZStack {
                Circle()
                    .fill(Color(white: 0.08))
                    .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
                ForEach(1..<9) { ring in
                    Circle()
                        .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.5)
                        .padding(side * 0.028 * CGFloat(ring))
                }
                // The light falls from one side and does not turn with the record.
                Circle()
                    .fill(AngularGradient(
                        colors: [.clear, .white.opacity(0.12), .clear, .clear, .white.opacity(0.12), .clear, .clear],
                        center: .center
                    ))

                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !turns)) { context in
                    label.rotationEffect(.degrees(spin.degrees(at: context.date)))
                }
                Circle()
                    .fill(AppTheme.miniPlayerBackground)
                    .frame(width: side * 0.035)
            }
            .frame(width: side, height: side)
            .overlay(alignment: .topLeading) {
                CoverTileView(tile: cover.tile)
                    .frame(width: side * 0.3, height: side * 0.3)
                    .clipShape(RoundedRectangle(cornerRadius: side * 0.05, style: .continuous))
                    .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .onChange(of: turns, initial: true) { _, turns in
            spin.setTurning(turns, at: .now)
        }
        .contentShape(Circle())
        .onTapGesture {
            isStopped.toggle()
        }
        .accessibilityElement()
        #if os(macOS)
        .accessibilityLabel("唱片，点一下停止或继续转动")
        #else
        .accessibilityLabel("唱片，轻点停止或继续转动")
        #endif
        .accessibilityAddTraits(.isButton)
    }
}
