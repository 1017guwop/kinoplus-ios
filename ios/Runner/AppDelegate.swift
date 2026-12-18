import AVFoundation
import AVKit
import Combine
import CoreMedia
import Flutter
import KSPlayer
import UIKit

// MARK: - KSOptions konfigurace pro 4K HDR / Dolby Vision a přímý AVSampleBufferDisplayLayer

final class KinoPlusKSOptions: KSOptions {
    override init() {
        super.init()
        hardwareDecode = true
        asynchronousDecompression = true
        isLoopPlay = false
        preferredForwardBufferDuration = 5.0
        maxBufferDuration = 30.0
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
        formatContextOptions["reconnect"] = 1
        formatContextOptions["reconnect_streamed"] = 1
        formatContextOptions["reconnect_delay_max"] = 5
    }
}

// MARK: - Lehký parser externích .srt / .vtt titulků pro PiP a synchronní náhled

private struct ExternalSubtitleCue {
    let start: TimeInterval
    let end: TimeInterval
    let text: String
}

private final class SrtVttSubtitleParser {
    private var cues: [ExternalSubtitleCue] = []

    var isEmpty: Bool { cues.isEmpty }

    func clear() {
        cues.removeAll()
    }

    func load(from pathOrUri: String) {
        cues.removeAll()
        let fileURL: URL
        if pathOrUri.hasPrefix("file://"), let parsed = URL(string: pathOrUri) {
            fileURL = parsed
        } else {
            fileURL = URL(fileURLWithPath: pathOrUri)
        }
        guard let raw = try? String(contentsOf: fileURL, encoding: .utf8) else {
            return
        }
        parse(content: raw)
    }

