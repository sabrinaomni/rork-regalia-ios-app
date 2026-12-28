import AVFoundation
import Foundation
import os

/// Purely local, procedural audio engine for Abide stillness sessions.
/// Generates soft rain, a warm stillness harmonic drone, and gentle start/end
/// chimes entirely on-device using AVAudioEngine — no bundled media bloat and
/// zero network calls. Uses `.ambient` so iOS mute and volume controls are honoured.
final class StillnessAudioEngine {
    private let engine = AVAudioEngine()
    private var ambientNode: AVAudioSourceNode?
    private let state = RenderState()
    private var isStarted = false

    func start(soundscape: StillnessSoundscape) {
        configureSessionIfNeeded()
        setupGraphIfNeeded()
        state.setSoundscape(soundscape)
        state.setPaused(false)
        ensureEngineRunning()
    }

    func setSoundscape(_ soundscape: StillnessSoundscape) {
        state.setSoundscape(soundscape)
        if soundscape != .silence {
            configureSessionIfNeeded()
            setupGraphIfNeeded()
            ensureEngineRunning()
        }
    }

    func pause() {
        state.setPaused(true)
    }

    func resume() {
        state.setPaused(false)
        ensureEngineRunning()
    }

    func playChime() {
        configureSessionIfNeeded()
        setupGraphIfNeeded()
        ensureEngineRunning()
        state.triggerChime()
    }

    func stop() {
        state.setPaused(true)
        state.setSoundscape(.silence)
        if engine.isRunning {
            engine.stop()
        }
        isStarted = false
    }

    private func configureSessionIfNeeded() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try session.setActive(true, options: [])
        } catch {
            // Respect silent / unavailable audio hardware without crashing.
        }
    }

    private func setupGraphIfNeeded() {
        guard ambientNode == nil else { return }
        let mainMixer = engine.mainMixerNode
        let outputFormat = engine.outputNode.inputFormat(forBus: 0)
        let sampleRate = outputFormat.sampleRate > 0 ? outputFormat.sampleRate : 44_100
        let channels = max(1, min(outputFormat.channelCount, 2))
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: channels) else {
            return
        }

        state.setSampleRate(Float(sampleRate))
        let renderState = state

        let node = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            renderState.render(frameCount: Int(frameCount), bufferList: audioBufferList)
            return noErr
        }

        engine.attach(node)
        engine.connect(node, to: mainMixer, format: format)
        mainMixer.outputVolume = 1.0
        ambientNode = node
    }

    private func ensureEngineRunning() {
        guard !engine.isRunning else { return }
        do {
            engine.prepare()
            try engine.start()
            isStarted = true
        } catch {
            isStarted = false
        }
    }
}

