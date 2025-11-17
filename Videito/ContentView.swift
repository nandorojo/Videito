//
//  ContentView.swift
//  Videito
//
//  Created by Fernando Rojo on 11/16/25.
//

import SwiftUI
import AVKit

struct ContentView: View {
    @State private var videoURL: URL? = nil
    @State private var player: AVPlayer? = nil
    @State private var cornerRadius: CGFloat = 47
    @State private var continuousCornerRadius: Bool = true
    @State private var showCornerRadiusPopover = false
    @State private var videoSize: CGSize? = nil
    @State private var backgroundColor: Color = .white
    @State private var cropRectNormalized: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)
    @State private var previewRenderSize: CGSize = .zero
    @State private var isExporting: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            // Toolbar
            HStack {
                Button {
                    reset()
                } label: {
                    Image(systemName: "plus")
                }

                Spacer()

                Button {
                    showCornerRadiusPopover.toggle()
                } label: {
                    Label("Radius", systemImage: "square.on.circle")
                }
                .popover(isPresented: $showCornerRadiusPopover) {
                    VStack {
                        Slider(value: $cornerRadius, in: 0...100)
                        HStack {
                            Text("Radius:")
                            TextField("", text: Binding(
                                get: { String(format: "%.0f", cornerRadius) },
                                set: { if let val = Double($0) { cornerRadius = CGFloat(val) } }
                            ))
                            .frame(width: 60)
                            .textFieldStyle(.roundedBorder)
                        }
                        Toggle(isOn: $continuousCornerRadius) {
                            Label("Continuous Corner Radius", systemImage: continuousCornerRadius ? "checkmark.square" : "square")
                        }
                        .toggleStyle(.checkbox)
                    }
                    .padding()
                    .frame(width: 200)
                }

                ColorPicker("", selection: $backgroundColor)
                    .labelsHidden()

                Button {
                    exportVideo()
                } label: {
                    if isExporting {
                        ProgressView()
                    } else {
                        Label("Export", systemImage: "square.and.arrow.up")
                    }
                }
                .disabled(isExporting)
            }
            .padding()
            .background(Color(NSColor.windowBackgroundColor))

            // Drop zone / Player
            ZStack(alignment: .center) {
                if let player = player {
                    GeometryReader { geo in
                        Group {
                            if let videoSize = videoSize {
                                let videoAspect = videoSize.width / videoSize.height
                                let containerAspect = geo.size.width / geo.size.height

                                let renderSize: CGSize = {
                                    if videoAspect > containerAspect {
                                        // Fit by width
                                        let width = geo.size.width
                                        let height = geo.size.width / videoAspect
                                        return CGSize(width: width, height: height)
                                    } else {
                                        // Fit by height
                                        let height = geo.size.height
                                        let width = geo.size.height * videoAspect
                                        return CGSize(width: width, height: height)
                                    }
                                }()

                                let xOffset = (geo.size.width - renderSize.width) / 2
                                let yOffset = (geo.size.height - renderSize.height) / 2

                                ZStack {
                                    // Hide playback controls by overlaying a transparent Rectangle that ignores touches
                                    ZStack {
                                        VideoPlayer(player: player)
                                            .onAppear { player.pause() }
                                            .frame(width: renderSize.width, height: renderSize.height)
                                            .clipped()
                                            .overlay(Color.clear.allowsHitTesting(false))
                                        Rectangle()
                                            .fill(Color.clear)
                                            .allowsHitTesting(false)
                                    }
                                    .position(x: geo.size.width / 2, y: geo.size.height / 2)

                                    CropOverlay(
                                        cornerRadius: $cornerRadius,
                                        backgroundColor: $backgroundColor,
                                        continuousCornerRadius: $continuousCornerRadius,
                                        cropRectNormalized: $cropRectNormalized
                                    )
                                    .frame(width: renderSize.width, height: renderSize.height)
                                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
                                }
                                .onAppear { previewRenderSize = renderSize }
                                .onChange(of: renderSize) { newSize in previewRenderSize = newSize }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(Color.clear)
                            } else {
                                ProgressView()
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                    }
                } else {
                    Text("Drag a video file here")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                            if let provider = providers.first {
                                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                                    if let url, url.pathExtension.lowercased().contains("mov") || url.pathExtension.lowercased().contains("mp4") {
                                        DispatchQueue.main.async {
                                            self.videoURL = url
                                            self.player = AVPlayer(url: url)
                                            if let track = AVAsset(url: url).tracks(withMediaType: .video).first {
                                                let size = track.naturalSize.applying(track.preferredTransform)
                                                self.videoSize = CGSize(width: abs(size.width), height: abs(size.height))
                                            }
                                        }
                                    }
                                }
                                return true
                            }
                            return false
                        }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.clear)
        }
        .frame(minWidth: 800, minHeight: 600)
    }

    private func reset() {
        videoURL = nil
        player = nil
        cornerRadius = 0
        videoSize = nil
    }

    private func exportVideo() {
        guard let videoURL else { return }
        let savePanel = NSSavePanel()
        if #available(macOS 12.0, *) {
            savePanel.allowedContentTypes = [.movie]
        } else {
            savePanel.allowedFileTypes = ["mov"]
        }
        savePanel.nameFieldStringValue = "exported.mov"
        savePanel.canCreateDirectories = true
        if savePanel.runModal() == .OK, let selectedURL = savePanel.url {
            isExporting = true
            performExport(
                from: videoURL,
                cornerRadius: cornerRadius,
                backgroundColor: NSColor(backgroundColor),
                continuous: continuousCornerRadius,
                outputURL: selectedURL,
                cropRectNormalized: cropRectNormalized,
                previewRenderSize: previewRenderSize
            )
        }
    }

    private func performExport(
        from videoURL: URL,
        cornerRadius: CGFloat,
        backgroundColor: NSColor,
        continuous: Bool,
        outputURL: URL,
        cropRectNormalized: CGRect,
        previewRenderSize: CGSize
    ) {
        let asset = AVURLAsset(url: videoURL)
        guard let videoTrack = asset.tracks(withMediaType: .video).first else { return }

        let composition = AVMutableComposition()
        guard let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { return }

        try? track.insertTimeRange(
            CMTimeRange(start: .zero, duration: asset.duration),
            of: videoTrack,
            at: .zero
        )

        // Create instruction and layer instruction
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: asset.duration)
        let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: track)

        // Calculate crop rect in pixel space
        let cropRect = CGRect(
            x: cropRectNormalized.origin.x * videoTrack.naturalSize.width,
            y: (1 - cropRectNormalized.origin.y - cropRectNormalized.height) * videoTrack.naturalSize.height,
            width: cropRectNormalized.width * videoTrack.naturalSize.width,
            height: cropRectNormalized.height * videoTrack.naturalSize.height
        )
        // Do NOT translate, only apply preferred transform
        layerInstruction.setTransform(videoTrack.preferredTransform, at: .zero)
        instruction.layerInstructions = [layerInstruction]

        // Create the main video composition
        let videoComposition = AVMutableVideoComposition()
        videoComposition.renderSize = videoTrack.naturalSize
        videoComposition.frameDuration = CMTime(value: 1, timescale: 30)
        videoComposition.instructions = [instruction]

        // Core Animation layers
        let parentLayer = CALayer()
        let videoLayer = CALayer()
        let backgroundLayer = CALayer()

        let fullSize = videoTrack.naturalSize
        parentLayer.frame = CGRect(origin: .zero, size: fullSize)
        videoLayer.frame = parentLayer.frame
        backgroundLayer.frame = parentLayer.frame

        backgroundLayer.backgroundColor = backgroundColor.cgColor

        // Match the UI radius exactly: scale from UI crop rect (in points) to pixel crop rect.
        let uiCropMinSide = min(cropRectNormalized.width * previewRenderSize.width,
                                cropRectNormalized.height * previewRenderSize.height)
        let pixelCropMinSide = min(cropRect.width, cropRect.height)
        let scale = uiCropMinSide > 0 ? (pixelCropMinSide / uiCropMinSide) : 1
        let exportCornerRadius = cornerRadius * scale

        // Rounded mask (only reveal cropRect in full canvas)
        let maskContainer = CALayer()
        maskContainer.frame = videoLayer.bounds
        let roundedMask = CALayer()
        roundedMask.frame = cropRect
        roundedMask.backgroundColor = NSColor.white.cgColor
        roundedMask.masksToBounds = true
        roundedMask.cornerRadius = exportCornerRadius
        if continuous { roundedMask.cornerCurve = .continuous }
        maskContainer.addSublayer(roundedMask)
        videoLayer.mask = maskContainer

        parentLayer.addSublayer(backgroundLayer)
        parentLayer.addSublayer(videoLayer)

        // Combine layers
        videoComposition.animationTool = AVVideoCompositionCoreAnimationTool(
            postProcessingAsVideoLayer: videoLayer,
            in: parentLayer
        )

        // Export
        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else { return }
        exporter.outputURL = outputURL
        exporter.outputFileType = .mov
        exporter.videoComposition = videoComposition

        exporter.exportAsynchronously {
            DispatchQueue.main.async {
                self.isExporting = false
                if exporter.status == .completed {
                    print("✅ Export complete:", outputURL.path)
                    NSWorkspace.shared.open(outputURL)
                } else {
                    print("❌ Export failed:", exporter.error ?? "unknown error")
                }
            }
        }
    }
}

