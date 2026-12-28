import Foundation
import AVFoundation

extension AudioPlayerManager {
    /// 播放失败底层诊断：打印 domain/code/underlying/errorLog/URL，并对 HTTP 音频源探测真实状态码
    func handlePlaybackFailure(for observedItem: AVPlayerItem, explicitError: Error?) {
        isBuffering = false
        isPlaying = false

        let nsError = (explicitError ?? observedItem.error) as NSError?
        let underlying = nsError?.userInfo[NSUnderlyingErrorKey] as? NSError
        let lastLogEvent = observedItem.errorLog()?.events.last
        let audioURL = (observedItem.asset as? AVURLAsset)?.url ?? currentItem?.url
        let urlText = audioURL?.absoluteString ?? "(unknown)"

        let domain = nsError?.domain ?? "UnknownDomain"
        let code = nsError?.code ?? -1
        let baseDescription = nsError?.localizedDescription ?? "无法连接到音频流"

        var diagnosticLines: [String] = [
            "Audio URL: \(urlText)",
            "Error: \(domain) (code \(code)) — \(baseDescription)"
        ]
        if let underlying {
            diagnosticLines.append("Underlying: \(underlying.domain) (code \(underlying.code)) — \(underlying.localizedDescription)")
        }
        if let event = lastLogEvent {
            let logURI = event.uri ?? "-"
            let logComment = event.errorComment ?? "-"
            diagnosticLines.append("ErrorLog: status=\(event.errorStatusCode), domain=\(event.errorDomain), comment=\(logComment), uri=\(logURI)")
        }

        let summaryBlock = diagnosticLines.joined(separator: "\n")
        print("[ClassicalRadio][PlaybackFailed]\n\(summaryBlock)")

        let isATSError = (domain == NSURLErrorDomain && code == NSURLErrorAppTransportSecurityRequiresSecureConnection)
            || (underlying?.domain == NSURLErrorDomain && underlying?.code == NSURLErrorAppTransportSecurityRequiresSecureConnection)

        let codeTag = underlying.map { "\($0.domain) \($0.code)" } ?? "\(domain) \(code)"
        if isATSError {
            errorMessage = "播放失败（ATS 拦截 HTTP，code -1022）：\(baseDescription)"
        } else if let statusCode = lastLogEvent?.errorStatusCode, statusCode >= 400 {
            errorMessage = "播放失败（HTTP \(statusCode) / \(codeTag)）：\(baseDescription)"
        } else {
            errorMessage = "播放失败（\(codeTag)）：\(baseDescription)"
        }
        errorDetail = summaryBlock
        updateNowPlayingInfo()

        // 对失败的 HTTP(S) 音频链接做轻量级 Range 探测，拿到真实 HTTP 状态码与服务器拒绝原因（如 403 geolocation）
        if let failedItem = currentItem,
           let probeURL = audioURL,
           let scheme = probeURL.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            probeFailedAudioURL(
                probeURL,
                for: failedItem,
                baseDiagnostic: summaryBlock,
                baseCodeTag: codeTag,
                baseDescription: baseDescription
            )
        }
    }

    private func probeFailedAudioURL(
        _ url: URL,
        for failedItem: PlaybackItem,
        baseDiagnostic: String,
        baseCodeTag: String,
        baseDescription: String
    ) {
        Task { [weak self] in
            var request = URLRequest(url: url, timeoutInterval: 8)
            request.httpMethod = "GET"
            request.setValue(Self.podcastUserAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("bytes=0-511", forHTTPHeaderField: "Range")
            request.setValue("*/*", forHTTPHeaderField: "Accept")

            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse else { return }
                let status = http.statusCode
                let finalURL = http.url?.absoluteString ?? url.absoluteString
                let contentType = http.value(forHTTPHeaderField: "Content-Type") ?? "-"
                let snippet = String(data: data.prefix(512), encoding: .utf8)?
                    .replacingOccurrences(of: "\r", with: " ")
                    .replacingOccurrences(of: "\n", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

                print("[ClassicalRadio][HTTPProbe] status=\(status) contentType=\(contentType) finalURL=\(finalURL) body=\(snippet)")

                let lowerSnippet = snippet.lowercased()
                let probeDetail = "\(baseDiagnostic)\nHTTP Probe: status=\(status), contentType=\(contentType)\nFinal URL: \(finalURL)"
                    + (snippet.isEmpty ? "" : "\nServer Response: \(snippet.prefix(240))")

                let friendlyMessage: String
                switch status {
                case 403:
                    if lowerSnippet.contains("geolocation") || lowerSnippet.contains("territory") || lowerSnippet.contains("geo") {
                        friendlyMessage = "播放失败（HTTP 403 · 地区版权限制）：该音频源限制当前所在地区访问"
                    } else {
                        friendlyMessage = "播放失败（HTTP 403 · 服务器拒绝访问）：请检查音频源权限或防盗链限制"
                    }
                case 401:
                    friendlyMessage = "播放失败（HTTP 401 · 需要登录鉴权）：该单集为受保护资源"
                case 404, 410:
                    friendlyMessage = "播放失败（HTTP \(status) · 音频链接已失效）：服务器找不到该音频文件"
                case 451:
                    friendlyMessage = "播放失败（HTTP 451 · 地区或版权受限）：当前地区无法播放该资源"
                case 200, 206:
                    friendlyMessage = "播放失败（HTTP \(status) 可达，但 \(baseCodeTag)）：\(baseDescription)"
                default:
                    friendlyMessage = "播放失败（HTTP \(status) / \(baseCodeTag)）：\(baseDescription)"
                }

                await MainActor.run {
                    guard let self, self.currentItem == failedItem, !self.isPlaying else { return }
                    self.errorMessage = friendlyMessage
                    self.errorDetail = probeDetail
                }
            } catch {
                let probeErr = error as NSError
                print("[ClassicalRadio][HTTPProbeError] \(probeErr.domain) (\(probeErr.code)): \(probeErr.localizedDescription)")
            }
        }
    }
}
