//
//  MetalPlayView.swift
//  KSPlayer
//
//  Created by kintan on 2018/3/11.
//

import AVFoundation
import Combine
import CoreImage
import CoreMedia
import CoreText
import CoreVideo
#if canImport(MetalKit)
import MetalKit
#endif

public protocol DisplayLayerDelegate: NSObjectProtocol {
    func change(displayLayer: AVSampleBufferDisplayLayer)
}

public protocol VideoOutput: FrameOutput {
    var displayLayerDelegate: DisplayLayerDelegate? { get set }
    var options: KSOptions { get set }
    var displayLayer: AVSampleBufferDisplayLayer { get }
    var pixelBuffer: PixelBufferProtocol? { get }
    init(options: KSOptions)
    func invalidate()
    func readNextFrame()
}

public final class MetalPlayView: UIView, VideoOutput {
    public var displayLayer: AVSampleBufferDisplayLayer {
        displayView.displayLayer
    }

    /// Poskytovatel textu titulků pro nativní iOS Picture-in-Picture (vrací aktuální text pro daný čas).
    public var pipSubtitleProvider: ((CMTime) -> String?)?
    /// Aktivuje vypalování titulků přímo do snímků AVSampleBufferDisplayLayer během aktivního PiP.
    public var isPipSubtitleEnabled: Bool = false

    /// Ověří, zda má `AVSampleBufferDisplayLayer` platný `CMVideoFormatDescription` a je připraven pro PiP bez černé obrazovky.
    public var isReadyForPictureInPicture: Bool {
        guard !displayView.isHidden,
              formatDescription != nil,
              displayLayer.status == .rendering,
              displayLayer.isReadyForMoreMediaData else {
            return false
        }
        return true
    }