    func text(at time: TimeInterval) -> String? {
        guard !cues.isEmpty, time >= 0 else { return nil }
        var low = 0
        var high = cues.count - 1
        var candidate = -1
        while low <= high {
            let mid = (low + high) / 2
            if cues[mid].start <= time {
                candidate = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        guard candidate >= 0 else { return nil }
        var activeTexts: [String] = []
        var idx = candidate
        // Zpětně zkontroluje případné překrývající se titulky (např. dvě dialogové řádky)
        while idx >= 0 {
            let cue = cues[idx]
            if time <= cue.end {
                activeTexts.insert(cue.text, at: 0)
            } else if time - cue.end > 12.0 {
                break
            }
            idx -= 1
        }
        return activeTexts.isEmpty ? nil : activeTexts.joined(separator: "\n")
    }

    private func parse(content: String) {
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
                  let end = parseTimestamp(timeParts[1]) else {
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
        cues = parsedCues
    }

    private func parseTimestamp(_ raw: String) -> TimeInterval? {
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

    private func cleanCueText(_ input: String) -> String {
        var text = input
            .replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\{\\\\[^}]+\\}", with: "", options: .regularExpression)
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text
    }
}

// MARK: - Registr aktivní platform view pro PiP kanál

private final class KSPlayerViewRegistry {
    static let shared = KSPlayerViewRegistry()
    weak var activeView: KSPlayerPlatformView?
    private init() {}
}

// MARK: - Nativní PlatformView obalující KSPlayerLayer bez vlastního UI

final class KSPlayerPlatformView: NSObject, FlutterPlatformView, KSPlayerLayerDelegate {
    private let containerView: UIView = {
        let v = UIView(frame: .zero)
        v.backgroundColor = .black
        v.clipsToBounds = true
        return v
    }()

    private let ksChannel: FlutterMethodChannel
    private let pipChannel: FlutterMethodChannel

    private var playerLayer: KSPlayerLayer?
    private var pipCancellable: AnyCancellable?

    private var pendingResumeSec: Int?
    private var desiredVolume: Float = 1.0
    private var desiredRate: Float = 1.0
    private var autoPipEnabled: Bool = true

    private var isPlaying = false
    private var lastPipActive = false
    private var didExplicitStopPip = false
    private var lastEmittedSubTrackCount = -1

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

        ksChannel = FlutterMethodChannel(name: "cz.kinoplus/ksplayer", binaryMessenger: messenger)
        pipChannel = FlutterMethodChannel(name: "cz.kinoplus/native_pip", binaryMessenger: messenger)
        super.init()

        containerView.frame = frame
        KSPlayerViewRegistry.shared.activeView = self

        ksChannel.setMethodCallHandler { [weak self] call, result in
            self?.handlePlayerCall(call, result: result)
        }
    }

    deinit {
        cleanupPlayer()
        if KSPlayerViewRegistry.shared.activeView === self {
            KSPlayerViewRegistry.shared.activeView = nil
        }
    }

    func view() -> UIView {
        containerView
    }

    // MARK: - Ovládání přes cz.kinoplus/ksplayer

    private func handlePlayerCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any]
        switch call.method {
        case "load":
            guard let urlStr = args?["url"] as? String, let url = URL(string: urlStr) else {
                result(FlutterError(code: "INVALID_URL", message: "Neplatná URL streamu.", details: nil))
                return
            }
            let headers = args?["headers"] as? [String: String] ?? [:]
            let resumeSec = args?["resumeSec"] as? Int
            loadMedia(url: url, headers: headers, resumeSec: resumeSec)
            result(true)

        case "play":
            playerLayer?.play()
            result(true)

        case "pause":
            playerLayer?.pause()
            result(true)

        case "playOrPause":
            if isPlaying {
                playerLayer?.pause()
            } else {
                playerLayer?.play()
            }
            result(true)

        case "stop":
            cleanupPlayer()
            result(true)

        case "seek":
            let posMs = (args?["positionMs"] as? NSNumber)?.doubleValue ?? 0.0
            let targetSec = max(0.0, posMs / 1000.0)
            let keepPlaying = isPlaying
            cachedEmbeddedParts.removeAll()
            playerLayer?.seek(time: targetSec, autoPlay: keepPlaying) { _ in }
            result(true)

        case "setRate":
            let rate = Float((args?["rate"] as? NSNumber)?.doubleValue ?? 1.0)
            desiredRate = rate
            playerLayer?.player.playbackRate = rate
            result(true)

        case "setVolume":
            let volPct = Float((args?["volume"] as? NSNumber)?.doubleValue ?? 100.0)
            desiredVolume = max(0.0, min(2.0, volPct / 100.0))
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
            let delay = (args?["delaySec"] as? NSNumber)?.doubleValue ?? 0.0
            subtitleDelaySec = delay
            activeEmbeddedSubTrack?.delay = delay
            updateAndEmitSubtitle(at: lastObservedTime)
            result(true)

        case "dispose":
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
                pip.canStartPictureInPictureAutomaticallyFromInline = autoPipEnabled
                (mePlayer.videoOutput as? MetalPlayView)?.isPipSubtitleEnabled = true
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
                didExplicitStopPip = true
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
                if #available(iOS 15.0, *),
                   let mePlayer = playerLayer?.player as? KSMEPlayer
                {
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
        pendingResumeSec = (resumeSec ?? 0) > 10 ? resumeSec : nil
        lastEmittedSubTrackCount = -1
        lastResolvedSubText = ""
        lastSentSubText = ""
        cachedEmbeddedParts.removeAll()

        let options = KinoPlusKSOptions()
        options.applyHeaders(headers)

        let layer = KSPlayerLayer(url: url, options: options, delegate: self)
        playerLayer = layer

        attachVideoView(from: layer)
        layer.player.playbackVolume = desiredVolume
        layer.player.playbackRate = desiredRate

        if #available(iOS 15.0, *) {
            if let mePlayer = layer.player as? KSMEPlayer {
                mePlayer.pipController?.canStartPictureInPictureAutomaticallyFromInline = autoPipEnabled
            }
            pipCancellable = layer.$isPipActive
                .receive(on: DispatchQueue.main)
                .sink { [weak self] active in
                    self?.handlePipActiveChanged(active)
                }
        }
    }

    private func attachVideoView(from layer: KSPlayerLayer) {
        for subview in containerView.subviews {
            subview.removeFromSuperview()
        }
        guard let videoView = layer.player.view else { return }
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
        pipCancellable?.cancel()
        pipCancellable = nil
        if let mePlayer = playerLayer?.player as? KSMEPlayer,
           let metalView = mePlayer.videoOutput as? MetalPlayView
        {
            metalView.isPipSubtitleEnabled = false
            metalView.pipSubtitleProvider = nil
        }
        playerLayer?.resetPlayer()
        playerLayer = nil
        for subview in containerView.subviews {
            subview.removeFromSuperview()
        }
        isPlaying = false
        lastPipActive = false
        activeEmbeddedSubTrack = nil
        cachedEmbeddedParts.removeAll()
    }

    private func handlePipActiveChanged(_ active: Bool) {
        if let mePlayer = playerLayer?.player as? KSMEPlayer,
           let metalView = mePlayer.videoOutput as? MetalPlayView
        {
            metalView.isPipSubtitleEnabled = active
        }
        guard active != lastPipActive else { return }
        lastPipActive = active

        if active {
            pipChannel.invokeMethod("onPipStarted", arguments: nil)
        } else if didExplicitStopPip {
            didExplicitStopPip = false
            pipChannel.invokeMethod("onPipRestoreUI", arguments: nil)
        } else if UIApplication.shared.applicationState != .background && (playerLayer?.state.isPlaying == true || isPlaying) {
            pipChannel.invokeMethod("onPipRestoreUI", arguments: nil)
        } else {
            pipChannel.invokeMethod("onPipStopped", arguments: nil)
        }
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
            externalSubParser.load(from: uri)
            updateAndEmitSubtitle(at: lastObservedTime)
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
        var stateStr = "idle"
        var buffering = false
        switch state {
        case .initialized, .preparing:
            stateStr = "preparing"
            buffering = true
        case .readyToPlay:
            stateStr = "ready"
            buffering = false
            attachVideoView(from: layer)
            layer.player.playbackVolume = desiredVolume
            layer.player.playbackRate = desiredRate
            if #available(iOS 15.0, *), let mePlayer = layer.player as? KSMEPlayer {
                mePlayer.pipController?.canStartPictureInPictureAutomaticallyFromInline = autoPipEnabled
                mePlayer.pipController?.invalidatePlaybackState()
            }
            emitTracks(from: layer)
            if let resume = pendingResumeSec {
                pendingResumeSec = nil
                layer.seek(time: TimeInterval(resume), autoPlay: true) { _ in }
            }
        case .buffering:
            stateStr = "buffering"
            buffering = true
        case .bufferFinished:
            stateStr = "playing"
            buffering = false
            isPlaying = layer.state.isPlaying
        case .paused:
            stateStr = "paused"
            buffering = false
            isPlaying = false
        case .playedToTheEnd:
            stateStr = "completed"
            buffering = false
            isPlaying = false
            ksChannel.invokeMethod("onCompleted", arguments: nil)
        case .error:
            stateStr = "error"
            buffering = false
            isPlaying = false
        }

        isPlaying = layer.state.isPlaying
        ksChannel.invokeMethod("onPlaybackState", arguments: [
            "state": stateStr,
            "isPlaying": isPlaying,
            "isBuffering": buffering,
        ])
    }

