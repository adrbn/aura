import AVFoundation
import Accelerate
import MediaToolbox
import Observation
#if os(macOS)
import CoreAudio
#endif

@Observable
final class EqualizerManager: @unchecked Sendable {
    static let shared = EqualizerManager()

    @ObservationIgnored private var curve: EQCurve
    var isEnabled: Bool { snapshot().curve.isActive }

    /// Bumped with every change of curve, so each tap rebuilds its filters on its next buffer.
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private let lock = NSLock()

    /// Where the sound is going now, for the per-output profiles. Set on the main thread.
    private(set) var output: AudioOutput? = nil

    init() {
        curve = AppSettings.shared.eqCurve
        watchOutput()
    }

    /// Plays whatever the settings now say: call after any change to the preset, Custom or a profile.
    func refresh() {
        let newCurve = AppSettings.shared.eqCurve
        lock.lock()
        curve = newCurve
        revision += 1
        lock.unlock()
    }

    // MARK: - Output

    /// Follows the output, switching to the profile kept for each one as it changes.
    private func watchOutput() {
        outputChanged()
        #if os(macOS)
        var address = Self.defaultOutputAddress
        _ = AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
            self?.outputChanged()
        }
        #else
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.outputChanged()
        }
        #endif
    }

    private func outputChanged() {
        let current = Self.currentOutput()
        if current != output { output = current }
        let settings = AppSettings.shared
        if settings.eqFollowOutput(current?.id) {
            settings.save()
            refresh()
            AppLogger.shared.log("🎛️ EQ: \(settings.eqActiveProfile?.name ?? settings.eqPreset.rawValue) for \(current?.name ?? "no output")")
        }
    }

    #if os(macOS)
    private static let defaultOutputAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    #endif

    /// The output in use: the first port of the route on iPhone, the default device on a Mac,
    /// named by its device name (which is also its key there).
    static func currentOutput() -> AudioOutput? {
        #if os(macOS)
        var address = defaultOutputAddress
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr,
              device != 0 else { return nil }
        var nameAddress = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var name: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &nameAddress, 0, nil, &size, &name) == noErr,
              let cfName = name?.takeRetainedValue() else { return nil }
        let deviceName = cfName as String
        return AudioOutput(id: deviceName, name: deviceName)
        #else
        guard let port = AVAudioSession.sharedInstance().currentRoute.outputs.first else { return nil }
        return AudioOutput(id: port.uid, name: port.portName)
        #endif
    }

    // MARK: - MTAudioProcessingTap

    /// Puts the EQ's tap on an item — and, for a clip that stops mid-song, a fade over its
    /// last `fadeOut` seconds rather than a cut.
    func attachToPlayerItem(_ item: AVPlayerItem, fadeOut: TimeInterval? = nil) {
        Task { await attach(to: item, fadeOut: fadeOut) }
    }

    /// The same, finished when the tap is in place — for an item that must sound right from
    /// its first sample, like a song taking over from its preview mid-phrase.
    func attach(to item: AVPlayerItem, fadeOut: TimeInterval? = nil) async {
        let tracks: [AVAssetTrack]
        do {
            tracks = try await item.asset.loadTracks(withMediaType: .audio)
        } catch {
            AppLogger.shared.log("⚠️ EQ: loadTracks error: \(error.localizedDescription)")
            return
        }
        guard let track = tracks.first else {
            AppLogger.shared.log("⚠️ EQ: no audio track found")
            return
        }

        // Each tap carries its own filter memory: two can run at once — a preview and its
        // song, crossing over — and one shared set of delay lines garbles both.
        let context = Unmanaged.passRetained(EQTapContext(manager: self)).toOpaque()
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: context,
            `init`: eqTapInit,
            finalize: eqTapFinalize,
            prepare: eqTapPrepare,
            unprepare: eqTapUnprepare,
            process: eqTapProcess
        )

        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(
            kCFAllocatorDefault, &callbacks,
            kMTAudioProcessingTapCreationFlag_PreEffects, &tap
        )

        guard status == noErr, let audioTap = tap else {
            Unmanaged<EQTapContext>.fromOpaque(context).release()
            AppLogger.shared.log("❌ EQ: tap creation failed (\(status))")
            return
        }

        let params = AVMutableAudioMixInputParameters(track: track)
        params.audioTapProcessor = audioTap
        if let fadeOut, let length = try? await item.asset.load(.duration),
           length.isNumeric, length.seconds > fadeOut * 2 {
            let fade = CMTime(seconds: fadeOut, preferredTimescale: 600)
            params.setVolumeRamp(fromStartVolume: 1, toEndVolume: 0,
                                 timeRange: CMTimeRange(start: length - fade, duration: fade))
        }

        let audioMix = AVMutableAudioMix()
        audioMix.inputParameters = [params]

        await MainActor.run {
            item.audioMix = audioMix
        }
        AppLogger.shared.log("🎛️ EQ tap attached")
    }

    /// The curve and its revision, read together.
    fileprivate func snapshot() -> (curve: EQCurve, revision: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (curve, revision)
    }

    // MARK: - Biquad

    /// One biquad per band, the preamp folded into the first; nil when the curve is flat.
    fileprivate static func makeSetup(curve: EQCurve, sampleRate: Float) -> (setup: vDSP_biquad_Setup, sections: Int)? {
        guard curve.isActive else { return nil }
        var coefficients = curve.bands.flatMap { $0.coefficients(sampleRate: Double(sampleRate)) }
        if coefficients.isEmpty { coefficients = [1, 0, 0, 0, 0] }
        let preamp = pow(10.0, Double(curve.preamp) / 20.0)
        for i in 0..<3 { coefficients[i] *= preamp }
        let sections = coefficients.count / 5
        guard let setup = vDSP_biquad_CreateSetup(&coefficients, vDSP_Length(sections)) else { return nil }
        return (setup, sections)
    }
}

