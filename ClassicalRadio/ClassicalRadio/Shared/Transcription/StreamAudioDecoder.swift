import Foundation
import AudioToolbox
import AVFoundation

/// 缓冲队列 + AudioFileStream + AudioConverter，同时兼容 VBR 与 CBR MP3/AAC 直播流
final class StreamAudioDecoder {
    private let queue = DispatchQueue(label: "com.classicalradio.audiodecoder")
    private let onPCMBuffer: (AVAudioPCMBuffer) -> Void
    private let onStatus: (String) -> Void

    /// Plain streams send old audio on connect. HLS audio is already paced, so nothing is dropped.
    private let dropsConnectBurst: Bool
    private var fileTypeHint: AudioFileTypeID
    private var fileStreamID: AudioFileStreamID?
    private var converter: AudioConverterRef?
    private var sourceFormat = AudioStreamBasicDescription()
    private var outputFormat: AVAudioFormat?
    private var isClosed = false
    private var reportedReady = false

    private var queuedPackets: [(data: Data, desc: AudioStreamPacketDescription?)] = []
    private var streamConnectTime: Date?
    private var totalDecodedFrames: Int64 = 0

    private final class PullState {
        let data: Data
        var desc: AudioStreamPacketDescription
        var hasDesc: Bool
        var consumed = false

        init(data: Data, desc: AudioStreamPacketDescription, hasDesc: Bool) {
            self.data = data
            self.desc = desc
            self.hasDesc = hasDesc
        }
    }

    init(
        fileTypeHint: AudioFileTypeID,
        dropsConnectBurst: Bool = true,
        onPCMBuffer: @escaping (AVAudioPCMBuffer) -> Void,
        onStatus: @escaping (String) -> Void
    ) {
        self.fileTypeHint = fileTypeHint
        self.dropsConnectBurst = dropsConnectBurst
        self.onPCMBuffer = onPCMBuffer
        self.onStatus = onStatus
    }

    func updateFileTypeHint(_ hint: AudioFileTypeID) {
        queue.async { [weak self] in
            guard let self, self.fileStreamID == nil else { return }
            self.fileTypeHint = hint
        }
    }

    func appendData(_ data: Data) {
        queue.async { [weak self] in
            guard let self, !self.isClosed else { return }
            self.openStreamIfNeeded()
            guard let streamID = self.fileStreamID else { return }
            data.withUnsafeBytes { rawBuffer in
                guard let baseAddress = rawBuffer.baseAddress else { return }
                AudioFileStreamParseBytes(streamID, UInt32(rawBuffer.count), baseAddress, [])
            }
            self.drainQueue()
        }
    }

    func close() {
        queue.async { [weak self] in
            guard let self else { return }
            self.isClosed = true
            if let converter = self.converter {
                AudioConverterDispose(converter)
                self.converter = nil
            }
            if let streamID = self.fileStreamID {
                AudioFileStreamClose(streamID)
                self.fileStreamID = nil
            }
            self.queuedPackets.removeAll()
        }
    }

    private func openStreamIfNeeded() {
        guard fileStreamID == nil else { return }
        let selfPointer = Unmanaged.passUnretained(self).toOpaque()
        var streamID: AudioFileStreamID?
        let status = AudioFileStreamOpen(
            selfPointer,
            { clientData, stream, propertyID, _ in
                let decoder = Unmanaged<StreamAudioDecoder>.fromOpaque(clientData).takeUnretainedValue()
                decoder.handlePropertyChange(stream: stream, propertyID: propertyID)
            },
            { clientData, numberBytes, numberPackets, inputData, packetDescriptions in
                let decoder = Unmanaged<StreamAudioDecoder>.fromOpaque(clientData).takeUnretainedValue()
                decoder.handlePackets(
                    numberBytes: numberBytes,
                    numberPackets: numberPackets,
                    inputData: inputData,
                    packetDescriptions: packetDescriptions
                )
            },
            fileTypeHint,
            &streamID
        )
        if status == noErr {
            fileStreamID = streamID
        }
    }

    private func handlePropertyChange(stream: AudioFileStreamID, propertyID: AudioFileStreamPropertyID) {
        guard propertyID == kAudioFileStreamProperty_DataFormat else { return }
        var asbd = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioFileStreamGetProperty(stream, kAudioFileStreamProperty_DataFormat, &size, &asbd) == noErr else {
            return
        }
        sourceFormat = asbd

        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 16000,
            channels: 1,
            interleaved: false
        ) else { return }
        outputFormat = targetFormat

        if let existing = converter {
            AudioConverterDispose(existing)
            converter = nil
        }