    /// Před startem PiP případně vyčistí chybný stav vrstvy a pokusí se znovu vložit poslední platný `CVPixelBuffer`.
    public func prepareForPictureInPictureIfNeeded() {
        if #available(macOS 11.0, iOS 14, tvOS 14, *) {
            if displayLayer.requiresFlushToResumeDecoding || displayLayer.status == .failed {
                displayLayer.flush()
            }
        } else if displayLayer.status == .failed {
            displayLayer.flush()
        }
        if !isReadyForPictureInPicture,
           let current = pixelBuffer?.cvPixelBuffer,
           let formatDescription,
           !displayView.isHidden
        {
            displayView.enqueue(imageBuffer: current, formatDescription: formatDescription, time: displayLayer.timebase.time)
        }
    }

    private var isDovi: Bool = false
    private var formatDescription: CMFormatDescription? {
        didSet {
            options.updateVideo(refreshRate: fps, isDovi: isDovi, formatDescription: formatDescription)
        }
    }

    private var fps = Float(60) {
        didSet {
            if fps != oldValue {
                updateDisplayLinkRate()
                options.updateVideo(refreshRate: fps, isDovi: isDovi, formatDescription: formatDescription)
                if backgroundTimer != nil {
                    restartBackgroundTimer()
                }
            }
        }
    }

    public private(set) var pixelBuffer: PixelBufferProtocol?
    private var displayLink: CADisplayLink!
    private var backgroundTimer: DispatchSourceTimer?
    private var isPlayingState = false
    private var isInBackground = false
    private let subtitleCompositor = PipSubtitleCompositor()

    public var options: KSOptions
    public weak var renderSource: OutputRenderSourceDelegate?
    var displayView = AVSampleBufferDisplayView() {
        didSet {
            displayLayerDelegate?.change(displayLayer: displayView.displayLayer)
        }
    }

    private let metalView = MetalView()
    public weak var displayLayerDelegate: DisplayLayerDelegate?

    public init(options: KSOptions) {
        self.options = options
        super.init(frame: .zero)
        addSubview(displayView)
        addSubview(metalView)
        metalView.isHidden = true
        displayLink = CADisplayLink(target: self, selector: #selector(renderFrame))
        updateDisplayLinkRate()
        displayLink.add(to: .main, forMode: .common)
        #if canImport(UIKit)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWillEnterForeground),
            name: UIApplication.willEnterForegroundNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWillEnterForeground),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )
        #endif
        pause()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        stopBackgroundTimer()
    }

    private func updateDisplayLinkRate() {
        let targetRate = min(max(ceil(fps * 2.0), 48.0), 60.0)
        if KSOptions.preferredFrame {
            if #available(iOS 15.0, tvOS 15.0, macOS 14.0, *) {
                displayLink.preferredFrameRateRange = CAFrameRateRange(
                    minimum: targetRate,
                    maximum: max(targetRate, 60.0),
                    __preferred: targetRate
                )
            } else {
                displayLink.preferredFramesPerSecond = Int(targetRate)
            }
        }
    }

    public func play() {
        isPlayingState = true
        displayLink.isPaused = false
        displayView.setTimebaseRate(1.0)
        if isInBackground {
            restartBackgroundTimer()
        }
    }

    public func pause() {
        isPlayingState = false
        displayLink.isPaused = true
        displayView.setTimebaseRate(0.0)
        stopBackgroundTimer()
    }

    @available(*, unavailable)
    required init(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override public func didAddSubview(_ subview: UIView) {
        super.didAddSubview(subview)
        subview.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            subview.leftAnchor.constraint(equalTo: leftAnchor),
            subview.topAnchor.constraint(equalTo: topAnchor),
            subview.bottomAnchor.constraint(equalTo: bottomAnchor),
            subview.rightAnchor.constraint(equalTo: rightAnchor),
        ])
    }

    override public var contentMode: UIViewContentMode {
        didSet {
            metalView.contentMode = contentMode
            switch contentMode {
            case .scaleToFill:
                displayView.displayLayer.videoGravity = .resize
            case .scaleAspectFit, .center:
                displayView.displayLayer.videoGravity = .resizeAspect
            case .scaleAspectFill:
                displayView.displayLayer.videoGravity = .resizeAspectFill
            default:
                break
            }
        }
    }

    #if canImport(UIKit)
    override public func touchesMoved(_ touches: Set<UITouch>, with: UIEvent?) {
        if options.display == .plane {
            super.touchesMoved(touches, with: with)
        } else {
            options.display.touchesMoved(touch: touches.first!)
        }
    }
    #else
    override public func touchesMoved(with event: NSEvent) {
        if options.display == .plane {
            super.touchesMoved(with: event)
        } else {
            options.display.touchesMoved(touch: event.allTouches().first!)
        }
    }
    #endif

    public func flush() {
        pixelBuffer = nil
        if displayView.isHidden {
            metalView.clear()
        } else {
            displayView.displayLayer.flushAndRemoveImage()
        }
    }

    public func invalidate() {
        isPlayingState = false
        stopBackgroundTimer()
        displayLink.invalidate()
    }

    public func readNextFrame() {
        draw(force: true)
    }

    @objc private func handleDidEnterBackground() {
        isInBackground = true
        if isPlayingState {
            restartBackgroundTimer()
        }
    }

    @objc private func handleWillEnterForeground() {
        isInBackground = false
        stopBackgroundTimer()
        if #available(macOS 11.0, iOS 14, tvOS 14, *) {
            if displayLayer.requiresFlushToResumeDecoding || displayLayer.status == .failed {
                displayLayer.flush()
            }
        } else if displayLayer.status == .failed {
            displayLayer.flush()
        }
        displayView.setTimebaseRate(isPlayingState ? 1.0 : 0.0)
        displayLink.isPaused = !isPlayingState
    }

    private func restartBackgroundTimer() {
        stopBackgroundTimer()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        let pollRate = Double(min(max(fps * 2.0, 48.0), 60.0))
        let intervalNs = Int(1_000_000_000.0 / pollRate)
        timer.schedule(deadline: .now(), repeating: .nanoseconds(intervalNs), leeway: .milliseconds(1))
        timer.setEventHandler { [weak self] in
            guard let self, self.isPlayingState, self.isInBackground else { return }
            self.draw(force: false)
        }
        timer.resume()
        backgroundTimer = timer
    }

    private func stopBackgroundTimer() {
        backgroundTimer?.cancel()
        backgroundTimer = nil
    }
}

extension MetalPlayView {
    @objc private func renderFrame() {
        guard !isInBackground else { return }
        draw(force: false)
    }