// MARK: - One tap's state

/// A tap's filters and their memory, rebuilt when the curve or the sample rate change.
/// Only the audio thread of its own tap touches it, apart from creation and release.
private final class EQTapContext {
    let manager: EqualizerManager
    private var setup: vDSP_biquad_Setup?
    private var builtRevision = -1
    private var sampleRate: Float = 44100
    private var sections = 0
    private var delayBuffers: [[Float]] = EQTapContext.freshDelays(sections: 0)

    init(manager: EqualizerManager) { self.manager = manager }

    deinit { if let setup { vDSP_biquad_DestroySetup(setup) } }

    /// `vDSP_biquad` keeps 2 × sections + 2 values of memory per channel.
    private static func freshDelays(sections: Int) -> [[Float]] {
        let count = 2 * sections + 2
        return [[Float](repeating: 0, count: count), [Float](repeating: 0, count: count)]
    }

    func prepare(sampleRate newRate: Float) {
        sampleRate = newRate
        delayBuffers = Self.freshDelays(sections: sections)
        builtRevision = -1
    }

    func process(_ bufferList: UnsafeMutablePointer<AudioBufferList>, frames: CMItemCount) {
        let current = manager.snapshot()
        if current.revision != builtRevision {
            if let old = setup { vDSP_biquad_DestroySetup(old) }
            let built = EqualizerManager.makeSetup(curve: current.curve, sampleRate: sampleRate)
            setup = built?.setup
            // A different number of bands needs memory of a different size; the same number
            // keeps its memory, so a drag of a band is heard without a click.
            if let built, built.sections != sections {
                sections = built.sections
                delayBuffers = Self.freshDelays(sections: sections)
            }
            builtRevision = current.revision
        }
        guard let setup else { return }

        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        if buffers.count >= 2 {
            // Non-interleaved
            for ch in 0..<min(buffers.count, 2) {
                guard let data = buffers[ch].mData?.assumingMemoryBound(to: Float.self) else { continue }
                vDSP_biquad(setup, &delayBuffers[ch], data, 1, data, 1, vDSP_Length(frames))
            }
        } else if buffers.count == 1, let data = buffers[0].mData?.assumingMemoryBound(to: Float.self) {
            // Interleaved
            let channels = Int(buffers[0].mNumberChannels)
            if channels >= 2 {
                vDSP_biquad(setup, &delayBuffers[0], data, vDSP_Stride(channels), data, vDSP_Stride(channels), vDSP_Length(frames))
                vDSP_biquad(setup, &delayBuffers[1], data.advanced(by: 1), vDSP_Stride(channels), data.advanced(by: 1), vDSP_Stride(channels), vDSP_Length(frames))
            } else {
                vDSP_biquad(setup, &delayBuffers[0], data, 1, data, 1, vDSP_Length(frames))
            }
        }
    }
}

// MARK: - Tap Callbacks

private func eqTapInit(
    tap: MTAudioProcessingTap,
    clientInfo: UnsafeMutableRawPointer?,
    tapStorageOut: UnsafeMutablePointer<UnsafeMutableRawPointer?>
) {
    tapStorageOut.pointee = clientInfo
}

/// The tap is gone: its context, retained when the tap was made, goes with it.
private func eqTapFinalize(tap: MTAudioProcessingTap) {
    Unmanaged<EQTapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
}

private func eqTapPrepare(
    tap: MTAudioProcessingTap,
    maxFrames: CMItemCount,
    processingFormat: UnsafePointer<AudioStreamBasicDescription>
) {
    let context = Unmanaged<EQTapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    context.prepare(sampleRate: Float(processingFormat.pointee.mSampleRate))
}

private func eqTapUnprepare(tap: MTAudioProcessingTap) {}

private func eqTapProcess(
    tap: MTAudioProcessingTap,
    numberFrames: CMItemCount,
    flags: MTAudioProcessingTapFlags,
    bufferListInOut: UnsafeMutablePointer<AudioBufferList>,
    numberFramesOut: UnsafeMutablePointer<CMItemCount>,
    flagsOut: UnsafeMutablePointer<MTAudioProcessingTapFlags>
) {
    let status = MTAudioProcessingTapGetSourceAudio(
        tap, numberFrames, bufferListInOut, flagsOut, nil, numberFramesOut
    )
    guard status == noErr else { return }
    let context = Unmanaged<EQTapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    context.process(bufferListInOut, frames: numberFrames)
}
