import SwiftUI
import UIKit

// MARK: - 1. 支持多页切换、双击放大与双指缩放/拖拽平移的原图检视组件

struct ZoomableRecordImageView: View {
    let images: [UIImage]
    var height: CGFloat = 250

    @State private var currentPage: Int = 0
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        VStack(spacing: 8) {
            if images.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "doc.text.image")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("无原件图像（手动录入记录）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 120)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color(.tertiarySystemGroupedBackground))
                )
            } else {
                let safeIndex = min(max(0, currentPage), images.count - 1)
                ZStack(alignment: .bottomTrailing) {
                    GeometryReader { geo in
                        Image(uiImage: images[safeIndex])
                            .resizable()
                            .scaledToFit()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .scaleEffect(scale)
                            .offset(offset)
                            .gesture(
                                MagnificationGesture()
                                    .onChanged { val in
                                        let next = lastScale * val
                                        scale = min(max(1.0, next), 4.5)
                                    }
                                    .onEnded { _ in
                                        lastScale = scale
                                        if scale <= 1.02 {
                                            withAnimation(.spring(response: 0.25)) {
                                                scale = 1.0
                                                lastScale = 1.0
                                                offset = .zero
                                                lastOffset = .zero
                                            }
                                        }
                                    }
                            )
                            .simultaneousGesture(
                                DragGesture()
                                    .onChanged { value in
                                        guard scale > 1.02 else { return }
                                        offset = CGSize(
                                            width: lastOffset.width + value.translation.width,
                                            height: lastOffset.height + value.translation.height
                                        )
                                    }
                                    .onEnded { _ in
                                        lastOffset = offset
                                    }
                            )
                            .onTapGesture(count: 2) {
                                withAnimation(.spring(response: 0.28)) {
                                    if scale > 1.2 {
                                        scale = 1.0
                                        lastScale = 1.0
                                        offset = .zero
                                        lastOffset = .zero
                                    } else {
                                        scale = 2.3
                                        lastScale = 2.3
                                    }
                                }
                            }
                    }
                    .frame(height: height)
                    .clipped()
                    .background(Color.black.opacity(0.92))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                    HStack(spacing: 6) {
                        if scale > 1.05 {
                            Button {
                                withAnimation {
                                    scale = 1.0
                                    lastScale = 1.0
                                    offset = .zero
                                    lastOffset = .zero
                                }
                            } label: {
                                Text("复位 \(String(format: "%.1fx", scale))")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(Color.black.opacity(0.7)))
                                    .foregroundStyle(.white)
                            }
                        } else {
                            Text("双击或双指缩放看细节")
                                .font(.caption2)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Color.black.opacity(0.6)))
                                .foregroundStyle(.white)
                        }
                    }
                    .padding(8)
                }

                if images.count > 1 {
                    HStack(spacing: 8) {
                        ForEach(0..<images.count, id: \.self) { idx in
                            Button {
                                currentPage = idx
                                scale = 1.0
                                lastScale = 1.0
                                offset = .zero
                                lastOffset = .zero
                            } label: {
                                Text("第 \(idx + 1) 页")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(
                                        Capsule().fill(
                                            currentPage == idx ? Color.teal : Color.secondary.opacity(0.15)
                                        )
                                    )
                                    .foregroundStyle(currentPage == idx ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - 2. 识别前图像手指涂抹隐私打码工作台

struct NormalizedPoint: Sendable, Equatable {
    let x: CGFloat // 0...1
    let y: CGFloat // 0...1
}

struct ImagePrivacyRedactorView: View {
    let originalImages: [UIImage]
    let onFinishRedaction: ([UIImage]) -> Void
    let onCancel: () -> Void

    @State private var pageIndex: Int = 0
    @State private var maskTopHeaderPerPage: [Int: Bool] = [:]
    @State private var strokesPerPage: [Int: [[NormalizedPoint]]] = [:]
    @State private var activeStroke: [NormalizedPoint] = []

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "hand.draw.fill")
                        .foregroundStyle(.teal)
                    Text("发送给大模型前，可用手指涂黑单据上的姓名、条码或医院抬头（也可开启一键顶部遮罩）。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                if !originalImages.isEmpty {
                    let idx = min(max(0, pageIndex), originalImages.count - 1)
                    let currentImage = originalImages[idx]
                    let maskHeader = maskTopHeaderPerPage[idx] ?? false
                    let pageStrokes = strokesPerPage[idx] ?? []

                    GeometryReader { geo in
                        let fittedRect = calculateAspectFitRect(imageSize: currentImage.size, in: geo.size)
                        ZStack(alignment: .topLeading) {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.black.opacity(0.9))

                            Image(uiImage: currentImage)
                                .resizable()
                                .frame(width: fittedRect.width, height: fittedRect.height)
                                .position(x: fittedRect.midX, y: fittedRect.midY)

                            Canvas { context, _ in
                                if maskHeader {
                                    let headerRect = CGRect(
                                        x: fittedRect.minX,
                                        y: fittedRect.minY,
                                        width: fittedRect.width,
                                        height: fittedRect.height * 0.13
                                    )
                                    context.fill(Path(headerRect), with: .color(.black))
                                }

                                let allStrokes = pageStrokes + (activeStroke.isEmpty ? [] : [activeStroke])
                                let lineWidth = max(14, fittedRect.width * 0.048)
                                for stroke in allStrokes where !stroke.isEmpty {
                                    var path = Path()
                                    let first = CGPoint(
                                        x: fittedRect.minX + stroke[0].x * fittedRect.width,
                                        y: fittedRect.minY + stroke[0].y * fittedRect.height
                                    )
                                    path.move(to: first)
                                    if stroke.count == 1 {
                                        path.addLine(to: CGPoint(x: first.x + 0.5, y: first.y + 0.5))
                                    } else {
                                        for pt in stroke.dropFirst() {
                                            path.addLine(
                                                to: CGPoint(
                                                    x: fittedRect.minX + pt.x * fittedRect.width,
                                                    y: fittedRect.minY + pt.y * fittedRect.height
                                                )
                                            )
                                        }
                                    }
                                    context.stroke(
                                        path,
                                        with: .color(.black),
                                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
                                    )
                                }
                            }
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { value in
                                        guard fittedRect.width > 1, fittedRect.height > 1 else { return }
                                        let nx = ((value.location.x - fittedRect.minX) / fittedRect.width).clamped(to: 0...1)
                                        let ny = ((value.location.y - fittedRect.minY) / fittedRect.height).clamped(to: 0...1)
                                        activeStroke.append(NormalizedPoint(x: nx, y: ny))
                                    }
                                    .onEnded { _ in
                                        if !activeStroke.isEmpty {
                                            var list = strokesPerPage[idx] ?? []
                                            list.append(activeStroke)
                                            strokesPerPage[idx] = list
                                            activeStroke = []
                                        }
                                    }
                            )
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .padding(.horizontal, 16)

                    // 页码切换
                    if originalImages.count > 1 {
                        HStack(spacing: 8) {
                            ForEach(0..<originalImages.count, id: \.self) { p in
                                Button("第 \(p + 1) 页") {
                                    pageIndex = p
                                }
                                .font(.caption.bold())
                                .buttonStyle(.bordered)
                                .tint(pageIndex == p ? .teal : .secondary)
                            }
                        }
                    }

                    // 打码快捷操作栏
                    HStack(spacing: 10) {
                        Button {
                            maskTopHeaderPerPage[idx] = !(maskTopHeaderPerPage[idx] ?? false)
                        } label: {
                            Label(
                                maskHeader ? "取消顶部遮罩" : "一键遮顶部姓名区",
                                systemImage: maskHeader ? "eye.fill" : "eye.slash.fill"
                            )
                            .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .tint(.teal)

                        Button {
                            var list = strokesPerPage[idx] ?? []
                            if !list.isEmpty {
                                _ = list.removeLast()
                                strokesPerPage[idx] = list
                            }
                        } label: {
                            Label("撤销", systemImage: "arrow.uturn.backward")
                                .font(.caption)
                        }
                        .buttonStyle(.bordered)
                        .disabled((strokesPerPage[idx] ?? []).isEmpty)

                        Button(role: .destructive) {
                            strokesPerPage[idx] = []
                            maskTopHeaderPerPage[idx] = false
                        } label: {
                            Text("清空")
                                .font(.caption)
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.horizontal, 16)

                    // 下一步按钮区
                    Button {
                        let rendered = renderAllRedactedImages()
                        onFinishRedaction(rendered)
                    } label: {
                        Label("下一步 · 核对原件", systemImage: "sparkles")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.teal)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                }
            }
            .navigationTitle("隐私涂抹遮罩（可选）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { onCancel() }
                }
            }
        }
    }

    private func calculateAspectFitRect(imageSize: CGSize, in containerSize: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0,
              containerSize.width > 0, containerSize.height > 0 else {
            return CGRect(origin: .zero, size: containerSize)
        }
        let scale = min(containerSize.width / imageSize.width, containerSize.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        let x = (containerSize.width - w) / 2.0
        let y = (containerSize.height - h) / 2.0
        return CGRect(x: x, y: y, width: w, height: h)
    }

    private func renderAllRedactedImages() -> [UIImage] {
        return originalImages.enumerated().map { idx, img in
            let maskHeader = maskTopHeaderPerPage[idx] ?? false
            let strokes = strokesPerPage[idx] ?? []
            if !maskHeader && strokes.isEmpty {
                return img
            }
            let size = img.size
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1.0
            format.opaque = true
            return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
                img.draw(in: CGRect(origin: .zero, size: size))
                let cg = ctx.cgContext
                cg.setFillColor(UIColor.black.cgColor)
                cg.setStrokeColor(UIColor.black.cgColor)

                if maskHeader {
                    cg.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height * 0.13))
                }

                let brushWidth = max(24.0, size.width * 0.048)
                cg.setLineWidth(brushWidth)
                cg.setLineCap(.round)
                cg.setLineJoin(.round)

                for stroke in strokes where !stroke.isEmpty {
                    cg.beginPath()
                    let p0 = CGPoint(x: stroke[0].x * size.width, y: stroke[0].y * size.height)
                    cg.move(to: p0)
                    if stroke.count == 1 {
                        cg.addLine(to: CGPoint(x: p0.x + 1, y: p0.y + 1))
                    } else {
                        for pt in stroke.dropFirst() {
                            cg.addLine(to: CGPoint(x: pt.x * size.width, y: pt.y * size.height))
                        }
                    }
                    cg.strokePath()
                }
            }
        }
    }
}

private extension Comparable {
    func clamped(to limits: ClosedRange<Self>) -> Self {
        min(max(self, limits.lowerBound), limits.upperBound)
    }
}