    private func draw(force: Bool) {
        autoreleasepool {
            guard let frame = renderSource?.getVideoOutputRender(force: force) else {
                return
            }
            pixelBuffer = frame.corePixelBuffer
            guard let pixelBuffer else {
                return
            }
            isDovi = frame.isDovi
            fps = frame.fps
            let cmtime = frame.cmtime
            let par = pixelBuffer.size
            let sar = pixelBuffer.aspectRatio
            if var cvBuffer = pixelBuffer.cvPixelBuffer, options.isUseDisplayLayer() {
                // Zero-Copy: bez aktivního PiP jde CVPixelBuffer přímo z VideoToolbox do AVSampleBufferDisplayLayer
                if displayView.isHidden {
                    displayView.isHidden = false
                    metalView.isHidden = true
                    metalView.clear()
                }
                if let dar = options.customizeDar(sar: sar, par: par) {
                    cvBuffer.aspectRatio = CGSize(width: dar.width, height: dar.height * par.width / par.height)
                }
                if isPipSubtitleEnabled {
                    let subtitleText = pipSubtitleProvider?(cmtime) ?? ""
                    if let composited = subtitleCompositor.composite(text: subtitleText, onto: cvBuffer) {
                        cvBuffer = composited
                    }
                }
                checkFormatDescription(pixelBuffer: cvBuffer)
                set(pixelBuffer: cvBuffer, time: cmtime)
            } else {
                if !displayView.isHidden {
                    displayView.isHidden = true
                    metalView.isHidden = false
                    displayView.displayLayer.flushAndRemoveImage()
                }
                let size: CGSize
                if options.display == .plane {
                    if let dar = options.customizeDar(sar: sar, par: par) {
                        size = CGSize(width: par.width, height: par.width * dar.height / dar.width)
                    } else {
                        size = CGSize(width: par.width, height: par.height * sar.height / sar.width)
                    }
                } else {
                    size = KSOptions.sceneSize
                }
                checkFormatDescription(pixelBuffer: pixelBuffer)
                #if !os(tvOS)
                if #available(iOS 16, *) {
                    metalView.metalLayer.edrMetadata = frame.edrMetadata
                }
                #endif
                metalView.draw(pixelBuffer: pixelBuffer, display: options.display, size: size)
            }
            renderSource?.setVideo(time: cmtime, position: frame.position)
        }
    }

    private func checkFormatDescription(pixelBuffer: PixelBufferProtocol) {
        if let current = formatDescription {
            if pixelBuffer.matche(formatDescription: current) {
                return
            }
            formatDescription = pixelBuffer.formatDescription
        } else {
            formatDescription = pixelBuffer.formatDescription
        }
    }

    private func set(pixelBuffer: CVPixelBuffer, time: CMTime) {
        guard let formatDescription else { return }
        displayView.enqueue(imageBuffer: pixelBuffer, formatDescription: formatDescription, time: time)
    }
}

private final class PipSubtitleCompositor {
    private let ciContext8Bit: CIContext
    private let ciContext10Bit: CIContext
    private var pool: CVPixelBufferPool?
    private var poolWidth = 0
    private var poolHeight = 0
    private var poolPixelFormat: OSType = 0
    private var cachedKey: String = ""
    private var cachedSubtitleImage: CIImage?

    init() {
        ciContext8Bit = CIContext(mtlDevice: MetalRender.device, options: [
            .workingFormat: CIFormat.RGBA8,
            .cacheIntermediates: false,
        ])
        ciContext10Bit = CIContext(mtlDevice: MetalRender.device, options: [
            .workingFormat: CIFormat.RGBAh,
            .cacheIntermediates: false,
        ])
    }

    func composite(text: String, onto sourceBuffer: CVPixelBuffer) -> CVPixelBuffer? {
        let srcWidth = CVPixelBufferGetWidth(sourceBuffer)
        let srcHeight = CVPixelBufferGetHeight(sourceBuffer)
        guard srcWidth > 0, srcHeight > 0 else { return nil }

        let targetWidth: Int
        let targetHeight: Int
        if srcWidth > 1920 {
            let scale = 1920.0 / CGFloat(srcWidth)
            targetWidth = 1920
            targetHeight = max(2, Int((CGFloat(srcHeight) * scale).rounded()) & ~1)
        } else {
            targetWidth = srcWidth
            targetHeight = srcHeight
        }

        let srcFormat = CVPixelBufferGetPixelFormatType(sourceBuffer)
        let is10Bit: Bool
        let targetFormat: OSType
        switch srcFormat {
        case kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange,
             kCVPixelFormatType_420YpCbCr10BiPlanarFullRange:
            targetFormat = kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
            is10Bit = true
        case kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
             kCVPixelFormatType_420YpCbCr8BiPlanarFullRange:
            targetFormat = srcFormat
            is10Bit = false
        default:
            targetFormat = kCVPixelFormatType_32BGRA
            is10Bit = false
        }

        ensurePool(width: targetWidth, height: targetHeight, pixelFormat: targetFormat)
        guard let pool else { return nil }

        var outputBuffer: CVPixelBuffer?
        let status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &outputBuffer)
        guard status == kCVReturnSuccess, let dstBuffer = outputBuffer else {
            return nil
        }

