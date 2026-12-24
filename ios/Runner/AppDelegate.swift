import AVFoundation
import AVKit
import CoreMedia
import Darwin
import Flutter
import KSPlayer
import MediaPlayer
import Network
import ObjectiveC
import UIKit

// MARK: - Nativní záznam pádů (NSSetUncaughtExceptionHandler + async-signal-safe POSIX signály)

private enum NativeCrashLogger {
    private static var crashLogPathPtr: UnsafeMutablePointer<CChar>?
    private static var installed = false

    static var logFileURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("kinoplus_log.txt")
    }

    static func install() {
        guard !installed else { return }
        installed = true

        if let url = logFileURL {
            crashLogPathPtr = strdup(url.path)
        }

        NSSetUncaughtExceptionHandler { exception in
            let symbols = exception.callStackSymbols.prefix(12).joined(separator: " | ")
            let msg = "[CRASH_NS_EXCEPTION] \(exception.name.rawValue): \(exception.reason ?? "unknown") | \(symbols)\n"
            NativeCrashLogger.appendSync(msg)
        }

        let signals: [Int32] = [SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGTRAP]
        for sig in signals {
            signal(sig, kinoNativeSignalHandler)
        }
    }

    static func appendSync(_ line: String) {
        guard let url = logFileURL else { return }
        let data = Data(line.utf8)
        if FileManager.default.fileExists(atPath: url.path) {
            if let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
                try? handle.synchronize()
            }
        } else {
            try? data.write(to: url, options: .atomic)
        }
    }

    fileprivate static func writeSignalCrash(signal sig: Int32) {
        guard let pathPtr = crashLogPathPtr else { return }
        let fd = Darwin.open(pathPtr, O_WRONLY | O_CREAT | O_APPEND, 0o644)
        guard fd >= 0 else { return }

        // Čistý stack buffer bez Swift String / heap alokace (100% async-signal-safe)
        let prefix: StaticString = "[CRASH_SIGNAL] Fatal POSIX signal "
        prefix.withUTF8Buffer { buf in
            if let base = buf.baseAddress {
                _ = Darwin.write(fd, base, buf.count)
            }
        }

        var num = sig < 0 ? -sig : sig
        var digits: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) = (0, 0, 0, 0, 0, 10) // '\n' na konci
        withUnsafeMutableBytes(of: &digits) { rawBuf in
            guard let ptr = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            var idx = 5
            repeat {
                idx -= 1
                ptr[idx] = UInt8(48 + (num % 10))
                num /= 10
            } while num > 0 && idx > 0
            _ = Darwin.write(fd, ptr.advanced(by: idx), 6 - idx)
        }

        Darwin.fsync(fd)
        Darwin.close(fd)
    }
}

private func kinoNativeSignalHandler(sig: Int32) {
    NativeCrashLogger.writeSignalCrash(signal: sig)
    signal(sig, SIG_DFL)
    raise(sig)
}

// MARK: - Thread-safe sdílený stav sítě (prevence data race mezi NWPathMonitor a hlavním vláknem)

private final class NetworkStateStore {
    static let shared = NetworkStateStore()
    private let lock = NSLock()
    private var _type: String = "unknown"

    var currentType: String {
        get {
            lock.lock()
            let val = _type
            lock.unlock()
            return val
        }
        set {
            lock.lock()
            _type = newValue
            lock.unlock()
        }
    }

    var isCellular: Bool {
        currentType == "cellular"
    }
}

// MARK: - KSOptions konfigurace (adaptivní pro Wi-Fi / mobilní data, Zero-Copy AVSampleBufferDisplayLayer)

final class KinoPlusKSOptions: KSOptions {
    init(isCellular: Bool) {
        super.init()
        hardwareDecode = true
        asynchronousDecompression = true
        isLoopPlay = false
        isSecondOpen = true
        isAccurateSeek = false
        isSeekImageSubtitle = false
        registerRemoteControll = false

        // Minimální přednačtený buffer 5 s na datech i Wi-Fi proti buffering zásekům,
        // současně maxBufferDuration omezeno na 20 s pro udržení RAM pod 250 MB.
        if isCellular {
            probesize = 512_000
            maxAnalyzeDuration = 500_000
            preferredForwardBufferDuration = 5.0
            formatContextOptions["probesize"] = 512_000
            formatContextOptions["analyzeduration"] = 500_000
        } else {
            probesize = 1_000_000
            maxAnalyzeDuration = 1_000_000
            preferredForwardBufferDuration = 5.0
            formatContextOptions["probesize"] = 1_000_000
            formatContextOptions["analyzeduration"] = 1_000_000
        }
        maxBufferDuration = 20.0

        formatContextOptions["reconnect"] = 1
        formatContextOptions["reconnect_streamed"] = 1
        formatContextOptions["reconnect_delay_max"] = 2
        formatContextOptions["rw_timeout"] = 5_000_000
        formatContextOptions["multiple_requests"] = 1
    }

    override func isUseDisplayLayer() -> Bool {
        true
    }

    func applyHeaders(_ headers: [String: String]) {
        guard !headers.isEmpty else { return }
        var headerLines: [String] = []
        for (key, value) in headers {
            if key.caseInsensitiveCompare("User-Agent") == .orderedSame {
                formatContextOptions["user_agent"] = value
            } else {
                headerLines.append("\(key): \(value)")
            }
        }
        if !headerLines.isEmpty {
            formatContextOptions["headers"] = headerLines.joined(separator: "\r\n") + "\r\n"
        }
    }
}

// MARK: - Správa skrytí spodního systémového indikátoru (Home Indicator) při přehrávání

private final class HomeIndicatorController {
    static let shared = HomeIndicatorController()
    var isHidden: Bool = false
    private init() {}
}

extension FlutterViewController {
    private static func swizzleMethod(_ originalSel: Selector, _ swizzledSel: Selector) {
        guard let originalMethod = class_getInstanceMethod(FlutterViewController.self, originalSel),
              let swizzledMethod = class_getInstanceMethod(FlutterViewController.self, swizzledSel)
        else {
            return
        }
        if class_addMethod(
            FlutterViewController.self,
            originalSel,
            method_getImplementation(swizzledMethod),
            method_getTypeEncoding(swizzledMethod)
        ) {
            class_replaceMethod(
                FlutterViewController.self,
                swizzledSel,
                method_getImplementation(originalMethod),
                method_getTypeEncoding(originalMethod)
            )
        } else {
            method_exchangeImplementations(originalMethod, swizzledMethod)
        }
    }

