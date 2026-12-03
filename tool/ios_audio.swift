
// MARK: - Ytunes' own player for iPhone
//
// AVPlayer with an MTAudioProcessingTap on the song's audio: a 10-band equalizer and a
// loudness boost run on the sound itself, and its spectrum feeds the visualizer. Two
// players take turns so one song can fade into the next. The lock screen, Control
// Centre, headphones and CarPlay talk to it through MPRemoteCommandCenter. Flutter drives
// it on "ytunes/audio" and hears from it on "ytunes/audio/events" and "ytunes/audio/fft".
// Added to AppDelegate.swift by tool/patch_platforms.py.

import Accelerate
import AVFoundation
import MediaPlayer

final class YtunesDsp {
    static let bands: [Double] = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    var enabled = false
    var gains = [Double](repeating: 0, count: 10)
    var loudness: Double = 0
    var sampleRate: Double = 44100
    var channels = 2
    var floatData = true
    // Per band: b0 b1 b2 a1 a2.
    private var coef = [Double](repeating: 0, count: 50)
    // Per channel and band: x1 x2 y1 y2.
    private var state = [Double](repeating: 0, count: 8 * 10 * 4)
    private var dirty = true

    // Visualizer: a mono ring of 1024 samples and its FFT.
    private let fftSize = 1024
    private var ring = [Float](repeating: 0, count: 1024)
    private var ringAt = 0
    private var lastSent = CFAbsoluteTimeGetCurrent()
    private lazy var fftSetup = vDSP_create_fftsetup(10, FFTRadix(kFFTRadix2))
    var fftSink: FlutterEventSink?

    func update(enabled: Bool, gains: [Double], loudness: Double) {
        self.enabled = enabled
        for i in 0..<10 { self.gains[i] = i < gains.count ? gains[i] : 0 }
        self.loudness = loudness
        dirty = true
    }

    func prepare(sampleRate: Double, channels: Int, float: Bool) {
        self.sampleRate = sampleRate
        self.channels = min(channels, 8)
        self.floatData = float
        state = [Double](repeating: 0, count: 8 * 10 * 4)
        dirty = true
    }

    private func compute() {
        for (i, f) in YtunesDsp.bands.enumerated() {
            let g = gains[i]
            let freq = min(f, sampleRate * 0.45)
            let a = pow(10.0, g / 40.0)
            let w0 = 2.0 * Double.pi * freq / sampleRate
            let alpha = sin(w0) / (2.0 * 1.41)
            let cw = cos(w0)
            let a0 = 1.0 + alpha / a
            coef[i * 5 + 0] = (1.0 + alpha * a) / a0
            coef[i * 5 + 1] = (-2.0 * cw) / a0
            coef[i * 5 + 2] = (1.0 - alpha * a) / a0
            coef[i * 5 + 3] = (-2.0 * cw) / a0
            coef[i * 5 + 4] = (1.0 - alpha / a) / a0
        }
        dirty = false
    }

    func process(_ list: UnsafeMutableAudioBufferListPointer, frames: Int) {
        guard floatData, frames > 0 else { return }
        if dirty { compute() }
        let gain = Float(pow(10.0, loudness / 20.0))
        let active = enabled && (gains.contains { $0 != 0 } || loudness > 0)
        let interleaved = list.count == 1 && channels > 1
        for (b, buffer) in list.enumerated() {
            guard let raw = buffer.mData else { continue }
            let data = raw.assumingMemoryBound(to: Float.self)
            let chans = interleaved ? channels : 1
            let count = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
            if active {
                for c in 0..<chans {
                    let ch = interleaved ? c : min(b, 7)
                    for band in 0..<10 where gains[band] != 0 {
                        let k = band * 5
                        let b0 = coef[k], b1 = coef[k + 1], b2 = coef[k + 2], a1 = coef[k + 3], a2 = coef[k + 4]
                        let s = (ch * 10 + band) * 4
                        var x1 = state[s], x2 = state[s + 1], y1 = state[s + 2], y2 = state[s + 3]
                        var i = c
                        while i < count {
                            let x = Double(data[i])
                            let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
                            x2 = x1; x1 = x; y2 = y1; y1 = y
                            data[i] = Float(y)
                            i += chans
                        }
                        state[s] = x1; state[s + 1] = x2; state[s + 2] = y1; state[s + 3] = y2
                    }
                    if loudness > 0 {
                        var i = c
                        while i < count {
                            // A soft limit so the boost doesn't clip.
                            let v = data[i] * gain
                            data[i] = v / (1 + abs(v) * 0.25) * 1.25
                            i += chans
                        }
                    }
                }
            }
            if b == 0 && fftSink != nil {
                var i = 0
                while i < count {
                    ring[ringAt] = data[i]
                    ringAt += 1
                    if ringAt == fftSize {
                        ringAt = 0
                        spectrum()
                    }
                    i += chans
                }
            }
        }
    }