        CVBufferPropagateAttachments(sourceBuffer, dstBuffer)

        var baseImage = CIImage(cvPixelBuffer: sourceBuffer)
        if targetWidth != srcWidth || targetHeight != srcHeight {
            baseImage = baseImage.transformed(
                by: CGAffineTransform(
                    scaleX: CGFloat(targetWidth) / CGFloat(srcWidth),
                    y: CGFloat(targetHeight) / CGFloat(srcHeight)
                )
            )
            CVBufferRemoveAttachment(dstBuffer, kCVImageBufferCleanApertureKey)
        }

        let outputImage: CIImage
        if !text.isEmpty, let subtitleImage = renderSubtitleCIImage(text: text, width: targetWidth, height: targetHeight) {
            outputImage = subtitleImage.composited(over: baseImage)
        } else {
            outputImage = baseImage
        }

        let targetColorSpace = sourceBuffer.colorspace
            ?? KSOptions.colorSpace(ycbcrMatrix: sourceBuffer.yCbCrMatrix, transferFunction: sourceBuffer.transferFunction)
            ?? CGColorSpace(name: is10Bit ? CGColorSpace.itur_2020 : CGColorSpace.itur_709)
            ?? CGColorSpaceCreateDeviceRGB()

        let activeContext = is10Bit ? ciContext10Bit : ciContext8Bit
        activeContext.render(
            outputImage,
            to: dstBuffer,
            bounds: CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight),
            colorSpace: targetColorSpace
        )

        if CVBufferGetAttachment(sourceBuffer, kCVImageBufferCGColorSpaceKey, nil) == nil {
            CVBufferRemoveAttachment(dstBuffer, kCVImageBufferCGColorSpaceKey)
        }
        CVBufferPropagateAttachments(sourceBuffer, dstBuffer)
        if targetWidth != srcWidth || targetHeight != srcHeight {
            CVBufferRemoveAttachment(dstBuffer, kCVImageBufferCleanApertureKey)
        }

        return dstBuffer
    }

    private func ensurePool(width: Int, height: Int, pixelFormat: OSType) {
        if pool != nil, poolWidth == width, poolHeight == height, poolPixelFormat == pixelFormat {
            return
        }
        poolWidth = width
        poolHeight = height
        poolPixelFormat = pixelFormat
        let attrs: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: pixelFormat,
            kCVPixelBufferWidthKey: width,
            kCVPixelBufferHeightKey: height,
            kCVPixelBufferMetalCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: NSDictionary(),
        ]
        var newPool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(
            kCFAllocatorDefault,
            [kCVPixelBufferPoolMinimumBufferCountKey: 6] as CFDictionary,
            attrs as CFDictionary,
            &newPool
        )
        pool = newPool
    }

    private func renderSubtitleCIImage(text: String, width: Int, height: Int) -> CIImage? {
        #if canImport(UIKit)
        let key = "\(width)x\(height)|\(text)"
        if key == cachedKey, let cachedSubtitleImage {
            return cachedSubtitleImage
        }

        let fontSize = max(22.0, CGFloat(height) * 0.045)
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment = .center
        paragraphStyle.lineBreakMode = .byWordWrapping

        let shadow = NSShadow()
        shadow.shadowColor = UIColor.black.withAlphaComponent(0.90)
        shadow.shadowOffset = CGSize(width: 0, height: 1.5)
        shadow.shadowBlurRadius = max(3.0, fontSize * 0.10)

        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: fontSize, weight: .bold),
            .foregroundColor: UIColor.white,
            .paragraphStyle: paragraphStyle,
            .shadow: shadow,
        ]
        let attrStr = NSAttributedString(string: text, attributes: attributes)
        let maxTextWidth = CGFloat(width) * 0.88
        let bounding = attrStr.boundingRect(
            with: CGSize(width: maxTextWidth, height: CGFloat(height) * 0.4),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil
        )
        let padX = fontSize * 0.55
        let padY = fontSize * 0.30
        let boxWidth = ceil(bounding.width + padX * 2)
        let boxHeight = ceil(bounding.height + padY * 2 + 4)
        let bottomMargin = CGFloat(height) * 0.06
        let originX = (CGFloat(width) - boxWidth) * 0.5
        let boxSize = CGSize(width: boxWidth, height: boxHeight)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        if #available(iOS 12.0, *) {
            format.preferredRange = .standard
        }
        let renderer = UIGraphicsImageRenderer(size: boxSize, format: format)
        let uiImage = renderer.image { _ in
            let bgRect = CGRect(origin: .zero, size: boxSize)
            UIColor.black.withAlphaComponent(0.62).setFill()
            UIBezierPath(roundedRect: bgRect, cornerRadius: fontSize * 0.28).fill()
            let textRect = CGRect(
                x: padX,
                y: padY,
                width: ceil(bounding.width),
                height: ceil(bounding.height) + 4
            )
            attrStr.draw(in: textRect)
        }
        guard let cgImage = uiImage.cgImage else { return nil }
        let ciImage = CIImage(cgImage: cgImage).transformed(
            by: CGAffineTransform(translationX: originX, y: bottomMargin)
        )
        cachedKey = key
        cachedSubtitleImage = ciImage
        return ciImage
        #else
        return nil
        #endif
    }
}

