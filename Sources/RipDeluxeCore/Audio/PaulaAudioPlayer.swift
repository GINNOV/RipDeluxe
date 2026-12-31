import AVFoundation
import Foundation

@MainActor
public final class PaulaAudioPlayer: ObservableObject {
    @Published public private(set) var isPlaying = false
    @Published public private(set) var lastError: String?

    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private var attached = false

    public init() {}

    public func play(pcmSigned: Data, params: PaulaAudioParams) {
        stop()
        lastError = nil
        guard !pcmSigned.isEmpty else {
            lastError = "No audio samples in selection."
            return
        }

        let rate = max(1000.0, PaulaAudio.sampleRate(period: params.period, clock: params.clock))
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else {
            lastError = "Unsupported audio format at \(Int(rate)) Hz."
            return
        }

        if !attached {
            engine.attach(playerNode)
            attached = true
        }
        engine.disconnectNodeOutput(playerNode)
        engine.connect(playerNode, to: engine.mainMixerNode, format: format)

        do {
            if !engine.isRunning {
                try engine.start()
            }
        } catch {
            lastError = "Audio engine error: \(error.localizedDescription)"
            return
        }

        let floats = PaulaAudio.decodeSignedPCMToFloat(pcmSigned, volume64: params.volume)
        if params.loopEnabled {
            let lStart = min(max(0, params.loopStart), max(0, floats.count - 1))
            let lEnd = params.loopLength > 0
                ? min(floats.count, lStart + params.loopLength)
                : floats.count

            if lStart > 0 && lEnd > lStart {
                let introSamples = Array(floats[0..<lStart])
                let loopSamples = Array(floats[lStart..<lEnd])
                guard let introBuf = makeBuffer(samples: introSamples, format: format),
                      let loopBuf = makeBuffer(samples: loopSamples, format: format) else {
                    lastError = "Could not allocate audio buffer."
                    return
                }
                playerNode.scheduleBuffer(introBuf, at: nil, options: [], completionHandler: nil)
                playerNode.scheduleBuffer(loopBuf, at: nil, options: [.loops], completionHandler: nil)
            } else {
                let loopSlice = lEnd > lStart ? Array(floats[lStart..<lEnd]) : floats
                guard let loopBuf = makeBuffer(samples: loopSlice, format: format) else {
                    lastError = "Could not allocate audio buffer."
                    return
                }
                playerNode.scheduleBuffer(loopBuf, at: nil, options: [.loops], completionHandler: nil)
            }
        } else {
            guard let buf = makeBuffer(samples: floats, format: format) else {
                lastError = "Could not allocate audio buffer."
                return
            }
            playerNode.scheduleBuffer(buf, at: nil, options: []) { [weak self] in
                Task { @MainActor [weak self] in
                    self?.isPlaying = false
                }
            }
        }

        playerNode.play()
        isPlaying = true
    }

    public func stop() {
        if playerNode.isPlaying {
            playerNode.stop()
        }
        isPlaying = false
    }

    private func makeBuffer(samples: [Float], format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard !samples.isEmpty else { return nil }
        let frameCount = AVAudioFrameCount(samples.count)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            return nil
        }
        buffer.frameLength = frameCount
        if let channel = buffer.floatChannelData?[0] {
            samples.withUnsafeBufferPointer { ptr in
                if let base = ptr.baseAddress {
                    channel.update(from: base, count: samples.count)
                }
            }
        }
        return buffer
    }
}
