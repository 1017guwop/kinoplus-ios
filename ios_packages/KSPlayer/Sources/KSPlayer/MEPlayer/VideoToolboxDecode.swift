//
//  VideoToolboxDecode.swift
//  KSPlayer
//
//  Created by kintan on 2018/3/10.
//

import FFmpegKit
import Libavformat
#if canImport(VideoToolbox)
import VideoToolbox

private let dolbyVisionHEVCCodecType: CMVideoCodecType = 0x64766831 // 'dvh1'

class VideoToolboxDecode: DecodeProtocol {
    private var session: DecompressionSession {
        didSet {
            VTDecompressionSessionInvalidate(oldValue.decompressionSession)
        }
    }

    private let options: KSOptions
    private var startTime = Int64(0)
    private var lastPosition = Int64(0)
    private var needReconfig = false
    private var consecutiveKeyframeFailures = 0

    init(options: KSOptions, session: DecompressionSession) {
        self.options = options
        self.session = session
    }

    func decodeFrame(from packet: Packet, completionHandler: @escaping (Result<MEFrame, Error>) -> Void) {
        if needReconfig {
            if let newSession = DecompressionSession(assetTrack: session.assetTrack, options: options) {
                session = newSession
                doFlushCodec()
                needReconfig = false
            } else {
                consecutiveKeyframeFailures += 1
                if consecutiveKeyframeFailures >= 3 {
                    needReconfig = false
                    completionHandler(.failure(NSError(errorCode: .codecVideoReceiveFrame, avErrorCode: kVTInvalidSessionErr)))
                }
                return
            }
        }
        guard let corePacket = packet.corePacket?.pointee, let data = corePacket.data, corePacket.size > 0 else {
            return
        }
        do {
            guard let sampleBuffer = try session.formatDescription.getSampleBuffer(
                isConvertNALSize: session.assetTrack.isConvertNALSize,
                nalLengthSize: session.assetTrack.nalLengthSize,
                stripDoviEL: session.assetTrack.isConvertDoviProfile7To8,
                data: data,
                size: Int(corePacket.size)
            ) else {
                return
            }
            let flags: VTDecodeFrameFlags = [
                ._EnableAsynchronousDecompression,
            ]
            var flagOut = VTDecodeInfoFlags.frameDropped
            let timestamp = packet.timestamp
            let packetFlags = corePacket.flags
            let duration = corePacket.duration
            let size = corePacket.size
            let status = VTDecompressionSessionDecodeFrame(session.decompressionSession, sampleBuffer: sampleBuffer, flags: flags, infoFlagsOut: &flagOut) { [weak self] status, infoFlags, imageBuffer, _, _ in
                _ = packet
                guard let self, !infoFlags.contains(.frameDropped) else {
                    return
                }
                guard status == noErr else {
                    if status == kVTInvalidSessionErr || status == kVTVideoDecoderMalfunctionErr || status == kVTVideoDecoderBadDataErr {
                        if packet.isKeyFrame {
                            self.consecutiveKeyframeFailures += 1
                            if self.consecutiveKeyframeFailures >= 2 {
                                completionHandler(.failure(NSError(errorCode: .codecVideoReceiveFrame, avErrorCode: status)))
                            } else {
                                self.needReconfig = true
                            }
                        } else {
                            self.needReconfig = true
                        }
                    }
                    return
                }
                self.consecutiveKeyframeFailures = 0
                let frame = VideoVTBFrame(fps: self.session.assetTrack.nominalFrameRate, isDovi: self.session.assetTrack.dovi != nil)
                frame.corePixelBuffer = imageBuffer
                frame.timebase = self.session.assetTrack.timebase
                // Ochrana proti Int64 arithmetic overflow při AV_NOPTS_VALUE (Int64.min)
                let safeTimestamp = timestamp == Int64.min ? self.lastPosition : timestamp
                if packet.isKeyFrame, packetFlags & AV_PKT_FLAG_DISCARD != 0, self.lastPosition > 0 {
                    let (diff, overflow) = self.lastPosition.subtractingReportingOverflow(safeTimestamp)
                    if !overflow {
                        self.startTime = diff
                    }
                }
                self.lastPosition = max(self.lastPosition, safeTimestamp)
                frame.position = packet.position
                let (adjustedTs, tsOverflow) = self.startTime.addingReportingOverflow(safeTimestamp)
                frame.timestamp = tsOverflow ? safeTimestamp : adjustedTs
                frame.duration = duration > 0 ? duration : 0
                frame.size = size
                let (nextLast, nextOverflow) = self.lastPosition.addingReportingOverflow(frame.duration)
                if !nextOverflow {
                    self.lastPosition = nextLast
                }
                completionHandler(.success(frame))
            }
            if status == noErr {
                if !flags.contains(._EnableAsynchronousDecompression) {
                    VTDecompressionSessionWaitForAsynchronousFrames(session.decompressionSession)
                }
            } else if status == kVTInvalidSessionErr || status == kVTVideoDecoderMalfunctionErr || status == kVTVideoDecoderBadDataErr {
                if packet.isKeyFrame {
                    consecutiveKeyframeFailures += 1
                    if consecutiveKeyframeFailures >= 2 {
                        throw NSError(errorCode: .codecVideoReceiveFrame, avErrorCode: status)
                    } else {
                        needReconfig = true
                    }
                } else {
                    needReconfig = true
                }
            }
        } catch {
            completionHandler(.failure(error))
        }
    }