class MetalView: UIView {
    private let render = MetalRender()
    #if canImport(UIKit)
    override public class var layerClass: AnyClass { CAMetalLayer.self }
    #endif
    var metalLayer: CAMetalLayer {
        layer as! CAMetalLayer
    }

    init() {
        super.init(frame: .zero)
        #if !canImport(UIKit)
        layer = CAMetalLayer()
        #endif
        metalLayer.device = MetalRender.device
        metalLayer.framebufferOnly = true
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func clear() {
        if let drawable = metalLayer.nextDrawable() {
            render.clear(drawable: drawable)
        }
    }

    func draw(pixelBuffer: PixelBufferProtocol, display: DisplayEnum, size: CGSize) {
        metalLayer.drawableSize = size
        metalLayer.pixelFormat = KSOptions.colorPixelFormat(bitDepth: pixelBuffer.bitDepth)
        let colorspace = pixelBuffer.colorspace
        if colorspace != nil, metalLayer.colorspace != colorspace {
            metalLayer.colorspace = colorspace
            KSLog("[video] CAMetalLayer colorspace \(String(describing: colorspace))")
            #if !os(tvOS)
            if #available(iOS 16.0, *) {
                if let name = colorspace?.name, name != CGColorSpace.sRGB {
                    #if os(macOS)
                    metalLayer.wantsExtendedDynamicRangeContent = window?.screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1.0 > 1.0
                    #else
                    metalLayer.wantsExtendedDynamicRangeContent = true
                    #endif
                } else {
                    metalLayer.wantsExtendedDynamicRangeContent = false
                }
                KSLog("[video] CAMetalLayer wantsExtendedDynamicRangeContent \(metalLayer.wantsExtendedDynamicRangeContent)")
            }
            #endif
        }
        guard let drawable = metalLayer.nextDrawable() else {
            KSLog("[video] CAMetalLayer not readyForMoreMediaData")
            return
        }
        render.draw(pixelBuffer: pixelBuffer, display: display, drawable: drawable)
    }
}

class AVSampleBufferDisplayView: UIView {
    #if canImport(UIKit)
    override public class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
    #endif
    var displayLayer: AVSampleBufferDisplayLayer {
        layer as! AVSampleBufferDisplayLayer
    }

    private var controlTimebase: CMTimebase?

    override init(frame: CGRect) {
        super.init(frame: frame)
        #if !canImport(UIKit)
        layer = AVSampleBufferDisplayLayer()
        #endif
        var timebase: CMTimebase?
        CMTimebaseCreateWithSourceClock(allocator: kCFAllocatorDefault, sourceClock: CMClockGetHostTimeClock(), timebaseOut: &timebase)
        if let timebase {
            controlTimebase = timebase
            displayLayer.controlTimebase = timebase
            CMTimebaseSetTime(timebase, time: .zero)
            CMTimebaseSetRate(timebase, rate: 1.0)
        }
    }

