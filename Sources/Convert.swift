import CoreImage
import PDFKit
import UniformTypeIdentifiers
import Vision

/// Makes new files in Pictures/FreeGlyph. Originals are never changed.
enum Convert {
    struct Failure: LocalizedError { let errorDescription: String? }

    static func isImage(_ url: URL) -> Bool { UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true }

    private static func destination(_ name: String, _ type: UTType) throws -> URL {
        let folder = URL.picturesDirectory.appendingPathComponent("FreeGlyph")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let names = [name] + (2...999).map { "\(name) \($0)" }
        guard let free = names.map({ folder.appendingPathComponent($0).appendingPathExtension(for: type) })
            .first(where: { !FileManager.default.fileExists(atPath: $0.path) }) else { throw Failure(errorDescription: "Too many files named \(name)") }
        return free
    }

    static func image(_ url: URL, to type: UTType) throws -> URL {
        let output = try destination(url.deletingPathExtension().lastPathComponent, type)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0,
              let writer = CGImageDestinationCreateWithURL(output as CFURL, type.identifier as CFString, 1, nil)
        else { throw Failure(errorDescription: "Couldn't read \(url.lastPathComponent)") }
        // Copying from the source keeps rotation and colour; the null entry drops the photo's location.
        CGImageDestinationAddImageFromSource(writer, source, 0, [
            kCGImageDestinationLossyCompressionQuality: 0.9, kCGImagePropertyGPSDictionary: kCFNull!,
        ] as CFDictionary)
        guard CGImageDestinationFinalize(writer) else { throw Failure(errorDescription: "Couldn't convert \(url.lastPathComponent)") }
        return output
    }

    static func pdf(_ urls: [URL]) throws -> URL {
        let document = PDFDocument()
        for url in urls {
            guard let image = NSImage(contentsOf: url), let page = PDFPage(image: image)
            else { throw Failure(errorDescription: "Couldn't read \(url.lastPathComponent)") }
            document.insert(page, at: document.pageCount)
        }
        let output = try destination("Combined", .pdf)
        guard document.write(to: output) else { throw Failure(errorDescription: "Couldn't save the PDF") }
        return output
    }

    static func cutOut(_ url: URL) throws -> URL {
        guard let image = CIImage(contentsOf: url, options: [.applyOrientationProperty: true])
        else { throw Failure(errorDescription: "Couldn't read \(url.lastPathComponent)") }
        let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(ciImage: image)
        try handler.perform([request])
        guard let found = request.results?.first else { throw Failure(errorDescription: "No clear subject in \(url.lastPathComponent)") }
        let pixels = try found.generateMaskedImage(ofInstances: found.allInstances, from: handler, croppedToInstancesExtent: true)
        let output = try destination(url.deletingPathExtension().lastPathComponent + " cutout", .png)
        try CIContext().writePNGRepresentation(of: CIImage(cvPixelBuffer: pixels), to: output, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        return output
    }
}
