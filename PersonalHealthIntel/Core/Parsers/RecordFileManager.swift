import Foundation
import UIKit
import PDFKit

enum RecordFileError: LocalizedError {
    case emptyImageData
    case unreadablePDF
    case fileAccessDenied

    var errorDescription: String? {
        switch self {
        case .emptyImageData:
            return "无法读取所选图像数据，请重试。"
        case .unreadablePDF:
            return "无法解析该 PDF 文件，请确认文件未加密损坏。"
        case .fileAccessDenied:
            return "系统拒绝访问该文件，请重新选择。"
        }
    }
}

struct StagedRecordFiles: @unchecked Sendable {
    let originalRelativePath: String
    let previewRelativePaths: [String]
    let mimeType: String // IMAGE | PDF
    let previewImages: [UIImage]
}

/// 负责在 iPhone 本机私有沙盒 (Application Support/PersonalHealthIntel/Records/) 中安全归档图片与 PDF，
/// 并通过系统原生 PDFKit 将 PDF 检查单渲染为高清白底图像供双指缩放核对与多模态大模型识别。
/// 注意：数据库仅保存相对路径（如 "Records/xxx.jpg"），避免 Sideloadly / Xcode 重签升级后沙盒容器 UUID 变化导致图片失效。
enum RecordFileManager {

    static func baseStorageDirectory() throws -> URL {
        let fm = FileManager.default
        let appSupport = try fm.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        var dir = appSupport.appendingPathComponent("PersonalHealthIntel", isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        var rv = URLResourceValues()
        rv.isExcludedFromBackup = true
        try? dir.setResourceValues(rv)

        let recordsDir = dir.appendingPathComponent("Records", isDirectory: true)
        if !fm.fileExists(atPath: recordsDir.path) {
            try fm.createDirectory(at: recordsDir, withIntermediateDirectories: true)
        }
        return dir
    }

    static func resolveAbsoluteURL(relativePath: String) -> URL? {
        guard !relativePath.isEmpty,
              let base = try? baseStorageDirectory() else { return nil }
        return base.appendingPathComponent(relativePath)
    }

    static func loadImage(relativePath: String) -> UIImage? {
        guard let url = resolveAbsoluteURL(relativePath: relativePath),
              let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    /// 归档单张照片（来自相机拍照或相册选图）
    static func stageUIImage(_ image: UIImage) throws -> StagedRecordFiles {
        let normalized = normalizeOrientationAndResize(image, maxDimension: 2200)
        guard let jpegData = normalized.jpegData(compressionQuality: 0.88) else {
            throw RecordFileError.emptyImageData
        }
        let base = try baseStorageDirectory()
        let fileName = "rec_\(Int(Date().timeIntervalSince1970))_\(UUID().uuidString.prefix(6)).jpg"
        let relPath = "Records/\(fileName)"
        let destURL = base.appendingPathComponent(relPath)
        try jpegData.write(to: destURL, options: .atomic)

        return StagedRecordFiles(
            originalRelativePath: relPath,
            previewRelativePaths: [relPath],
            mimeType: "IMAGE",
            previewImages: [normalized]
        )
    }

    /// 用打码后的图像覆盖或新增预览页文件，确保隐私涂抹落盘生效
    static func overwritePreviewImage(_ image: UIImage, atRelativePath relativePath: String) throws {
        let normalized = normalizeOrientationAndResize(image, maxDimension: 2200)
        guard let jpegData = normalized.jpegData(compressionQuality: 0.88),
              let destURL = resolveAbsoluteURL(relativePath: relativePath) else {
            throw RecordFileError.emptyImageData
        }
        try jpegData.write(to: destURL, options: .atomic)
    }

    /// 从 iOS “文件”App 安全导入 PDF 或图片，若为 PDF 则调用原生 PDFKit 渲染前 4 页高清图像
    static func stageImportedFile(from securityScopedURL: URL) throws -> StagedRecordFiles {
        let accessed = securityScopedURL.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                securityScopedURL.stopAccessingSecurityScopedResource()
            }
        }

        let ext = securityScopedURL.pathExtension.lowercased()
        let rawData: Data
        do {
            rawData = try Data(contentsOf: securityScopedURL)
        } catch {
            throw RecordFileError.fileAccessDenied
        }

        if ext == "pdf" || isPDFHeader(rawData) {
            return try stagePDFData(rawData)
        } else {
            guard let uiImage = UIImage(data: rawData) else {
                throw RecordFileError.emptyImageData
            }
            return try stageUIImage(uiImage)
        }
    }

