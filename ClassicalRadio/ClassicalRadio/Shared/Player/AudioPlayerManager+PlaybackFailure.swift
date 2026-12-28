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

        let codes = [nsError, underlying].compactMap { $0 }.filter { $0.domain == NSURLErrorDomain }.map(\.code)
        let failure: PlaybackFailure = codes.contains(where: PlaybackFailure.offlineCodes.contains) ? .noNetwork : .unreachable
        errorMessage = failure.text(for: currentItem)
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
                baseDiagnostic: summaryBlock
            )
        }
    }

    private func probeFailedAudioURL(
        _ url: URL,
        for failedItem: PlaybackItem,
        baseDiagnostic: String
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

                let isRegionBlock = lowerSnippet.contains("geolocation") || lowerSnippet.contains("territory") || lowerSnippet.contains("geo")
                let failure = PlaybackFailure(httpStatus: status, isRegionBlock: isRegionBlock)

                await MainActor.run {
                    guard let self, self.currentItem == failedItem, !self.isPlaying else { return }
                    if let failure {
                        self.errorMessage = failure.text(for: failedItem)
                    }
                    self.errorDetail = probeDetail
                }
            } catch {
                let probeErr = error as NSError
                print("[ClassicalRadio][HTTPProbeError] \(probeErr.domain) (\(probeErr.code)): \(probeErr.localizedDescription)")
            }
        }
    }
}