    func doFlushCodec() {
        lastPosition = 0
        startTime = 0
    }

    func shutdown() {
        VTDecompressionSessionInvalidate(session.decompressionSession)
    }

    func decode() {
        lastPosition = 0
        startTime = 0
    }
}

class DecompressionSession {
    fileprivate let formatDescription: CMFormatDescription
    fileprivate let decompressionSession: VTDecompressionSession
    fileprivate var assetTrack: FFmpegAssetTrack

    init?(assetTrack: FFmpegAssetTrack, options: KSOptions) {
        self.assetTrack = assetTrack
        guard let pixelFormatType = assetTrack.pixelFormatType, let initialFormatDescription = assetTrack.formatDescription else {
            return nil
        }
        #if os(macOS)
        VTRegisterProfessionalVideoWorkflowVideoDecoders()
        if #available(macOS 11.0, *) {
            VTRegisterSupplementalVideoDecoderIfAvailable(initialFormatDescription.mediaSubType.rawValue)
        }
        #endif

        let attributes: NSMutableDictionary = [
            kCVPixelBufferPixelFormatTypeKey: pixelFormatType,
            kCVPixelBufferMetalCompatibilityKey: true,
            kCVPixelBufferWidthKey: assetTrack.codecpar.width,
            kCVPixelBufferHeightKey: assetTrack.codecpar.height,
            kCVPixelBufferIOSurfacePropertiesKey: NSDictionary(),
        ]