    static func stagePDFData(_ pdfData: Data, maxPagesToRender: Int = 4) throws -> StagedRecordFiles {
        guard let document = PDFDocument(data: pdfData), document.pageCount > 0 else {
            throw RecordFileError.unreadablePDF
        }

        let base = try baseStorageDirectory()
        let token = "\(Int(Date().timeIntervalSince1970))_\(UUID().uuidString.prefix(6))"
        let pdfRelPath = "Records/pdf_\(token).pdf"
        try pdfData.write(to: base.appendingPathComponent(pdfRelPath), options: .atomic)

        let pagesCount = min(document.pageCount, maxPagesToRender)
        var previewPaths: [String] = []
        var renderedImages: [UIImage] = []

        var completed = false
        defer {
            if !completed { removeFiles([pdfRelPath] + previewPaths) }
        }
        for pageIndex in 0..<pagesCount {
            guard let page = document.page(at: pageIndex) else { continue }
            let rendered = renderPDFPageToHighResImage(page: page, targetLongEdge: 2000)
            if let jpg = rendered.jpegData(compressionQuality: 0.88) {
                let pageRel = "Records/pdf_\(token)_p\(pageIndex + 1).jpg"
                try jpg.write(to: base.appendingPathComponent(pageRel), options: .atomic)
                previewPaths.append(pageRel)
                renderedImages.append(rendered)
            }
        }

        if renderedImages.isEmpty {
            throw RecordFileError.unreadablePDF
        }

        completed = true
        return StagedRecordFiles(
            originalRelativePath: pdfRelPath,
            previewRelativePaths: previewPaths,
            mimeType: "PDF",
            previewImages: renderedImages
        )
    }

    /// 将 UIImage 压缩编码为适合 Vision LLM 上传的 Base64 ImagePayload（控制单张长边 <= 1800px，兼顾小字清晰度与响应速度）
    static func encodeForVisionLLM(_ image: UIImage) throws -> ImagePayload {
        let resized = normalizeOrientationAndResize(image, maxDimension: 1800)
        guard let data = resized.jpegData(compressionQuality: 0.84) else {
            throw RecordFileError.emptyImageData
        }
        return ImagePayload(mimeType: "image/jpeg", base64Data: data.base64EncodedString())
    }

    /// 删除病历时同步清理本机私有沙盒中的原图与渲染图
    static func deleteRecordFiles(record: MedicalRecord) {
        removeFiles([record.localFileRelativePath] + record.previewImageRelativePaths)
    }

    static func discard(_ staged: StagedRecordFiles) {
        removeFiles([staged.originalRelativePath] + staged.previewRelativePaths)
    }

    private static func removeFiles(_ paths: [String]) {
        for rel in Set(paths) where rel.hasPrefix("Records/") && !rel.contains("..") {
            if let url = resolveAbsoluteURL(relativePath: rel) {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    // MARK: - Private Helpers

    private static func isPDFHeader(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }
        let header = String(data: data.prefix(4), encoding: .ascii)
        return header == "%PDF"
    }

    private static func renderPDFPageToHighResImage(page: PDFPage, targetLongEdge: CGFloat) -> UIImage {
        let pageRect = page.bounds(for: .mediaBox)
        let maxSide = max(pageRect.width, pageRect.height, 1)
        let scale = max(1.5, targetLongEdge / maxSide)
        let targetSize = CGSize(width: pageRect.width * scale, height: pageRect.height * scale)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: targetSize))

            let cg = ctx.cgContext
            cg.saveGState()
            cg.translateBy(x: 0, y: targetSize.height)
            cg.scaleBy(x: scale, y: -scale)
            page.draw(with: .mediaBox, to: cg)
            cg.restoreGState()
        }
    }

    private static func normalizeOrientationAndResize(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image }
        let longest = max(size.width, size.height)
        let ratio = longest > maxDimension ? (maxDimension / longest) : 1.0
        let newSize = CGSize(width: (size.width * ratio).rounded(), height: (size.height * ratio).rounded())

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        return UIGraphicsImageRenderer(size: newSize, format: format).image { _ in
            UIColor.white.setFill()
            UIBezierPath(rect: CGRect(origin: .zero, size: newSize)).fill()
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}