    private static let kinoSwizzleOnce: Void = {
        swizzleMethod(
            #selector(getter: UIViewController.prefersHomeIndicatorAutoHidden),
            #selector(kino_prefersHomeIndicatorAutoHidden)
        )
        swizzleMethod(
            #selector(getter: UIViewController.childForHomeIndicatorAutoHidden),
            #selector(kino_childForHomeIndicatorAutoHidden)
        )
    }()

    @objc fileprivate func kino_prefersHomeIndicatorAutoHidden() -> Bool {
        if HomeIndicatorController.shared.isHidden {
            return true
        }
        return kino_prefersHomeIndicatorAutoHidden()
    }

    @objc fileprivate func kino_childForHomeIndicatorAutoHidden() -> UIViewController? {
        if HomeIndicatorController.shared.isHidden {
            return nil
        }
        return kino_childForHomeIndicatorAutoHidden()
    }

    static func enableKinoHomeIndicatorControl() {
        _ = kinoSwizzleOnce
    }
}

// MARK: - Asynchronní parser externích .srt / .vtt titulků na background queue

private struct ExternalSubtitleCue {
    let start: TimeInterval
    let end: TimeInterval
    let text: String
}

private final class SrtVttSubtitleParser {
    private let lock = NSLock()
    private let parseQueue = DispatchQueue(label: "cz.kinoplus.subtitleParser", qos: .userInitiated)
    private var cues: [ExternalSubtitleCue] = []
    private var generation: UInt64 = 0
    private var activeFlag: Bool = false

    var isEmpty: Bool {
        lock.lock()
        let empty = !activeFlag
        lock.unlock()
        return empty
    }

    func clear() {
        lock.lock()
        generation &+= 1
        activeFlag = false
        cues.removeAll()
        lock.unlock()
    }

    func load(from pathOrUri: String, completion: (() -> Void)? = nil) {
        lock.lock()
        generation &+= 1
        let expectedGen = generation
        activeFlag = true
        cues.removeAll()
        lock.unlock()

        parseQueue.async { [weak self] in
            guard let self else { return }
            let fileURL: URL
            if pathOrUri.hasPrefix("file://"), let parsed = URL(string: pathOrUri) {
                fileURL = parsed
            } else {
                fileURL = URL(fileURLWithPath: pathOrUri)
            }
            guard let raw = try? String(contentsOf: fileURL, encoding: .utf8) else {
                self.lock.lock()
                if self.generation == expectedGen {
                    self.activeFlag = false
                }
                self.lock.unlock()
                DispatchQueue.main.async { completion?() }
                return
            }

            let parsedCues = Self.parse(content: raw)
            self.lock.lock()
            if self.generation == expectedGen {
                self.cues = parsedCues
            }
            self.lock.unlock()
            DispatchQueue.main.async { completion?() }
        }
    }