    func player(layer: KSPlayerLayer, currentTime: TimeInterval, totalTime: TimeInterval) {
        let posMs = max(0, Int((currentTime * 1000.0).rounded()))
        let durMs = max(0, Int((totalTime * 1000.0).rounded()))
        ksChannel.invokeMethod("onPosition", arguments: [
            "positionMs": posMs,
            "durationMs": durMs,
        ])

        let subTracksCount = layer.player.tracks(mediaType: .subtitle).count
        if subTracksCount != lastEmittedSubTrackCount {
            emitTracks(from: layer)
        }
        updateAndEmitSubtitle(at: currentTime)
    }

    func player(layer _: KSPlayerLayer, finish error: Error?) {
        if let error {
            ksChannel.invokeMethod("onError", arguments: ["message": error.localizedDescription])
        } else {
            ksChannel.invokeMethod("onCompleted", arguments: nil)
        }
    }

    func player(layer _: KSPlayerLayer, bufferedCount _: Int, consumeTime _: TimeInterval) {}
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
        KSPlayerPlatformView(frame: frame, viewIdentifier: viewId, messenger: messenger)
    }

    func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
        FlutterStandardMessageCodec.sharedInstance()
    }
}

// MARK: - AppDelegate

@main
@objc class AppDelegate: FlutterAppDelegate {
    private var airPlayPicker: AVRoutePickerView?

    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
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
            let factory = KSPlayerPlatformViewFactory(messenger: registrar.messenger())
            registrar.register(factory, withId: "cz.kinoplus/ksplayer_view")
        }

        if let controller = window?.rootViewController as? FlutterViewController {
            let mediaChannel = FlutterMethodChannel(
                name: "cz.kinoplus/ios_media",
                binaryMessenger: controller.binaryMessenger
            )
            mediaChannel.setMethodCallHandler { [weak self] call, result in
                if call.method == "showAirPlayPicker" {
                    DispatchQueue.main.async {
                        guard let self,
                              let rootView = self.window?.rootViewController?.view else {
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
                    }
                } else {
                    result(FlutterMethodNotImplemented)
                }
            }

            let pipChannel = FlutterMethodChannel(
                name: "cz.kinoplus/native_pip",
                binaryMessenger: controller.binaryMessenger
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