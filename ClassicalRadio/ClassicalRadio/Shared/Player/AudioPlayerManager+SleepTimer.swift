import Foundation

extension AudioPlayerManager {
    // MARK: - Sleep Timer

    var isSleepTimerActive: Bool {
        sleepSecondsRemaining > 0
    }

    var sleepRemainingText: String? {
        guard sleepSecondsRemaining > 0 else { return nil }
        let minutes = sleepSecondsRemaining / 60
        let seconds = sleepSecondsRemaining % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    func setSleepTimer(_ option: SleepTimerOption) {
        setSleepTimerMinutes(option.rawValue)
    }

    /// 支持按分钟自定义睡眠定时（0 表示关闭，1...120 表示对应分钟数）
    func setSleepTimerMinutes(_ minutes: Int) {
        sleepTimer?.invalidate()
        sleepTimer = nil

        let clamped = max(0, min(120, minutes))
        activeSleepMinutes = clamped
        activeSleepTimer = SleepTimerOption(rawValue: clamped) ?? .off

        guard clamped > 0 else {
            sleepSecondsRemaining = 0
            return
        }

        sleepSecondsRemaining = clamped * 60
        sleepTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.sleepSecondsRemaining > 1 {
                    self.sleepSecondsRemaining -= 1
                } else {
                    self.pause()
                    self.transcriber.stop()
                    self.setSleepTimerMinutes(0)
                }
            }
        }
    }
}
