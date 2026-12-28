import Foundation

// MARK: - 直播流代理与解码器（用于 24 小时电台）

final class AudioStreamSessionDelegate: NSObject, URLSessionDataDelegate {
    private let onResponse: (URLResponse) -> Bool
    private let onData: (Data) -> Void
    private let onError: (String) -> Void

    init(
        onResponse: @escaping (URLResponse) -> Bool,
        onData: @escaping (Data) -> Void,
        onError: @escaping (String) -> Void
    ) {
        self.onResponse = onResponse
        self.onData = onData
        self.onError = onError
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        completionHandler(onResponse(response) ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        onData(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        let nsError = error as NSError
        if nsError.code == NSURLErrorCancelled { return }
        onError("音频字幕流连接失败：\(error.localizedDescription)")
    }
}