    private func spectrum() {
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastSent > 0.033, let setup = fftSetup else { return }
        lastSent = now
        var window = [Float](repeating: 0, count: fftSize)
        vDSP_hann_window(&window, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))
        var input = [Float](repeating: 0, count: fftSize)
        vDSP_vmul(ring, 1, window, 1, &input, 1, vDSP_Length(fftSize))
        var real = [Float](repeating: 0, count: fftSize / 2)
        var imag = [Float](repeating: 0, count: fftSize / 2)
        var mags = [Float](repeating: 0, count: fftSize / 2)
        real.withUnsafeMutableBufferPointer { rp in
            imag.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                input.withUnsafeBufferPointer { inp in
                    inp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: fftSize / 2) {
                        vDSP_ctoz($0, 2, &split, 1, vDSP_Length(fftSize / 2))
                    }
                }
                vDSP_fft_zrip(setup, &split, 1, 10, FFTDirection(FFT_FORWARD))
                vDSP_zvabs(&split, 1, &mags, 1, vDSP_Length(fftSize / 2))
            }
        }
        let n = fftSize / 2
        var bars = [Double](repeating: 0, count: 32)
        for bar in 0..<32 {
            let lo = max(1, Int(pow(Double(n), Double(bar) / 32.0)))
            let hi = min(n, max(lo + 1, Int(ceil(pow(Double(n), Double(bar + 1) / 32.0)))))
            var m: Float = 0
            for k in lo..<hi { m = max(m, mags[k]) }
            bars[bar] = min(1.0, log(1.0 + Double(m)) / log(1.0 + 64.0))
        }
        DispatchQueue.main.async { [weak self] in self?.fftSink?(bars) }
    }
}

private func ytTapInit(_ tap: MTAudioProcessingTap, _ clientInfo: UnsafeMutableRawPointer?, _ storage: UnsafeMutablePointer<UnsafeMutableRawPointer?>) {
    storage.pointee = clientInfo
}

private func ytTapFinalize(_ tap: MTAudioProcessingTap) {}

private func ytTapPrepare(_ tap: MTAudioProcessingTap, _ maxFrames: CMItemCount, _ format: UnsafePointer<AudioStreamBasicDescription>) {
    let dsp = Unmanaged<YtunesDsp>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    let f = format.pointee
    dsp.prepare(sampleRate: f.mSampleRate, channels: Int(f.mChannelsPerFrame), float: (f.mFormatFlags & kAudioFormatFlagIsFloat) != 0 && f.mBitsPerChannel == 32)
}

private func ytTapUnprepare(_ tap: MTAudioProcessingTap) {}

private func ytTapProcess(_ tap: MTAudioProcessingTap, _ frames: CMItemCount, _ flags: MTAudioProcessingTapFlags, _ buffers: UnsafeMutablePointer<AudioBufferList>, _ framesOut: UnsafeMutablePointer<CMItemCount>, _ flagsOut: UnsafeMutablePointer<MTAudioProcessingTapFlags>) {
    guard MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, nil, framesOut) == noErr else { return }
    let dsp = Unmanaged<YtunesDsp>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    dsp.process(UnsafeMutableAudioBufferListPointer(buffers), frames: Int(framesOut.pointee))
}

final class YtunesAudio: NSObject, FlutterStreamHandler {
    static let shared = YtunesAudio()

    let dsp = YtunesDsp()
    private var players = [AVPlayer(), AVPlayer()]
    private var active = 0
    private var sink: FlutterEventSink?
    private var timeObserver: Any?
    private weak var timeObserverOwner: AVPlayer?
    private var observers: [NSKeyValueObservation] = []
    private var endObserver: NSObjectProtocol?
    private var volume: Float = 1
    private var rate: Float = 1
    private var varispeed = false
    private var wantPlaying = false
    private var info: [String: Any] = [:]
    private var crossfadeSecs: Double = 0
    private var nextReady = false
    private var fading = false