        var inFormat = sourceFormat
        var outFormat = targetFormat.streamDescription.pointee
        var newConverter: AudioConverterRef?
        if AudioConverterNew(&inFormat, &outFormat, &newConverter) == noErr {
            converter = newConverter
            if !reportedReady {
                reportedReady = true
                onStatus("已连接音频流，正在监听语音…")
            }
        }
    }

    private func handlePackets(
        numberBytes: UInt32,
        numberPackets: UInt32,
        inputData: UnsafeRawPointer,
        packetDescriptions: UnsafeMutablePointer<AudioStreamPacketDescription>?
    ) {
        guard !isClosed, numberBytes > 0 else { return }
        let bytes = Data(bytes: inputData, count: Int(numberBytes))

        if let descs = packetDescriptions {
            for index in 0..<Int(numberPackets) {
                let desc = descs[index]
                let start = Int(desc.mStartOffset)
                let length = Int(desc.mDataByteSize)
                guard start >= 0, length > 0, start + length <= bytes.count else { continue }
                let packetData = bytes.subdata(in: start..<(start + length))
                var localDesc = desc
                localDesc.mStartOffset = 0
                queuedPackets.append((data: packetData, desc: localDesc))
            }
        } else {
            queuedPackets.append((data: bytes, desc: nil))
        }
    }

    private func drainQueue() {
        guard !isClosed, let converter, let outputFormat else { return }

        while !queuedPackets.isEmpty {
            let packet = queuedPackets.removeFirst()
            let frameCapacity: AVAudioFrameCount = 4096
            guard let pcmBuffer = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: frameCapacity) else {
                return
            }
            pcmBuffer.frameLength = frameCapacity

            let hasDesc = packet.desc != nil
            let desc = packet.desc ?? AudioStreamPacketDescription(
                mStartOffset: 0,
                mVariableFramesInPacket: 0,
                mDataByteSize: UInt32(packet.data.count)
            )

            let state = PullState(data: packet.data, desc: desc, hasDesc: hasDesc)
            let statePtr = Unmanaged.passUnretained(state).toOpaque()
            var ioOutputPackets = frameCapacity

            let status = packet.data.withUnsafeBytes { rawBytes -> OSStatus in
                guard rawBytes.baseAddress != nil else { return -50 }
                return AudioConverterFillComplexBuffer(
                    converter,
                    { _, ioNumberDataPackets, ioData, outDataPacketDescription, inUserData in
                        guard let inUserData else {
                            ioNumberDataPackets.pointee = 0
                            return noErr
                        }
                        let pull = Unmanaged<PullState>.fromOpaque(inUserData).takeUnretainedValue()
                        if pull.consumed || pull.data.isEmpty {
                            ioNumberDataPackets.pointee = 0
                            return -1
                        }
                        pull.consumed = true

                        return pull.data.withUnsafeBytes { buf in
                            ioData.pointee.mNumberBuffers = 1
                            ioData.pointee.mBuffers.mNumberChannels = 1
                            ioData.pointee.mBuffers.mDataByteSize = UInt32(buf.count)
                            ioData.pointee.mBuffers.mData = UnsafeMutableRawPointer(mutating: buf.baseAddress)
                            if pull.hasDesc, let outDesc = outDataPacketDescription {
                                withUnsafeMutablePointer(to: &pull.desc) { ptr in
                                    outDesc.pointee = ptr
                                }
                            }
                            ioNumberDataPackets.pointee = 1
                            return noErr
                        }
                    },
                    statePtr,
                    &ioOutputPackets,
                    pcmBuffer.mutableAudioBufferList,
                    nil
                )
            }

            if (status == noErr || status == -1), ioOutputPackets > 0 {
                pcmBuffer.frameLength = ioOutputPackets
                // 过滤电台服务器连接瞬间的历史突增预加载（burst-on-connect）：
                // 若连接首秒内解码出的音频时长超过实际经过时间 + 1.2 秒，丢弃超前突发包，避免一开播就抢跑十几秒
                let now = Date()
                if streamConnectTime == nil {
                    streamConnectTime = now
                }
                totalDecodedFrames += Int64(ioOutputPackets)
                let decodedSeconds = Double(totalDecodedFrames) / outputFormat.sampleRate
                let elapsedWall = now.timeIntervalSince(streamConnectTime ?? now)
                if dropsConnectBurst && elapsedWall < 2.0 && decodedSeconds > elapsedWall + 1.2 {
                    continue
                }
                onPCMBuffer(pcmBuffer)
            }
        }
    }
}