        var activeFormatDescription = initialFormatDescription
        var session: VTDecompressionSession?
        var status = VTDecompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            formatDescription: activeFormatDescription,
            decoderSpecification: CMFormatDescriptionGetExtensions(activeFormatDescription),
            imageBufferAttributes: attributes,
            outputCallback: nil,
            decompressionSessionOut: &session
        )

        if status != noErr,
           activeFormatDescription.mediaSubType.rawValue == dolbyVisionHEVCCodecType,
           assetTrack.dovi?.dv_profile != 5,
           let fallbackDesc = Self.makeHEVCFallbackDescription(from: initialFormatDescription, track: assetTrack)
        {
            status = VTDecompressionSessionCreate(
                allocator: kCFAllocatorDefault,
                formatDescription: fallbackDesc,
                decoderSpecification: CMFormatDescriptionGetExtensions(fallbackDesc),
                imageBufferAttributes: attributes,
                outputCallback: nil,
                decompressionSessionOut: &session
            )
            if status == noErr {
                activeFormatDescription = fallbackDesc
            }
        }

        guard status == noErr, let decompressionSession = session else {
            return nil
        }
        self.formatDescription = activeFormatDescription
        if #available(iOS 14.0, tvOS 14.0, macOS 11.0, *) {
            VTSessionSetProperty(
                decompressionSession,
                key: kVTDecompressionPropertyKey_PropagatePerFrameHDRDisplayMetadata,
                value: kCFBooleanTrue
            )
        }
        if let destinationDynamicRange = options.availableDynamicRange(nil) {
            let pixelTransferProperties = [
                kVTPixelTransferPropertyKey_DestinationColorPrimaries: destinationDynamicRange.colorPrimaries,
                kVTPixelTransferPropertyKey_DestinationTransferFunction: destinationDynamicRange.transferFunction,
                kVTPixelTransferPropertyKey_DestinationYCbCrMatrix: destinationDynamicRange.yCbCrMatrix,
            ]
            VTSessionSetProperty(
                decompressionSession,
                key: kVTDecompressionPropertyKey_PixelTransferProperties,
                value: pixelTransferProperties as CFDictionary
            )
        } else if let dovi = assetTrack.dovi {
            let isHLG = dovi.dv_profile == 8 && assetTrack.codecpar.color_trc == AVCOL_TRC_ARIB_STD_B67
            let pixelTransferProperties: [CFString: CFString] = [
                kVTPixelTransferPropertyKey_DestinationColorPrimaries: kCVImageBufferColorPrimaries_ITU_R_2020,
                kVTPixelTransferPropertyKey_DestinationTransferFunction: isHLG ? kCVImageBufferTransferFunction_ITU_R_2100_HLG : kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ,
                kVTPixelTransferPropertyKey_DestinationYCbCrMatrix: kCVImageBufferYCbCrMatrix_ITU_R_2020,
            ]
            VTSessionSetProperty(
                decompressionSession,
                key: kVTDecompressionPropertyKey_PixelTransferProperties,
                value: pixelTransferProperties as CFDictionary
            )
        }
        self.decompressionSession = decompressionSession
    }

    private static func makeHEVCFallbackDescription(from source: CMFormatDescription, track: FFmpegAssetTrack) -> CMFormatDescription? {
        guard let extDict = CMFormatDescriptionGetExtensions(source) as? [CFString: Any] else {
            return nil
        }
        let mutableExt = NSMutableDictionary(dictionary: extDict)
        if let atoms = extDict[kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms] as? [String: Any],
           let hvcc = atoms["hvcC"]
        {
            mutableExt[kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms] = ["hvcC": hvcc]
        }
        var outDesc: CMFormatDescription?
        let status = CMVideoFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            codecType: kCMVideoCodecType_HEVC,
            width: track.codecpar.width,
            height: track.codecpar.height,
            extensions: mutableExt,
            formatDescriptionOut: &outDesc
        )
        return status == noErr ? outDesc : nil
    }
}
#endif