    func text(at time: TimeInterval) -> String? {
        guard time.isFinite, time >= 0 else { return nil }
        lock.lock()
        let snapshot = cues
        lock.unlock()
        guard !snapshot.isEmpty else { return nil }

        var low = 0
        var high = snapshot.count - 1
        var candidate = -1
        while low <= high {
            let mid = (low + high) / 2
            if snapshot[mid].start <= time {
                candidate = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        guard candidate >= 0 else { return nil }

        var activeTexts: [String] = []
        var idx = candidate
        while idx >= 0 {
            let cue = snapshot[idx]
            if time <= cue.end {
                activeTexts.insert(cue.text, at: 0)
            } else if time - cue.end > 12.0 {
                break
            }
            idx -= 1
        }
        return activeTexts.isEmpty ? nil : activeTexts.joined(separator: "\n")
    }

    private static func parse(content: String) -> [ExternalSubtitleCue] {
        let normalized = content
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let blocks = normalized.components(separatedBy: "\n\n")
        var parsedCues: [ExternalSubtitleCue] = []
        parsedCues.reserveCapacity(blocks.count)

        for block in blocks {
            let lines = block
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map { String($0).trimmingCharacters(in: .whitespaces) }
            guard !lines.isEmpty else { continue }

            var timeLineIdx: Int?
            for (idx, line) in lines.enumerated() {
                if line.contains("-->") {
                    timeLineIdx = idx
                    break
                }
            }
            guard let tIdx = timeLineIdx else { continue }
            let timeParts = lines[tIdx].components(separatedBy: "-->")
            guard timeParts.count >= 2,
                  let start = parseTimestamp(timeParts[0]),
                  let end = parseTimestamp(timeParts[1])
            else {
                continue
            }
            let textLines = lines.dropFirst(tIdx + 1).filter { !$0.isEmpty }
            guard !textLines.isEmpty else { continue }
            let cleaned = cleanCueText(textLines.joined(separator: "\n"))
            if !cleaned.isEmpty {
                parsedCues.append(ExternalSubtitleCue(start: start, end: end, text: cleaned))
            }
        }
        parsedCues.sort { $0.start < $1.start }
        return parsedCues
    }

    private static func parseTimestamp(_ raw: String) -> TimeInterval? {
        let token = raw
            .trimmingCharacters(in: .whitespaces)
            .components(separatedBy: .whitespaces)
            .first ?? ""
        let normalized = token.replacingOccurrences(of: ",", with: ".")
        let parts = normalized.components(separatedBy: ":")
        if parts.count == 3,
           let h = Double(parts[0]),
           let m = Double(parts[1]),
           let s = Double(parts[2])
        {
            return h * 3600.0 + m * 60.0 + s
        } else if parts.count == 2,
                  let m = Double(parts[0]),
                  let s = Double(parts[1])
        {
            return m * 60.0 + s
        }
        return nil
    }

    private static func cleanCueText(_ input: String) -> String {
        input
            .replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\{\\\\[^}]+\\}", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Registr aktivní platform view pro PiP kanál

private final class KSPlayerViewRegistry {
    static let shared = KSPlayerViewRegistry()
    weak var activeView: KSPlayerPlatformView?
    private init() {}
}

private final class PlayerCleanupBox {
    var playerLayer: KSPlayerLayer?

    func cleanup() {
        guard let layer = playerLayer else { return }
        playerLayer = nil
        let releaseWork = {
            layer.delegate = nil
            if let mePlayer = layer.player as? KSMEPlayer {
                if #available(iOS 15.0, *) {
                    mePlayer.pipController?.delegate = nil
                    mePlayer.pipController?.contentSource = nil
                }
                mePlayer.audioOutput.pause()
                mePlayer.audioOutput.flush()
                mePlayer.audioOutput.renderSource = nil
                if let metalView = mePlayer.videoOutput as? MetalPlayView {
                    metalView.isPipSubtitleEnabled = false
                    metalView.pipSubtitleProvider = nil
                    metalView.renderSource = nil
                    metalView.displayLayerDelegate = nil
                    metalView.flush()
                    metalView.invalidate()
                }
            }
            layer.player.view?.removeFromSuperview()
            layer.pause()
            layer.stop()
        }
        if Thread.isMainThread {
            releaseWork()
        } else {
            DispatchQueue.main.async(execute: releaseWork)
        }
    }
}

// MARK: - Nativní PlatformView obalující KSPlayerLayer

final class KSPlayerPlatformView: NSObject, FlutterPlatformView, KSPlayerLayerDelegate {
    private let containerView: UIView = {
        let v = UIView(frame: .zero)
        v.backgroundColor = .black
        v.clipsToBounds = true
        return v
    }()

    private let ksChannel: FlutterMethodChannel
    private let pipChannel: FlutterMethodChannel
    private let cleanupBox = PlayerCleanupBox()

    private var playerLayer: KSPlayerLayer? {
        get { cleanupBox.playerLayer }
        set { cleanupBox.playerLayer = newValue }
    }

    private var pendingResumeSec: Int?
    private var desiredVolume: Float = 1.0
    private var desiredRate: Float = 1.0
    private var autoPipEnabled: Bool = true
    private var desiredPlaying: Bool = true
    private var isNightModeActive: Bool = false
    private var lastUserPlaybackCommandTime: TimeInterval = 0

    private var isPlaying = false
    private var lastPipActive = false
    private var isRestoringFromPip = false
    private var wasInBackground = false
    private var lastEmittedSubTrackCount = -1
    private var lastPositionEmitTime: TimeInterval = 0
    private var lastEmittedTimeSec: TimeInterval = -10

    private let externalSubParser = SrtVttSubtitleParser()
    private var subtitleDisabled = false
    private var activeEmbeddedSubTrack: FFmpegAssetTrack?
    private var cachedEmbeddedParts: [SubtitlePart] = []
    private var subtitleDelaySec: TimeInterval = 0.0
    private var lastResolvedSubText: String = ""
    private var lastSentSubText: String = ""
    private var lastObservedTime: TimeInterval = 0.0

    init(frame: CGRect, viewIdentifier _: Int64, messenger: FlutterBinaryMessenger) {
        KSOptions.firstPlayerType = KSMEPlayer.self
        KSOptions.secondPlayerType = KSMEPlayer.self
        KSOptions.canBackgroundPlay = true
        KSOptions.isPipPopViewController = false

        ksChannel = FlutterMethodChannel(name: "cz.kinoplus/ksplayer", binaryMessenger: messenger)
        pipChannel = FlutterMethodChannel(name: "cz.kinoplus/native_pip", binaryMessenger: messenger)
        super.init()

        containerView.frame = frame
        KSPlayerViewRegistry.shared.activeView = self

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )

        ksChannel.setMethodCallHandler { [weak self] call, result in
            self?.handlePlayerCall(call, result: result)
        }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        cleanupBox.cleanup()
    }

    func view() -> UIView {
        containerView
    }

    @objc private func handleDidEnterBackground() {
        wasInBackground = true
    }

    @objc private func handleDidBecomeActive() {
        guard wasInBackground else { return }
        wasInBackground = false
        recoverAudioSessionAndDisplay(resumeIfDesired: false)
    }

    private func recoverAudioSessionAndDisplay(resumeIfDesired: Bool) {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(
                .playback,
                mode: .moviePlayback,
                options: [.allowAirPlay, .allowBluetooth]
            )
            try session.setActive(true)
        } catch {}

        guard let layer = playerLayer else { return }
        if let mePlayer = layer.player as? KSMEPlayer {
            mePlayer.enterForeground()
            if let metalView = mePlayer.videoOutput as? MetalPlayView {
                metalView.prepareForPictureInPictureIfNeeded()
            }
        }
        if resumeIfDesired, desiredPlaying, !lastPipActive {
            if !layer.state.isPlaying {
                layer.play()
            }
        }
    }

    private static func safeMilliseconds(_ seconds: TimeInterval) -> Int {
        guard seconds.isFinite, !seconds.isNaN, seconds > 0 else { return 0 }
        let ms = (seconds * 1000.0).rounded()
        guard ms.isFinite, !ms.isNaN else { return 0 }
        let clamped = min(ms, 86_400_000.0)
        return max(0, Int(clamped))
    }

    // MARK: - Ovládání přes cz.kinoplus/ksplayer

