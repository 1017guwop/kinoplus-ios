//
//  Filter.swift
//  KSPlayer
//
//  Created by kintan on 2021/8/7.
//

import Foundation
import Libavfilter
import Libavutil

class MEFilter {
    private var graph: UnsafeMutablePointer<AVFilterGraph>?
    private var bufferSrcContext: UnsafeMutablePointer<AVFilterContext>?
    private var bufferSinkContext: UnsafeMutablePointer<AVFilterContext>?
    private var outputFrame: UnsafeMutablePointer<AVFrame>? = av_frame_alloc()
    private var filters: String?
    let timebase: Timebase
    private let isAudio: Bool
    private var params = AVBufferSrcParameters()
    private let nominalFrameRate: Float

    deinit {
        av_frame_free(&outputFrame)
        graph?.pointee.opaque = nil
        avfilter_graph_free(&graph)
    }

    public init(timebase: Timebase, isAudio: Bool, nominalFrameRate: Float, options: KSOptions) {
        graph = avfilter_graph_alloc()
        graph?.pointee.opaque = Unmanaged.passUnretained(options).toOpaque()
        self.timebase = timebase
        self.isAudio = isAudio
        self.nominalFrameRate = nominalFrameRate
    }

    private func resetGraph(options: KSOptions) {
        bufferSrcContext = nil
        bufferSinkContext = nil
        graph?.pointee.opaque = nil
        avfilter_graph_free(&graph)
        graph = avfilter_graph_alloc()
        graph?.pointee.opaque = Unmanaged.passUnretained(options).toOpaque()
    }

    private func setup(filters: String, options: KSOptions) -> Bool {
        resetGraph(options: options)
        var inputs = avfilter_inout_alloc()
        var outputs = avfilter_inout_alloc()
        defer {
            avfilter_inout_free(&inputs)
            avfilter_inout_free(&outputs)
        }

        var ret = avfilter_graph_parse2(graph, filters, &inputs, &outputs)
        guard ret >= 0, let graph, let inputs, let outputs else {
            resetGraph(options: options)
            return false
        }
        guard let bufferSink = avfilter_get_by_name(isAudio ? "abuffersink" : "buffersink") else {
            resetGraph(options: options)
            return false
        }
        ret = avfilter_graph_create_filter(&bufferSinkContext, bufferSink, "out", nil, nil, graph)
        guard ret >= 0, let bufferSinkContext else {
            resetGraph(options: options)
            return false
        }
        ret = avfilter_link(outputs.pointee.filter_ctx, UInt32(outputs.pointee.pad_idx), bufferSinkContext, 0)
        guard ret >= 0 else {
            resetGraph(options: options)
            return false
        }
        guard let buffer = avfilter_get_by_name(isAudio ? "abuffer" : "buffer") else {
            resetGraph(options: options)
            return false
        }
        bufferSrcContext = avfilter_graph_alloc_filter(graph, buffer, "in")
        guard let bufferSrcContext else {
            resetGraph(options: options)
            return false
        }
        av_buffersrc_parameters_set(bufferSrcContext, &params)
        ret = avfilter_init_str(bufferSrcContext, nil)
        guard ret >= 0 else {
            resetGraph(options: options)
            return false
        }
        ret = avfilter_link(bufferSrcContext, 0, inputs.pointee.filter_ctx, UInt32(inputs.pointee.pad_idx))
        guard ret >= 0 else {
            resetGraph(options: options)
            return false
        }
        if let ctx = params.hw_frames_ctx {
            let framesCtxData = UnsafeMutableRawPointer(ctx.pointee.data).bindMemory(to: AVHWFramesContext.self, capacity: 1)
            inputs.pointee.filter_ctx.pointee.hw_device_ctx = framesCtxData.pointee.device_ref
        }
        ret = avfilter_graph_config(graph, nil)
        guard ret >= 0 else {
            resetGraph(options: options)
            return false
        }
        return true
    }

    public func filter(options: KSOptions, inputFrame: UnsafeMutablePointer<AVFrame>, completionHandler: (UnsafeMutablePointer<AVFrame>) -> Void) {
        let filters: String
        if isAudio {
            let list = options.audioFilters
            filters = list.isEmpty ? "" : list.joined(separator: ",")
        } else {
            if options.autoDeInterlace, !options.videoFilters.contains("idet") {
                options.videoFilters.append("idet")
            }
            let list = options.videoFilters
            filters = list.isEmpty ? "" : list.joined(separator: ",")
        }
        guard !filters.isEmpty else {
            if self.filters != nil {
                self.filters = nil
                resetGraph(options: options)
            }
            completionHandler(inputFrame)
            return
        }

        var params = AVBufferSrcParameters()
        params.format = inputFrame.pointee.format
        params.time_base = timebase.rational
        params.width = inputFrame.pointee.width
        params.height = inputFrame.pointee.height
        params.sample_aspect_ratio = inputFrame.pointee.sample_aspect_ratio
        let safeRate = nominalFrameRate.isFinite && nominalFrameRate > 0 ? Int32(nominalFrameRate) : 24
        params.frame_rate = AVRational(num: 1, den: safeRate)
        if let ctx = inputFrame.pointee.hw_frames_ctx {
            params.hw_frames_ctx = av_buffer_ref(ctx)
        }
        params.sample_rate = inputFrame.pointee.sample_rate
        params.ch_layout = inputFrame.pointee.ch_layout

        if self.params != params || self.filters != filters || bufferSrcContext == nil || bufferSinkContext == nil {
            self.params = params
            self.filters = filters
            if !setup(filters: filters, options: options) {
                self.filters = nil
                completionHandler(inputFrame)
                return
            }
        }

        guard let bufferSrcContext, let bufferSinkContext, let outFrame = outputFrame else {
            completionHandler(inputFrame)
            return
        }

        let ret = av_buffersrc_add_frame_flags(bufferSrcContext, inputFrame, Int32(AV_BUFFERSRC_FLAG_KEEP_REF))
        if ret < 0 {
            completionHandler(inputFrame)
            return
        }
        while av_buffersink_get_frame_flags(bufferSinkContext, outFrame, 0) >= 0 {
            completionHandler(outFrame)
            av_frame_unref(outFrame)
        }
    }
}