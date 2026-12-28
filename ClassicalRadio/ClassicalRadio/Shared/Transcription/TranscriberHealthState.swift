import Foundation

enum TranscriberHealthState: Equatable {
    case idle
    case preparing(String)
    case listening(onDevice: Bool)
    case paused
    case silenceOrMusic
    case stalled(String)
    case interrupted(String)

    /// Working, with or without speech to show.
    var isListening: Bool {
        switch self {
        case .listening, .silenceOrMusic:
            return true
        case .idle, .preparing, .paused, .stalled, .interrupted:
            return false
        }
    }

    var badgeTitle: String {
        switch self {
        case .idle:
            return "未开启"
        case .preparing(let text):
            return text
        case .listening(let onDevice):
            return onDevice ? "设备端实时识别中" : "实时识别中"
        case .paused:
            return "已暂停"
        case .silenceOrMusic:
            return "音乐播放中 · 暂无口播"
        case .stalled:
            return "识别无响应 · 正在恢复"
        case .interrupted:
            return "识别中断 · 可重试"
        }
    }

    var detailText: String? {
        switch self {
        case .idle, .listening, .paused:
            return nil
        case .preparing(let msg):
            return msg
        case .silenceOrMusic:
            return "当前为纯音乐或停顿阶段，主持人开始讲话时会自动显示字幕。"
        case .stalled(let msg):
            return msg
        case .interrupted(let msg):
            return msg
        }
    }

    var canRetry: Bool {
        switch self {
        case .stalled, .interrupted:
            return true
        default:
            return false
        }
    }
}