    private var player: AVPlayer { players[active] }
    private var other: AVPlayer { players[1 - active] }

    static func register(_ registry: FlutterPluginRegistry) {
        let r: FlutterPluginRegistrar? = registry.registrar(forPlugin: "YtunesAudio")
        guard let registrar = r else { return }
        let m = FlutterMethodChannel(name: "ytunes/audio", binaryMessenger: registrar.messenger())
        m.setMethodCallHandler { call, result in shared.handle(call, result) }
        FlutterEventChannel(name: "ytunes/audio/events", binaryMessenger: registrar.messenger()).setStreamHandler(shared)
        FlutterEventChannel(name: "ytunes/audio/fft", binaryMessenger: registrar.messenger()).setStreamHandler(YtunesFft())
        shared.setUpSession()
        shared.setUpRemote()
        // Whether a web link was copied, without reading the clipboard (no paste prompt).
        FlutterMethodChannel(name: "ytunes/clipboard", binaryMessenger: registrar.messenger()).setMethodCallHandler { call, result in
            guard call.method == "probe" else { result(FlutterMethodNotImplemented); return }
            let board = UIPasteboard.general
            if #available(iOS 14.0, *) {
                board.detectPatterns(for: [.probableWebURL]) { r in
                    let url = (try? r.get())?.contains(.probableWebURL) ?? false
                    DispatchQueue.main.async { result(["count": board.changeCount, "url": url]) }
                }
            } else {
                result(["count": board.changeCount, "url": board.hasURLs || board.hasStrings])
            }
        }
    }

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        sink = events
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        sink = nil
        return nil
    }

    private func send(_ e: [String: Any]) {
        DispatchQueue.main.async { self.sink?(e) }
    }

    private func setUpSession() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .default, options: [])
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            guard let self = self, let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt, let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            if type == .began {
                self.player.pause()
                self.state()
            } else if let o = n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt, AVAudioSession.InterruptionOptions(rawValue: o).contains(.shouldResume), self.wantPlaying {
                self.player.play()
                self.applyRate()
                self.state()
            }
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] n in
            // Headphones unplugged: pause, as every player does.
            guard let self = self, let raw = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt, AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
            self.wantPlaying = false
            self.player.pause()
            self.state()
        }
    }

    private func setUpRemote() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in self?.command("play"); return .success }
        c.pauseCommand.addTarget { [weak self] _ in self?.command("pause"); return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in self?.command("toggle"); return .success }
        c.nextTrackCommand.addTarget { [weak self] _ in self?.command("next"); return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in self?.command("previous"); return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            if let e = e as? MPChangePlaybackPositionCommandEvent { self?.command("seek", e.positionTime) }
            return .success
        }
    }

    private func command(_ name: String, _ arg: Double? = nil) {
        var e: [String: Any] = ["type": "command", "name": name]
        if let a = arg { e["value"] = a }
        send(e)
    }

    private func item(_ args: [String: Any]) -> AVPlayerItem? {
        guard let u = args["url"] as? String else { return nil }
        let url = u.hasPrefix("/") ? URL(fileURLWithPath: u) : URL(string: u)
        guard let url = url else { return nil }
        var options: [String: Any] = [:]
        if let h = args["headers"] as? [String: String], !h.isEmpty { options["AVURLAssetHTTPHeaderFieldsKey"] = h }
        let asset = AVURLAsset(url: url, options: options)
        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = varispeed ? .varispeed : .spectral
        // The tap goes on once the asset says which track is the sound (HLS has none to tap).
        asset.loadValuesAsynchronously(forKeys: ["tracks"]) { [weak self, weak item] in
            guard let self = self, let item = item, let track = asset.tracks(withMediaType: .audio).first else { return }
            DispatchQueue.main.async { self.tap(item, track) }
        }
        return item
    }

    private func tap(_ item: AVPlayerItem, _ track: AVAssetTrack) {
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: UnsafeMutableRawPointer(Unmanaged.passUnretained(dsp).toOpaque()),
            init: ytTapInit,
            finalize: ytTapFinalize,
            prepare: ytTapPrepare,
            unprepare: ytTapUnprepare,
            process: ytTapProcess)
        var tap: MTAudioProcessingTap?
        guard MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap) == noErr, let t = tap else { return }
        let params = AVMutableAudioMixInputParameters(track: track)
        params.audioTapProcessor = t
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        item.audioMix = mix
        send(["type": "tap", "on": true])
    }

    private func observe(_ p: AVPlayer) {
        if let o = timeObserver, let owner = timeObserverOwner { owner.removeTimeObserver(o) }
        timeObserver = nil
        observers.removeAll()
        if let e = endObserver { NotificationCenter.default.removeObserver(e) }
        timeObserverOwner = p
        timeObserver = p.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] _ in self?.tick() }
        observers.append(p.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in DispatchQueue.main.async { self?.state() } })
        if let item = p.currentItem {
            observers.append(item.observe(\.status, options: [.new]) { [weak self] item, _ in
                DispatchQueue.main.async {
                    if item.status == .failed { self?.send(["type": "error", "message": item.error?.localizedDescription ?? "failed"]) }
                    self?.state()
                }
            })
            endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                guard let self = self, !self.fading else { return }
                self.wantPlaying = false
                self.send(["type": "completed"])
            }
        }
    }

    private func seconds(_ t: CMTime) -> Double {
        let s = CMTimeGetSeconds(t)
        return s.isFinite ? s : 0
    }

    private func state() {
        let p = player
        let dur = p.currentItem.map { seconds($0.duration) } ?? 0
        let playing = p.timeControlStatus != .paused
        send([
            "type": "state",
            "playing": playing,
            "buffering": p.timeControlStatus == .waitingToPlayAtSpecifiedRate,
            "position": seconds(p.currentTime()),
            "duration": dur,
        ])
        nowPlaying()
    }

    private func tick() {
        let p = player
        let pos = seconds(p.currentTime())
        let dur = p.currentItem.map { seconds($0.duration) } ?? 0
        send(["type": "position", "position": pos, "duration": dur, "playing": p.timeControlStatus != .paused, "buffering": p.timeControlStatus == .waitingToPlayAtSpecifiedRate])
        // Crossfade: start the next song this many seconds before the end.
        if crossfadeSecs > 0, nextReady, !fading, dur > crossfadeSecs * 2, dur - pos <= crossfadeSecs, p.timeControlStatus == .playing {
            startFade()
        }
    }

    private func startFade() {
        fading = true
        let from = player
        let to = other
        to.volume = 0
        to.play()
        to.rate = rate
        let steps = max(1, Int(crossfadeSecs * 20))
        var step = 0
        Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] timer in
            guard let self = self else { timer.invalidate(); return }
            step += 1
            let f = Float(step) / Float(steps)
            from.volume = self.volume * (1 - f)
            to.volume = self.volume * f
            if step >= steps {
                timer.invalidate()
                from.pause()
                from.replaceCurrentItem(with: nil)
                self.active = 1 - self.active
                self.fading = false
                self.nextReady = false
                self.observe(self.player)
                self.setInfo(self.nextInfo)
                self.send(["type": "advanced"])
                self.state()
            }
        }
    }

    private func applyRate() {
        if player.timeControlStatus != .paused || wantPlaying { player.rate = rate }
    }

    private func nowPlaying() {
        var i = info
        let p = player
        if let item = p.currentItem { i[MPMediaItemPropertyPlaybackDuration] = seconds(item.duration) }
        i[MPNowPlayingInfoPropertyElapsedPlaybackTime] = seconds(p.currentTime())
        i[MPNowPlayingInfoPropertyPlaybackRate] = p.timeControlStatus == .paused ? 0.0 : Double(rate)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = i
    }

    private func setInfo(_ args: [String: Any]) {
        var i: [String: Any] = [:]
        i[MPMediaItemPropertyTitle] = args["title"] as? String ?? ""
        i[MPMediaItemPropertyArtist] = args["artist"] as? String ?? ""
        if let a = args["album"] as? String { i[MPMediaItemPropertyAlbumTitle] = a }
        info = i
        nowPlaying()
        let art = args["art"] as? String
        DispatchQueue.global().async { [weak self] in
            guard let art = art else { return }
            let data: Data? = art.hasPrefix("/") ? FileManager.default.contents(atPath: art) : (URL(string: art).flatMap { try? Data(contentsOf: $0) })
            guard let d = data, let image = UIImage(data: d) else { return }
            DispatchQueue.main.async {
                guard let self = self, (self.info[MPMediaItemPropertyTitle] as? String) == (args["title"] as? String ?? "") else { return }
                self.info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                self.nowPlaying()
            }
        }
    }

    /// The lock screen's animated cover (iOS 26): Apple Music's square motion video of
    /// the album, saved on the phone, with the still cover as its first frame.
    private func setAnimatedArtwork(_ args: [String: Any]) {
#if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            let key = MPNowPlayingInfoProperty1x1AnimatedArtwork
            guard (info[MPMediaItemPropertyTitle] as? String) == (args["title"] as? String ?? "") else { return }
            guard let id = args["id"] as? String, let video = args["video"] as? String, let preview = args["preview"] as? String,
                  let image = UIImage(contentsOfFile: preview) else {
                if info.removeValue(forKey: key) != nil { nowPlaying() }
                return
            }
            guard MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys.contains(key) else { return }
            let url = URL(fileURLWithPath: video)
            info[key] = MPMediaItemAnimatedArtwork(
                artworkID: id,
                previewImageRequestHandler: { _ in image },
                videoAssetFileURLRequestHandler: { _ in url }
            )
            nowPlaying()
        }