    private func handlePlayerCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any]
        switch call.method {
        case "load":
            guard let urlStr = args?["url"] as? String,
                  !urlStr.isEmpty,
                  let url = URL(string: urlStr)
            else {
                result(FlutterError(code: "INVALID_URL", message: "Neplatná URL streamu.", details: nil))
                return
            }
            let headers = args?["headers"] as? [String: String] ?? [:]
            let resumeSec = (args?["resumeSec"] as? NSNumber)?.intValue
            loadMedia(url: url, headers: headers, resumeSec: resumeSec)
            result(true)

        case "play":
            lastUserPlaybackCommandTime = CACurrentMediaTime()
            desiredPlaying = true
            isPlaying = true
            playerLayer?.play()
            emitPlaybackState(
                stateStr: playerLayer?.state == .buffering ? "buffering" : "playing",
                isPlaying: true,
                buffering: playerLayer?.state == .buffering
            )
            result(true)

        case "pause":
            lastUserPlaybackCommandTime = CACurrentMediaTime()
            desiredPlaying = false
            isPlaying = false
            playerLayer?.pause()
            emitPlaybackState(stateStr: "paused", isPlaying: false, buffering: false)
            result(true)

        case "playOrPause":
            lastUserPlaybackCommandTime = CACurrentMediaTime()
            if desiredPlaying {
                desiredPlaying = false
                isPlaying = false
                playerLayer?.pause()
                emitPlaybackState(stateStr: "paused", isPlaying: false, buffering: false)
            } else {
                desiredPlaying = true
                isPlaying = true
                playerLayer?.play()
                emitPlaybackState(stateStr: "playing", isPlaying: true, buffering: playerLayer?.state == .buffering)
            }
            result(true)

        case "stop":
            desiredPlaying = false
            cleanupPlayer()
            result(true)

        case "setNightMode":
            let enabled = (args?["enabled"] as? Bool) ?? false
            isNightModeActive = enabled
            if let layer = playerLayer {
                if enabled {
                    if !layer.options.audioFilters.contains(where: { $0.contains("dynaudnorm") }) {
                        layer.options.audioFilters = layer.options.audioFilters + ["dynaudnorm=f=150:g=15:p=0.9:m=10.0"]
                    }
                } else if !layer.options.audioFilters.isEmpty {
                    layer.options.audioFilters = layer.options.audioFilters.filter { !$0.contains("dynaudnorm") }
                }
            }
            result(true)

        case "suspendBuffering":
            if !lastPipActive, let mePlayer = playerLayer?.player as? KSMEPlayer {
                wasInBackground = true
                mePlayer.suspendNetworkBuffering()
            }
            result(true)

        case "resumeFromForeground":
            if wasInBackground {
                wasInBackground = false
                recoverAudioSessionAndDisplay(resumeIfDesired: true)
            }
            result(true)

        case "seek":
            let posMs = (args?["positionMs"] as? NSNumber)?.doubleValue ?? 0.0
            let targetSec = posMs.isFinite ? max(0.0, posMs / 1000.0) : 0.0
            let keepPlaying = desiredPlaying
            cachedEmbeddedParts.removeAll()
            lastPositionEmitTime = 0
            lastEmittedTimeSec = -10
            playerLayer?.seek(time: targetSec, autoPlay: keepPlaying) { _ in }
            result(true)

        case "setRate":
            let rawRate = (args?["rate"] as? NSNumber)?.doubleValue ?? 1.0
            let rate = Float(rawRate.isFinite ? max(0.25, min(4.0, rawRate)) : 1.0)
            desiredRate = rate
            playerLayer?.player.playbackRate = rate
            result(true)

        case "setVolume":
            let rawVol = (args?["volume"] as? NSNumber)?.doubleValue ?? 100.0
            let safeVol = rawVol.isFinite ? rawVol : 100.0
            desiredVolume = max(0.0, min(2.0, Float(safeVol / 100.0)))
            playerLayer?.player.playbackVolume = desiredVolume
            result(true)

        case "setAudioTrack":
            let trackId = args?["id"] as? String ?? "auto"
            selectAudioTrack(id: trackId)
            result(true)

        case "setSubtitleTrack":
            let trackId = args?["id"] as? String ?? "auto"
            let uri = args?["uri"] as? String
            selectSubtitleTrack(id: trackId, uri: uri)
            result(true)

        case "setSubtitleDelay":
            let rawDelay = (args?["delaySec"] as? NSNumber)?.doubleValue ?? 0.0
            let delay = rawDelay.isFinite ? rawDelay : 0.0
            subtitleDelaySec = delay
            activeEmbeddedSubTrack?.delay = delay
            updateAndEmitSubtitle(at: lastObservedTime)
            result(true)

        case "dispose":
            desiredPlaying = false
            cleanupPlayer()
            result(true)

        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // MARK: - PiP ovládání přes cz.kinoplus/native_pip

    func handlePipCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "isSupported":
            if #available(iOS 15.0, *) {
                result(AVPictureInPictureController.isPictureInPictureSupported())
            } else {
                result(false)
            }

        case "startPip":
            if #available(iOS 15.0, *),
               let mePlayer = playerLayer?.player as? KSMEPlayer,
               let pip = mePlayer.pipController
            {
                if let metalView = mePlayer.videoOutput as? MetalPlayView {
                    metalView.prepareForPictureInPictureIfNeeded()
                    guard metalView.isReadyForPictureInPicture else {
                        result(false)
                        return
                    }
                    metalView.isPipSubtitleEnabled = true
                }
                pip.delegate = self
                pip.canStartPictureInPictureAutomaticallyFromInline = autoPipEnabled
                isRestoringFromPip = false
                if !pip.isPictureInPictureActive {
                    pip.startPictureInPicture()
                }
                result(true)
            } else {
                result(false)
            }

        case "stopPip":
            if #available(iOS 15.0, *),
               let mePlayer = playerLayer?.player as? KSMEPlayer,
               let pip = mePlayer.pipController,
               pip.isPictureInPictureActive
            {
                isRestoringFromPip = true
                pip.stopPictureInPicture()
                result(true)
            } else {
                result(false)
            }

        case "updateState":
            if let args = call.arguments as? [String: Any],
               let nextAuto = args["autoPip"] as? Bool
            {
                autoPipEnabled = nextAuto
                playerLayer?.options.canStartPictureInPictureAutomaticallyFromInline = nextAuto
                if #available(iOS 15.0, *),
                   let mePlayer = playerLayer?.player as? KSMEPlayer
                {
                    mePlayer.pipController?.delegate = self
                    mePlayer.pipController?.canStartPictureInPictureAutomaticallyFromInline = nextAuto
                    mePlayer.pipController?.invalidatePlaybackState()
                }
            }
            result(true)

        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // MARK: - Inicializace a životní cyklus KSPlayerLayer

    private func loadMedia(url: URL, headers: [String: String], resumeSec: Int?) {
        cleanupPlayer()
        desiredPlaying = true
        wasInBackground = false
        lastUserPlaybackCommandTime = 0
        pendingResumeSec = (resumeSec ?? 0) > 10 ? resumeSec : nil
        lastEmittedSubTrackCount = -1
        lastResolvedSubText = ""
        lastSentSubText = ""
        lastPositionEmitTime = 0
        lastEmittedTimeSec = -10
        cachedEmbeddedParts.removeAll()

        let options = KinoPlusKSOptions(isCellular: NetworkStateStore.shared.isCellular)
        options.canStartPictureInPictureAutomaticallyFromInline = autoPipEnabled
        options.applyHeaders(headers)
        if isNightModeActive {
            options.audioFilters = ["dynaudnorm=f=150:g=15:p=0.9:m=10.0"]
        }

        let layer = KSPlayerLayer(url: url, options: options, delegate: self)
        playerLayer = layer

        attachVideoView(from: layer)
        layer.player.playbackVolume = desiredVolume
        layer.player.playbackRate = desiredRate

        if #available(iOS 15.0, *), let mePlayer = layer.player as? KSMEPlayer {
            mePlayer.pipController?.delegate = self
            mePlayer.pipController?.canStartPictureInPictureAutomaticallyFromInline = autoPipEnabled
        }
    }

    private func attachVideoView(from layer: KSPlayerLayer) {
        guard let videoView = layer.player.view else { return }
        if videoView.superview === containerView {
            if let metalView = videoView as? MetalPlayView {
                metalView.pipSubtitleProvider = { [weak self] _ in
                    self?.lastResolvedSubText
                }
            }
            return
        }
        for subview in containerView.subviews {
            subview.removeFromSuperview()
        }
        videoView.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(videoView)
        NSLayoutConstraint.activate([
            videoView.topAnchor.constraint(equalTo: containerView.topAnchor),
            videoView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            videoView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
            videoView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
        ])

        if let metalView = videoView as? MetalPlayView {
            metalView.pipSubtitleProvider = { [weak self] _ in
                self?.lastResolvedSubText
            }
        }
    }

    private func cleanupPlayer() {
        cleanupBox.cleanup()
        for subview in containerView.subviews {
            subview.removeFromSuperview()
        }
        externalSubParser.clear()
        isPlaying = false
        lastPipActive = false
        isRestoringFromPip = false
        wasInBackground = false
        activeEmbeddedSubTrack = nil
        cachedEmbeddedParts.removeAll()
        lastResolvedSubText = ""
        lastSentSubText = ""
    }

    private func emitPlaybackState(stateStr: String, isPlaying: Bool, buffering: Bool) {
        ksChannel.invokeMethod("onPlaybackState", arguments: [
            "state": stateStr,
            "isPlaying": isPlaying,
            "isBuffering": buffering,
        ])
    }

    // MARK: - Audio & Subtitle stopy

    private func emitTracks(from layer: KSPlayerLayer) {
        let audioTracks = layer.player.tracks(mediaType: .audio)
        let subTracks = layer.player.tracks(mediaType: .subtitle)
        lastEmittedSubTrackCount = subTracks.count

        var audioList: [[String: Any]] = []
        var activeAudioId = "auto"
        for (idx, tr) in audioTracks.enumerated() {
            let idStr = (tr as? FFmpegAssetTrack).map { String($0.trackID) } ?? String(idx)
            if tr.isEnabled {
                activeAudioId = idStr
            }
            audioList.append([
                "id": idStr,
                "title": tr.name,
                "language": tr.languageCode ?? "",
            ])
        }

        var subList: [[String: Any]] = []
        var activeSubId = subtitleDisabled ? "no" : "auto"
        if !externalSubParser.isEmpty {
            activeSubId = "external"
        } else if let activeEmb = activeEmbeddedSubTrack {
            activeSubId = String(activeEmb.trackID)
        }

        for (idx, tr) in subTracks.enumerated() {
            let idStr = (tr as? FFmpegAssetTrack).map { String($0.trackID) } ?? String(idx)
            subList.append([
                "id": idStr,
                "title": tr.name,
                "language": tr.languageCode ?? "",
            ])
        }

        ksChannel.invokeMethod("onTracks", arguments: [
            "audio": audioList,
            "subtitle": subList,
            "activeAudioId": activeAudioId,
            "activeSubtitleId": activeSubId,
        ])
    }

    private func selectAudioTrack(id: String) {
        guard let layer = playerLayer else { return }
        let tracks = layer.player.tracks(mediaType: .audio)
        if id == "auto", let first = tracks.first {
            layer.player.select(track: first)
            emitTracks(from: layer)
            return
        }
        if let target = tracks.first(where: { ($0 as? FFmpegAssetTrack).map { String($0.trackID) } == id }) {
            layer.player.select(track: target)
            emitTracks(from: layer)
        }
    }

    private func selectSubtitleTrack(id: String, uri: String?) {
        cachedEmbeddedParts.removeAll()
        if id == "no" {
            subtitleDisabled = true
            externalSubParser.clear()
            activeEmbeddedSubTrack = nil
            updateAndEmitSubtitle(at: lastObservedTime)
            if let layer = playerLayer {
                emitTracks(from: layer)
            }
            return
        }

        subtitleDisabled = false
        if let uri, !uri.isEmpty {
            activeEmbeddedSubTrack = nil
            externalSubParser.load(from: uri) { [weak self] in
                guard let self else { return }
                self.updateAndEmitSubtitle(at: self.lastObservedTime)
            }
            if let layer = playerLayer {
                emitTracks(from: layer)
            }
            return
        }

        externalSubParser.clear()
        guard let layer = playerLayer else { return }
        let tracks = layer.player.tracks(mediaType: .subtitle)
        if id == "auto" {
            activeEmbeddedSubTrack = tracks.first(where: { $0.isEnabled }) as? FFmpegAssetTrack
        } else if let target = tracks.first(where: { ($0 as? FFmpegAssetTrack).map { String($0.trackID) } == id }) as? FFmpegAssetTrack {
            activeEmbeddedSubTrack = target
            target.delay = subtitleDelaySec
            if target.isImageSubtitle {
                layer.player.select(track: target)
            }
        }
        updateAndEmitSubtitle(at: lastObservedTime)
        emitTracks(from: layer)
    }

    private func updateAndEmitSubtitle(at currentTime: TimeInterval) {
        guard currentTime.isFinite else { return }
        lastObservedTime = currentTime
        let text: String
        if subtitleDisabled {
            text = ""
        } else if !externalSubParser.isEmpty {
            text = externalSubParser.text(at: currentTime - subtitleDelaySec) ?? ""
        } else if let track = activeEmbeddedSubTrack {
            text = pollEmbeddedSubtitle(track: track, at: currentTime - subtitleDelaySec)
        } else {
            text = ""
        }

        lastResolvedSubText = text
        if text != lastSentSubText {
            lastSentSubText = text
            ksChannel.invokeMethod("onSubtitle", arguments: ["text": text])
        }
    }

    private func pollEmbeddedSubtitle(track: FFmpegAssetTrack, at time: TimeInterval) -> String {
        guard time.isFinite else { return "" }
        let found = track.search(for: time)
        if !found.isEmpty {
            cachedEmbeddedParts = found
        }
        let active = cachedEmbeddedParts.filter { part in
            time >= part.start && time <= part.end
        }
        let texts = active.compactMap { $0.text?.string.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return texts.joined(separator: "\n")
    }

    // MARK: - KSPlayerLayerDelegate

    func player(layer: KSPlayerLayer, state: KSPlayerState) {
        let inEchoWindow = (CACurrentMediaTime() - lastUserPlaybackCommandTime) < 0.42
        var stateStr = "idle"
        var buffering = false

        switch state {
        case .initialized, .preparing:
            stateStr = "preparing"
            buffering = true
            isPlaying = desiredPlaying
        case .readyToPlay:
            stateStr = "ready"
            buffering = false
            attachVideoView(from: layer)
            layer.player.playbackVolume = desiredVolume
            layer.player.playbackRate = desiredRate
            if #available(iOS 15.0, *), let mePlayer = layer.player as? KSMEPlayer {
                mePlayer.pipController?.delegate = self
                mePlayer.pipController?.canStartPictureInPictureAutomaticallyFromInline = autoPipEnabled
                mePlayer.pipController?.invalidatePlaybackState()
            }
            emitTracks(from: layer)
            lastPositionEmitTime = 0
            if let resume = pendingResumeSec {
                pendingResumeSec = nil
                layer.seek(time: TimeInterval(resume), autoPlay: desiredPlaying) { _ in }
            } else if !desiredPlaying {
                layer.pause()
            }
            isPlaying = desiredPlaying
        case .buffering:
            stateStr = "buffering"
            buffering = true
            isPlaying = desiredPlaying
        case .bufferFinished:
            if !desiredPlaying {
                layer.pause()
                stateStr = "paused"
                buffering = false
                isPlaying = false
            } else {
                stateStr = "playing"
                buffering = false
                isPlaying = true
            }
        case .paused:
            if desiredPlaying, inEchoWindow {
                return
            }
            stateStr = "paused"
            buffering = false
            isPlaying = false
        case .playedToTheEnd:
            stateStr = "completed"
            buffering = false
            desiredPlaying = false
            isPlaying = false
            ksChannel.invokeMethod("onCompleted", arguments: nil)
        case .error:
            stateStr = "error"
            buffering = false
            desiredPlaying = false
            isPlaying = false
        }

        emitPlaybackState(stateStr: stateStr, isPlaying: isPlaying, buffering: buffering)
    }

    func player(layer: KSPlayerLayer, currentTime: TimeInterval, totalTime: TimeInterval) {
        let safeCurrent = currentTime.isFinite ? max(0.0, currentTime) : 0.0
        let safeTotal = totalTime.isFinite ? max(0.0, totalTime) : 0.0
        let now = CACurrentMediaTime()
        if (now - lastPositionEmitTime >= 0.25) || abs(safeCurrent - lastEmittedTimeSec) >= 1.5 {
            lastPositionEmitTime = now
            lastEmittedTimeSec = safeCurrent
            let posMs = Self.safeMilliseconds(safeCurrent)
            let durMs = Self.safeMilliseconds(safeTotal)
            let bufMs = max(posMs, Self.safeMilliseconds(layer.player.playableTime))
            ksChannel.invokeMethod("onPosition", arguments: [
                "positionMs": posMs,
                "durationMs": durMs,
                "bufferedMs": bufMs,
            ])
        }

        let subTracksCount = layer.player.tracks(mediaType: .subtitle).count
        if subTracksCount != lastEmittedSubTrackCount {
            emitTracks(from: layer)
        }
        updateAndEmitSubtitle(at: safeCurrent)
    }

    func player(layer _: KSPlayerLayer, finish error: Error?) {
        if let error {
            desiredPlaying = false
            isPlaying = false
            ksChannel.invokeMethod("onError", arguments: ["message": error.localizedDescription])
        } else {
            desiredPlaying = false
            isPlaying = false
            ksChannel.invokeMethod("onCompleted", arguments: nil)
        }
    }

    func player(layer _: KSPlayerLayer, bufferedCount _: Int, consumeTime _: TimeInterval) {}
}