/// Real-time audio render state, isolated from MainActor so the AVAudioSourceNode
/// callback runs safely on the audio render thread without locks blocking.
private nonisolated final class RenderState: @unchecked Sendable {
    private struct Params {
        var soundscape: StillnessSoundscape = .silence
        var paused: Bool = false
        var chimeTrigger: Bool = false
        var sampleRate: Float = 44_100
    }

    private let lock = OSAllocatedUnfairLock(initialState: Params())

    // DSP state touched exclusively on the audio render thread.
    private var rng: UInt64 = 0x5EED_CAFE_1234_5678
    private var b0: Float = 0
    private var b1: Float = 0
    private var b2: Float = 0
    private var lpL: Float = 0
    private var lpR: Float = 0
    private var rainLfoPhase: Float = 0
    private var dronePhase1: Float = 0
    private var dronePhase2: Float = 0
    private var dronePhase3: Float = 0
    private var dronePhase4: Float = 0
    private var droneLfoPhase: Float = 0
    private var ambientGain: Float = 0

    // Chime oscillator state (soft warm singing bowl).
    private var chimeEnv: Float = 0
    private var chimePhase1: Float = 0
    private var chimePhase2: Float = 0
    private var chimePhase3: Float = 0

    func setSoundscape(_ soundscape: StillnessSoundscape) {
        lock.withLock { $0.soundscape = soundscape }
    }

    func setPaused(_ paused: Bool) {
        lock.withLock { $0.paused = paused }
    }

    func setSampleRate(_ rate: Float) {
        lock.withLock { $0.sampleRate = max(8_000, rate) }
    }

    func triggerChime() {
        lock.withLock { $0.chimeTrigger = true }
    }

    func render(frameCount: Int, bufferList: UnsafeMutablePointer<AudioBufferList>) {
        let params = lock.withLock { state -> Params in
            let copy = state
            state.chimeTrigger = false
            return copy
        }

        if params.chimeTrigger {
            chimeEnv = 1.0
            chimePhase1 = 0
            chimePhase2 = 0
            chimePhase3 = 0
        }

        let sr = params.sampleRate
        let twoPi = Float.pi * 2
        let targetGain: Float = (params.paused || params.soundscape == .silence) ? 0.0 : 1.0
        let gainStep: Float = 1.0 / (sr * 0.45) // 450 ms smooth fade

        let abl = UnsafeMutableAudioBufferListPointer(bufferList)
        guard !abl.isEmpty else { return }

        let leftPtr = abl[0].mData?.assumingMemoryBound(to: Float.self)
        let rightPtr = abl.count > 1 ? abl[1].mData?.assumingMemoryBound(to: Float.self) : nil

        // D3 (146.83 Hz) + A3 (220 Hz) + D4 (293.66 Hz) + F#4 (369.99 Hz) warm fifth/major pad
        let f1: Float = 146.83 / sr
        let f2: Float = 220.00 / sr
        let f3: Float = 293.66 / sr
        let f4: Float = 369.99 / sr
        let droneLfoInc: Float = 0.09 / sr
        let rainLfoInc: Float = 0.06 / sr

        // Singing bowl chime around 528 Hz with gentle fifth + octave overtone
        let c1: Float = 528.0 / sr
        let c2: Float = 792.0 / sr
        let c3: Float = 1056.0 / sr
        let chimeDecay: Float = exp(-1.55 / sr)

        for i in 0..<frameCount {
            if ambientGain < targetGain {
                ambientGain = min(targetGain, ambientGain + gainStep)
            } else if ambientGain > targetGain {
                ambientGain = max(targetGain, ambientGain - gainStep)
            }

            var outL: Float = 0
            var outR: Float = 0

            if ambientGain > 0.0001 {
                switch params.soundscape {
                case .softRain:
                    let whiteL = nextNoise()
                    let whiteR = nextNoise()
                    // Pink-ish 3-pole warmth filter for soft steady rainfall
                    b0 = 0.997 * b0 + whiteL * 0.029
                    b1 = 0.985 * b1 + whiteL * 0.032
                    b2 = 0.950 * b2 + whiteL * 0.048
                    let pink = b0 + b1 + b2 + whiteL * 0.018

                    rainLfoPhase += rainLfoInc
                    if rainLfoPhase >= 1 { rainLfoPhase -= 1 }
                    let swell = 0.84 + 0.16 * sin(rainLfoPhase * twoPi)

                    lpL = lpL * 0.72 + (pink + whiteL * 0.012) * 0.28
                    lpR = lpR * 0.72 + (pink + whiteR * 0.012) * 0.28

                    outL = lpL * 0.28 * swell * ambientGain
                    outR = lpR * 0.28 * swell * ambientGain

                case .stillnessDrone:
                    dronePhase1 += f1; if dronePhase1 >= 1 { dronePhase1 -= 1 }
                    dronePhase2 += f2; if dronePhase2 >= 1 { dronePhase2 -= 1 }
                    dronePhase3 += f3; if dronePhase3 >= 1 { dronePhase3 -= 1 }
                    dronePhase4 += f4; if dronePhase4 >= 1 { dronePhase4 -= 1 }
                    droneLfoPhase += droneLfoInc; if droneLfoPhase >= 1 { droneLfoPhase -= 1 }

                    let breathe = 0.78 + 0.22 * sin(droneLfoPhase * twoPi)
                    let shimmer = 0.72 + 0.28 * cos(droneLfoPhase * twoPi * 0.5)

                    let s1 = sin(dronePhase1 * twoPi) * 0.40
                    let s2 = sin(dronePhase2 * twoPi) * 0.28 * breathe
                    let s3 = sin(dronePhase3 * twoPi) * 0.18 * shimmer
                    let s4 = sin(dronePhase4 * twoPi) * 0.07 * breathe

                    let padL = (s1 + s2 + s3 * 0.9 + s4 * 1.1) * 0.14 * ambientGain
                    let padR = (s1 + s2 + s3 * 1.1 + s4 * 0.9) * 0.14 * ambientGain
                    outL = padL
                    outR = padR

                case .silence:
                    break
                }
            }

            if chimeEnv > 0.0002 {
                chimePhase1 += c1; if chimePhase1 >= 1 { chimePhase1 -= 1 }
                chimePhase2 += c2; if chimePhase2 >= 1 { chimePhase2 -= 1 }
                chimePhase3 += c3; if chimePhase3 >= 1 { chimePhase3 -= 1 }

                let bell = (
                    sin(chimePhase1 * twoPi) * 0.65 +
                    sin(chimePhase2 * twoPi) * 0.22 * chimeEnv +
                    sin(chimePhase3 * twoPi) * 0.10 * chimeEnv * chimeEnv
                ) * chimeEnv * 0.22

                outL += bell
                outR += bell
                chimeEnv *= chimeDecay
            } else {
                chimeEnv = 0
            }

            leftPtr?[i] = outL
            rightPtr?[i] = outR
        }
    }

    @inline(__always)
    private func nextNoise() -> Float {
        // Fast xorshift64* PRNG for real-time audio thread
        rng ^= rng >> 12
        rng ^= rng << 25
        rng ^= rng >> 27
        let val = rng &* 2685821657736338717
        let normalized = Float(val >> 40) / Float(1 << 24)
        return normalized * 2.0 - 1.0
    }
}