struct CropOverlay: View {
    @Binding var cornerRadius: CGFloat
    @Binding var backgroundColor: Color
    @Binding var continuousCornerRadius: Bool
    @Binding var cropRectNormalized: CGRect
    @State private var activeCorner: Corner? = nil
    @State private var initialRect: CGRect? = nil
    @State private var initialDragRect: CGRect? = nil

    private enum Corner {
        case topLeft, topRight, bottomLeft, bottomRight
    }

    private enum Edge {
        case top, bottom, left, right
    }

    private let hitPadding: CGFloat = 14

    var body: some View {
        GeometryReader { geo in
            let rect = CGRect(
                x: cropRectNormalized.origin.x * geo.size.width,
                y: cropRectNormalized.origin.y * geo.size.height,
                width: cropRectNormalized.width * geo.size.width,
                height: cropRectNormalized.height * geo.size.height
            )

            ZStack {
                // Outer background color visible outside rounded crop area
                backgroundColor
                    .mask(
                        Path { path in
                            path.addRect(CGRect(origin: .zero, size: geo.size))
                            path.addPath(
                                RoundedRectangle(cornerRadius: cornerRadius, style: continuousCornerRadius ? .continuous : .circular)
                                    .path(in: rect)
                            )
                        }
                        .fill(style: FillStyle(eoFill: true))
                    )

                // Transparent crop area - only border visible
                RoundedRectangle(cornerRadius: cornerRadius, style: continuousCornerRadius ? .continuous : .circular)
                    .stroke(backgroundColor, lineWidth: 2)
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
                    .contentShape(Rectangle().inset(by: -8)) // larger hit area for dragging
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                if initialDragRect == nil {
                                    initialDragRect = cropRectNormalized
                                }
                                if let initial = initialDragRect {
                                    let dx = value.translation.width / geo.size.width
                                    let dy = value.translation.height / geo.size.height
                                    var newRect = initial
                                    newRect.origin.x = min(max(0, newRect.origin.x + dx), 1 - newRect.width)
                                    newRect.origin.y = min(max(0, newRect.origin.y + dy), 1 - newRect.height)
                                    cropRectNormalized = newRect
                                }
                            }
                            .onEnded { _ in
                                initialDragRect = nil
                            }
                    )

                // Corner and edge handles (unchanged)
                Group {
                    handle(at: CGPoint(x: rect.minX, y: rect.minY), corner: .topLeft, geoSize: geo.size)
                    handle(at: CGPoint(x: rect.maxX, y: rect.minY), corner: .topRight, geoSize: geo.size)
                    handle(at: CGPoint(x: rect.minX, y: rect.maxY), corner: .bottomLeft, geoSize: geo.size)
                    handle(at: CGPoint(x: rect.maxX, y: rect.maxY), corner: .bottomRight, geoSize: geo.size)
                }

                Group {
                    edgeHandle(at: CGRect(x: rect.minX + hitPadding, y: rect.minY - hitPadding / 2, width: rect.width - 2 * hitPadding, height: hitPadding), edge: .top, geoSize: geo.size)
                    edgeHandle(at: CGRect(x: rect.minX + hitPadding, y: rect.maxY - hitPadding / 2, width: rect.width - 2 * hitPadding, height: hitPadding), edge: .bottom, geoSize: geo.size)
                    edgeHandle(at: CGRect(x: rect.minX - hitPadding / 2, y: rect.minY + hitPadding, width: hitPadding, height: rect.height - 2 * hitPadding), edge: .left, geoSize: geo.size)
                    edgeHandle(at: CGRect(x: rect.maxX - hitPadding / 2, y: rect.minY + hitPadding, width: hitPadding, height: rect.height - 2 * hitPadding), edge: .right, geoSize: geo.size)
                }
            }
        }
    }

    // Corner handles (same logic)
    private func handle(at point: CGPoint, corner: Corner, geoSize: CGSize) -> some View {
        Rectangle()
            .fill(Color.gray)
            .frame(width: 10, height: 10)
            .position(x: point.x, y: point.y)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        if initialRect == nil {
                            initialRect = cropRectNormalized
                        }
                        if let initial = initialRect {
                            resizeCropRect(from: corner, translation: value.translation, in: initial, bounds: geoSize)
                        }
                    }
                    .onEnded { _ in
                        initialRect = nil
                    }
            )
            .shadow(radius: 1)
    }

    // Edge hit areas (invisible)
    private func edgeHandle(at frame: CGRect, edge: Edge, geoSize: CGSize) -> some View {
        Rectangle()
            .fill(Color.clear)
            .contentShape(Rectangle())
            .frame(width: frame.width, height: frame.height)
            .position(x: frame.midX, y: frame.midY)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        if initialRect == nil {
                            initialRect = cropRectNormalized
                        }
                        if let initial = initialRect {
                            resizeEdge(from: edge, translation: value.translation, in: initial, bounds: geoSize)
                        }
                    }
                    .onEnded { _ in
                        initialRect = nil
                    }
            )
    }

    private func resizeCropRect(from corner: Corner, translation: CGSize, in initial: CGRect, bounds: CGSize) {
        var newRect = initial
        let dx = translation.width / bounds.width
        let dy = translation.height / bounds.height

        switch corner {
        case .topLeft:
            newRect.origin.x += dx
            newRect.origin.y += dy
            newRect.size.width -= dx
            newRect.size.height -= dy
        case .topRight:
            newRect.origin.y += dy
            newRect.size.width += dx
            newRect.size.height -= dy
        case .bottomLeft:
            newRect.origin.x += dx
            newRect.size.width -= dx
            newRect.size.height += dy
        case .bottomRight:
            newRect.size.width += dx
            newRect.size.height += dy
        }

        clamp(&newRect)
        cropRectNormalized = newRect.standardized
    }

    private func resizeEdge(from edge: Edge, translation: CGSize, in initial: CGRect, bounds: CGSize) {
        var newRect = initial
        let dx = translation.width / bounds.width
        let dy = translation.height / bounds.height

        switch edge {
        case .top:
            newRect.origin.y += dy
            newRect.size.height -= dy
        case .bottom:
            newRect.size.height += dy
        case .left:
            newRect.origin.x += dx
            newRect.size.width -= dx
        case .right:
            newRect.size.width += dx
        }

        clamp(&newRect)
        cropRectNormalized = newRect.standardized
    }

    private func clamp(_ rect: inout CGRect) {
        rect.origin.x = max(0, min(rect.origin.x, 1))
        rect.origin.y = max(0, min(rect.origin.y, 1))
        rect.size.width = max(0.01, min(rect.width, 1 - rect.origin.x))
        rect.size.height = max(0.01, min(rect.height, 1 - rect.origin.y))
    }
}

#Preview {
    ContentView()
}