// MARK: - AVPictureInPictureControllerDelegate

@available(iOS 15.0, *)
extension KSPlayerPlatformView: AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerWillStartPictureInPicture(_: AVPictureInPictureController) {
        isRestoringFromPip = false
        if let mePlayer = playerLayer?.player as? KSMEPlayer,
           let metalView = mePlayer.videoOutput as? MetalPlayView
        {
            metalView.isPipSubtitleEnabled = true
        }
        if !lastPipActive {
            lastPipActive = true
            pipChannel.invokeMethod("onPipStarted", arguments: nil)
        }
    }

    func pictureInPictureControllerDidStartPictureInPicture(_: AVPictureInPictureController) {
        if let mePlayer = playerLayer?.player as? KSMEPlayer,
           let metalView = mePlayer.videoOutput as? MetalPlayView
        {
            metalView.isPipSubtitleEnabled = true
        }
        if !lastPipActive {
            lastPipActive = true
            pipChannel.invokeMethod("onPipStarted", arguments: nil)
        }
    }

    func pictureInPictureController(
        _: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        isRestoringFromPip = true
        if let mePlayer = playerLayer?.player as? KSMEPlayer,
           let metalView = mePlayer.videoOutput as? MetalPlayView
        {
            metalView.isPipSubtitleEnabled = false
            metalView.prepareForPictureInPictureIfNeeded()
        }
        completionHandler(true)
    }

    func pictureInPictureControllerDidStopPictureInPicture(_: AVPictureInPictureController) {
        if let mePlayer = playerLayer?.player as? KSMEPlayer,
           let metalView = mePlayer.videoOutput as? MetalPlayView
        {
            metalView.isPipSubtitleEnabled = false
        }
        lastPipActive = false
        if isRestoringFromPip {
            isRestoringFromPip = false
            pipChannel.invokeMethod("onPipRestoreUI", arguments: nil)
        } else {
            desiredPlaying = false
            isPlaying = false
            lastUserPlaybackCommandTime = CACurrentMediaTime()
            playerLayer?.pause()
            pipChannel.invokeMethod("onPipStopped", arguments: nil)
            emitPlaybackState(stateStr: "paused", isPlaying: false, buffering: false)
        }
    }

    func pictureInPictureController(
        _: AVPictureInPictureController,
        failedToStartPictureInPictureWithError _: Error
    ) {
        isRestoringFromPip = false
        lastPipActive = false
        if let mePlayer = playerLayer?.player as? KSMEPlayer,
           let metalView = mePlayer.videoOutput as? MetalPlayView
        {
            metalView.isPipSubtitleEnabled = false
        }
        pipChannel.invokeMethod("onPipStopped", arguments: nil)
    }
}