#endif
    }

    private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any] ?? [:]
        switch call.method {
        case "load":
            try? AVAudioSession.sharedInstance().setActive(true)
            other.replaceCurrentItem(with: nil)
            nextReady = false
            guard let item = item(args) else { result(FlutterError(code: "url", message: "bad url", details: nil)); return }
            player.replaceCurrentItem(with: item)
            player.volume = volume
            observe(player)
            setInfo(args)
            if let start = args["start"] as? Double, start > 0 {
                player.seek(to: CMTime(seconds: start, preferredTimescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero)
            }
            if (args["autoplay"] as? Bool) ?? true {
                wantPlaying = true
                player.play()
                player.rate = rate
            }
            result(nil)
        case "prepareNext":
            // The next song, waiting in the other player for the crossfade.
            guard let item = item(args) else { result(nil); return }
            other.replaceCurrentItem(with: item)
            other.volume = 0
            nextInfo = args
            nextReady = true
            result(nil)
        case "cancelNext":
            other.replaceCurrentItem(with: nil)
            nextReady = false
            result(nil)
        case "play":
            try? AVAudioSession.sharedInstance().setActive(true)
            wantPlaying = true
            player.play()
            player.rate = rate
            result(nil)
        case "pause":
            wantPlaying = false
            player.pause()
            result(nil)
        case "stop":
            wantPlaying = false
            player.pause()
            player.replaceCurrentItem(with: nil)
            other.replaceCurrentItem(with: nil)
            result(nil)
        case "seek":
            let s = args["position"] as? Double ?? 0
            player.seek(to: CMTime(seconds: s, preferredTimescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in self?.state() }
            result(nil)
        case "volume":
            volume = Float(args["volume"] as? Double ?? 1)
            if !fading { player.volume = volume }
            result(nil)
        case "rate":
            rate = Float(args["rate"] as? Double ?? 1)
            varispeed = args["varispeed"] as? Bool ?? false
            player.currentItem?.audioTimePitchAlgorithm = varispeed ? .varispeed : .spectral
            applyRate()
            result(nil)
        case "eq":
            dsp.update(enabled: args["enabled"] as? Bool ?? false, gains: args["gains"] as? [Double] ?? [], loudness: args["loudness"] as? Double ?? 0)
            result(nil)
        case "crossfade":
            crossfadeSecs = args["seconds"] as? Double ?? 0
            result(nil)
        case "info":
            setInfo(args)
            result(nil)
        case "animatedArtwork":
            setAnimatedArtwork(args)
            result(nil)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    var nextInfo: [String: Any] = [:]
}

final class YtunesFft: NSObject, FlutterStreamHandler {
    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        YtunesAudio.shared.dsp.fftSink = events
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        YtunesAudio.shared.dsp.fftSink = nil
        return nil
    }
}