    func setTimebaseRate(_ rate: Double) {
        if let controlTimebase {
            CMTimebaseSetRate(controlTimebase, rate: rate)
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func enqueue(imageBuffer: CVPixelBuffer, formatDescription: CMVideoFormatDescription, time: CMTime) {
        let timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
        var sampleBuffer: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: imageBuffer, formatDescription: formatDescription, sampleTiming: [timing], sampleBufferOut: &sampleBuffer)
        if let sampleBuffer {
            if let attachmentsArray = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: true) as? [NSMutableDictionary], let dic = attachmentsArray.first {
                dic[kCMSampleAttachmentKey_DisplayImmediately] = true
            }
            // Flush vždy PŘED pokusem o enqueue, aby první snímek po návratu z pozadí nezůstal zahozený
            if #available(macOS 11.0, iOS 14, tvOS 14, *) {
                if displayLayer.requiresFlushToResumeDecoding {
                    KSLog("[video] AVSampleBufferDisplayLayer requiresFlushToResumeDecoding so flush")
                    displayLayer.flush()
                }
            }
            if displayLayer.status == .failed {
                KSLog("[video] AVSampleBufferDisplayLayer status failed so flush")
                displayLayer.flush()
            }
            if displayLayer.isReadyForMoreMediaData {
                displayLayer.enqueue(sampleBuffer)
            } else {
                KSLog("[video] AVSampleBufferDisplayLayer not readyForMoreMediaData. video time \(time), controlTime \(displayLayer.timebase.time) ")
            }
        }
    }
}

#if os(macOS)
import CoreVideo

class CADisplayLink {
    private let displayLink: CVDisplayLink
    private var runloop: RunLoop?
    private var mode = RunLoop.Mode.default
    public var preferredFramesPerSecond = 60
    @available(macOS 12.0, *)
    public var preferredFrameRateRange: CAFrameRateRange {
        get {
            CAFrameRateRange()
        }
        set {}
    }

    public var timestamp: TimeInterval {
        var timeStamp = CVTimeStamp()
        if CVDisplayLinkGetCurrentTime(displayLink, &timeStamp) == kCVReturnSuccess, (timeStamp.flags & CVTimeStampFlags.hostTimeValid.rawValue) != 0 {
            return TimeInterval(timeStamp.hostTime / NSEC_PER_SEC)
        }
        return 0
    }

    public var duration: TimeInterval {
        CVDisplayLinkGetActualOutputVideoRefreshPeriod(displayLink)
    }

    public var targetTimestamp: TimeInterval {
        duration + timestamp
    }

    public var isPaused: Bool {
        get {
            !CVDisplayLinkIsRunning(displayLink)
        }
        set {
            if newValue {
                CVDisplayLinkStop(displayLink)
            } else {
                CVDisplayLinkStart(displayLink)
            }
        }
    }

    public init(target: NSObject, selector: Selector) {
        var displayLink: CVDisplayLink?
        CVDisplayLinkCreateWithActiveCGDisplays(&displayLink)
        self.displayLink = displayLink!
        CVDisplayLinkSetOutputHandler(self.displayLink) { [weak self] _, _, _, _, _ in
            guard let self else { return kCVReturnSuccess }
            self.runloop?.perform(selector, target: target, argument: self, order: 0, modes: [self.mode])
            return kCVReturnSuccess
        }
        CVDisplayLinkStart(self.displayLink)
    }

    public init(block: @escaping (() -> Void)) {
        var displayLink: CVDisplayLink?
        CVDisplayLinkCreateWithActiveCGDisplays(&displayLink)
        self.displayLink = displayLink!
        CVDisplayLinkSetOutputHandler(self.displayLink) { _, _, _, _, _ in
            block()
            return kCVReturnSuccess
        }
        CVDisplayLinkStart(self.displayLink)
    }

    open func add(to runloop: RunLoop, forMode mode: RunLoop.Mode) {
        self.runloop = runloop
        self.mode = mode
    }

    public func invalidate() {
        isPaused = true
        runloop = nil
        CVDisplayLinkSetOutputHandler(displayLink) { _, _, _, _, _ in
            kCVReturnError
        }
    }
}
#endif