final class KSPlayerPlatformViewFactory: NSObject, FlutterPlatformViewFactory {
    private let messenger: FlutterBinaryMessenger

    init(messenger: FlutterBinaryMessenger) {
        self.messenger = messenger
        super.init()
    }

    func create(
        withFrame frame: CGRect,
        viewIdentifier viewId: Int64,
        arguments _: Any?
    ) -> FlutterPlatformView {
        if Thread.isMainThread {
            return MainActor.assumeIsolated {
                KSPlayerPlatformView(frame: frame, viewIdentifier: viewId, messenger: messenger)
            }
        } else {
            return DispatchQueue.main.sync {
                MainActor.assumeIsolated {
                    KSPlayerPlatformView(frame: frame, viewIdentifier: viewId, messenger: messenger)
                }
            }
        }
    }

    func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
        FlutterStandardMessageCodec.sharedInstance()
    }
}

// MARK: - AppDelegate

@main
@objc class AppDelegate: FlutterAppDelegate {
    private var airPlayPicker: AVRoutePickerView?
    private var hiddenVolumeView: MPVolumeView?
    private weak var hiddenVolumeSlider: UISlider?
    private let pathMonitor = NWPathMonitor()

    private func activeRootViewController() -> UIViewController? {
        if let vc = self.window?.rootViewController {
            return vc
        }
        if #available(iOS 13.0, *) {
            for scene in UIApplication.shared.connectedScenes {
                if let windowScene = scene as? UIWindowScene {
                    for w in windowScene.windows where w.isKeyWindow {
                        return w.rootViewController
                    }
                    if let w = windowScene.windows.first {
                        return w.rootViewController
                    }
                }
            }
        }
        return nil
    }

    private func activeRootView() -> UIView? {
        activeRootViewController()?.view
    }

    private func findSlider(in view: UIView) -> UISlider? {
        if let slider = view as? UISlider {
            return slider
        }
        for sub in view.subviews {
            if let found = findSlider(in: sub) {
                return found
            }
        }
        return nil
    }

    private func ensureHiddenVolumeView() {
        guard let rootView = activeRootView() else { return }
        if let vv = hiddenVolumeView {
            if vv.superview == nil {
                rootView.addSubview(vv)
                vv.layoutIfNeeded()
            }
        } else {
            let vv = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 100, height: 40))
            vv.showsVolumeSlider = true
            vv.showsRouteButton = false
            vv.isHidden = false
            vv.alpha = 0.01
            vv.isUserInteractionEnabled = false
            rootView.addSubview(vv)
            vv.layoutIfNeeded()
            hiddenVolumeView = vv
        }
        if hiddenVolumeSlider == nil, let vv = hiddenVolumeView {
            hiddenVolumeSlider = findSlider(in: vv)
        }
    }

    private func removeHiddenVolumeView() {
        hiddenVolumeView?.removeFromSuperview()
        hiddenVolumeView = nil
        hiddenVolumeSlider = nil
    }

    private func getResidentMemoryMB() -> Double {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4
        let kerr: kern_return_t = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        if kerr == KERN_SUCCESS {
            return Double(info.resident_size) / (1024.0 * 1024.0)
        }
        return 0.0
    }

    private func getThermalStateString() -> String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "nominal"
        case .fair: return "fair"
        case .serious: return "serious"
        case .critical: return "critical"
        @unknown default: return "unknown"
        }
    }

    private func getBatteryStateString() -> String {
        UIDevice.current.isBatteryMonitoringEnabled = true
        switch UIDevice.current.batteryState {
        case .charging: return "charging"
        case .full: return "full"
        case .unplugged: return "unplugged"
        default: return "unknown"
        }
    }

    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        NativeCrashLogger.install()
        FlutterViewController.enableKinoHomeIndicatorControl()
        UIDevice.current.isBatteryMonitoringEnabled = true

        pathMonitor.pathUpdateHandler = { path in
            if path.usesInterfaceType(.wifi) {
                NetworkStateStore.shared.currentType = "wifi"
            } else if path.usesInterfaceType(.cellular) {
                NetworkStateStore.shared.currentType = "cellular"
            } else if path.usesInterfaceType(.wiredEthernet) {
                NetworkStateStore.shared.currentType = "wired"
            } else if path.status == .satisfied {
                NetworkStateStore.shared.currentType = "other"
            } else {
                NetworkStateStore.shared.currentType = "none"
            }
        }
        pathMonitor.start(queue: DispatchQueue.global(qos: .background))

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(
                .playback,
                mode: .moviePlayback,
                options: [.allowAirPlay, .allowBluetooth]
            )
            try session.setActive(true)
        } catch {
            print("AVAudioSession error: \(error)")
        }

        GeneratedPluginRegistrant.register(with: self)

        if let registrar = registrar(forPlugin: "KinoPlusKSPlayerPlugin") {
            let messenger = registrar.messenger()
            let factory = KSPlayerPlatformViewFactory(messenger: messenger)
            registrar.register(factory, withId: "cz.kinoplus/ksplayer_view")

            let mediaChannel = FlutterMethodChannel(
                name: "cz.kinoplus/ios_media",
                binaryMessenger: messenger
            )
            mediaChannel.setMethodCallHandler { [weak self] call, result in
                DispatchQueue.main.async {
                    guard let self else {
                        result(false)
                        return
                    }
                    let args = call.arguments as? [String: Any]
                    switch call.method {
                    case "showAirPlayPicker":
                        guard let rootView = self.activeRootView() else {
                            result(false)
                            return
                        }
                        if self.airPlayPicker == nil {
                            let picker = AVRoutePickerView(
                                frame: CGRect(x: -100, y: -100, width: 1, height: 1)
                            )
                            picker.isHidden = true
                            picker.prioritizesVideoDevices = true
                            rootView.addSubview(picker)
                            self.airPlayPicker = picker
                        }
                        var triggered = false
                        if let picker = self.airPlayPicker {
                            for subview in picker.subviews {
                                if let btn = subview as? UIButton {
                                    btn.sendActions(for: .touchUpInside)
                                    triggered = true
                                    break
                                }
                            }
                        }
                        result(triggered)

                    case "attachVolumeOverlay":
                        self.ensureHiddenVolumeView()
                        result(true)

                    case "detachVolumeOverlay":
                        self.removeHiddenVolumeView()
                        result(true)

                    case "getSystemVolume":
                        self.ensureHiddenVolumeView()
                        result(Double(AVAudioSession.sharedInstance().outputVolume))

                    case "setSystemVolume":
                        self.ensureHiddenVolumeView()
                        let rawVol = (args?["volume"] as? NSNumber)?.floatValue ?? 0.5
                        let clamped = max(0.0, min(1.0, rawVol.isFinite ? rawVol : 0.5))
                        if let slider = self.hiddenVolumeSlider ?? (self.hiddenVolumeView.flatMap { self.findSlider(in: $0) }) {
                            self.hiddenVolumeSlider = slider
                            slider.setValue(clamped, animated: false)
                            slider.sendActions(for: .valueChanged)
                            result(true)
                        } else {
                            result(false)
                        }

                    case "getSystemBrightness":
                        result(Double(UIScreen.main.brightness))

                    case "setSystemBrightness":
                        let rawB = (args?["brightness"] as? NSNumber)?.doubleValue ?? 0.5
                        let safeB = rawB.isFinite ? rawB : 0.5
                        UIScreen.main.brightness = CGFloat(max(0.0, min(1.0, safeB)))
                        result(true)

                    case "setHomeIndicatorHidden":
                        let hidden = (args?["hidden"] as? Bool) ?? false
                        HomeIndicatorController.shared.isHidden = hidden
                        NotificationCenter.default.post(
                            name: NSNotification.Name(hidden ? "FlutterViewControllerHideHomeIndicator" : "FlutterViewControllerShowHomeIndicator"),
                            object: nil
                        )
                        self.activeRootViewController()?.setNeedsUpdateOfHomeIndicatorAutoHidden()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                            self?.activeRootViewController()?.setNeedsUpdateOfHomeIndicatorAutoHidden()
                        }
                        result(true)

                    case "setTelemetryEnabled":
                        let enabled = (args?["enabled"] as? Bool) ?? false
                        UIDevice.current.isBatteryMonitoringEnabled = enabled
                        result(true)

                    case "getNetworkType":
                        result(NetworkStateStore.shared.currentType)

                    case "getDeviceTelemetry":
                        UIDevice.current.isBatteryMonitoringEnabled = true
                        let session = AVAudioSession.sharedInstance()
                        let routeDesc = session.currentRoute.outputs.first?.portName ?? "Unknown"
                        let telemetry: [String: Any] = [
                            "batteryLevel": Double(UIDevice.current.batteryLevel),
                            "batteryState": self.getBatteryStateString(),
                            "lowPowerMode": ProcessInfo.processInfo.isLowPowerModeEnabled,
                            "thermalState": self.getThermalStateString(),
                            "ramMb": self.getResidentMemoryMB(),
                            "networkType": NetworkStateStore.shared.currentType,
                            "brightness": Double(UIScreen.main.brightness),
                            "audioRoute": routeDesc,
                        ]
                        result(telemetry)

                    case "shareFile":
                        guard let path = args?["path"] as? String,
                              !path.isEmpty,
                              FileManager.default.fileExists(atPath: path),
                              let rootVC = self.activeRootViewController()
                        else {
                            result(false)
                            return
                        }
                        let fileURL = URL(fileURLWithPath: path)
                        let activityVC = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
                        if let popover = activityVC.popoverPresentationController {
                            popover.sourceView = rootVC.view
                            popover.sourceRect = CGRect(x: rootVC.view.bounds.midX, y: rootVC.view.bounds.midY, width: 0, height: 0)
                            popover.permittedArrowDirections = []
                        }
                        rootVC.present(activityVC, animated: true) {
                            result(true)
                        }

                    default:
                        result(FlutterMethodNotImplemented)
                    }
                }
            }

            let pipChannel = FlutterMethodChannel(
                name: "cz.kinoplus/native_pip",
                binaryMessenger: messenger
            )
            pipChannel.setMethodCallHandler { call, result in
                DispatchQueue.main.async {
                    if let activeView = KSPlayerViewRegistry.shared.activeView {
                        activeView.handlePipCall(call, result: result)
                    } else if call.method == "isSupported" {
                        if #available(iOS 15.0, *) {
                            result(AVPictureInPictureController.isPictureInPictureSupported())
                        } else {
                            result(false)
                        }
                    } else {
                        result(false)
                    }
                }
            }
        }

        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }
}