extension CMFormatDescription {
    fileprivate func getSampleBuffer(
        isConvertNALSize: Bool,
        nalLengthSize: Int,
        stripDoviEL: Bool,
        data: UnsafeMutablePointer<UInt8>,
        size: Int
    ) throws -> CMSampleBuffer? {
        if stripDoviEL || isConvertNALSize {
            let inputLenSize = isConvertNALSize ? 3 : max(1, min(4, nalLengthSize))
            var outputData = Data()
            outputData.reserveCapacity(size)
            var offset = 0
            while offset + inputLenSize <= size {
                var nalSize = 0
                for i in 0 ..< inputLenSize {
                    nalSize = (nalSize << 8) | Int(data[offset + i])
                }
                offset += inputLenSize
                if nalSize <= 0 || offset + nalSize > size {
                    break
                }
                if stripDoviEL, nalSize >= 2 {
                    let b0 = data[offset]
                    let b1 = data[offset + 1]
                    let nalType = (b0 >> 1) & 0x3F
                    let nuhLayerId = ((b0 & 0x01) << 5) | ((b1 >> 3) & 0x1F)
                    if nalType == 63 || (nalType != 62 && nuhLayerId > 0) {
                        offset += nalSize
                        continue
                    }
                }
                var beSize = UInt32(nalSize).bigEndian
                withUnsafeBytes(of: &beSize) { outputData.append(contentsOf: $0) }
                outputData.append(data.advanced(by: offset), count: nalSize)
                offset += nalSize
            }
            if outputData.isEmpty {
                return nil
            }
            return try createOwnedSampleBuffer(from: outputData)
        } else {
            return try createSampleBuffer(data: data, size: size)
        }
    }

    private func createOwnedSampleBuffer(from payload: Data) throws -> CMSampleBuffer {
        let size = payload.count
        var blockBuffer: CMBlockBuffer?
        var status = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: size,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: size,
            flags: kCMBlockBufferAssureMemoryNowFlag,
            blockBufferOut: &blockBuffer
        )
        if status == noErr, let blockBuffer {
            status = payload.withUnsafeBytes { rawBuffer in
                guard let baseAddress = rawBuffer.baseAddress else {
                    return kCMBlockBufferBadLengthParameterErr
                }
                return CMBlockBufferReplaceDataBytes(
                    with: baseAddress,
                    blockBuffer: blockBuffer,
                    offsetIntoDestination: 0,
                    dataLength: size
                )
            }
            if status == noErr {
                var sampleBuffer: CMSampleBuffer?
                status = CMSampleBufferCreate(
                    allocator: kCFAllocatorDefault,
                    dataBuffer: blockBuffer,
                    dataReady: true,
                    makeDataReadyCallback: nil,
                    refcon: nil,
                    formatDescription: self,
                    sampleCount: 1,
                    sampleTimingEntryCount: 0,
                    sampleTimingArray: nil,
                    sampleSizeEntryCount: 0,
                    sampleSizeArray: nil,
                    sampleBufferOut: &sampleBuffer
                )
                if let sampleBuffer {
                    return sampleBuffer
                }
            }
        }
        throw NSError(errorCode: .codecVideoReceiveFrame, avErrorCode: status)
    }

    private func createSampleBuffer(data: UnsafeMutablePointer<UInt8>?, size: Int) throws -> CMSampleBuffer {
        var blockBuffer: CMBlockBuffer?
        var sampleBuffer: CMSampleBuffer?
        var status = CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: data, blockLength: size, blockAllocator: kCFAllocatorNull, customBlockSource: nil, offsetToData: 0, dataLength: size, flags: 0, blockBufferOut: &blockBuffer)
        if status == noErr {
            status = CMSampleBufferCreate(allocator: kCFAllocatorDefault, dataBuffer: blockBuffer, dataReady: true, makeDataReadyCallback: nil, refcon: nil, formatDescription: self, sampleCount: 1, sampleTimingEntryCount: 0, sampleTimingArray: nil, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sampleBuffer)
            if let sampleBuffer {
                return sampleBuffer
            }
        }
        throw NSError(errorCode: .codecVideoReceiveFrame, avErrorCode: status)
    }
}

extension CMVideoCodecType {
    var avc: String {
        switch self {
        case kCMVideoCodecType_MPEG4Video:
            return "esds"
        case kCMVideoCodecType_H264:
            return "avcC"
        case kCMVideoCodecType_HEVC, dolbyVisionHEVCCodecType:
            return "hvcC"
        case kCMVideoCodecType_VP9:
            return "vpcC"
        default:
            return "avcC"
        }
    }
}