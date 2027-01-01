import Foundation
import StarforgeCore

public enum ArgumentBuilder {
    public static func arguments(for request: RenderRequest, outputDirectory: URL) throws -> [String] {
        let request = try request.validated()
        var arguments = [
            "-m", "starforge.cli",
            "--output", outputDirectory.path,
            "--width", "\(request.width)",
            "--height", "\(request.height)",
            "--frames", "\(request.frames)",
            "--seed", "\(request.seed)",
            "--preset", request.preset,
            "--subject", request.subject,
            "--curator", request.curator,
            "--supersample", "\(request.supersample)"
        ]

        if request.seedGallery > 0 {
            arguments += ["--seed-gallery", "\(request.seedGallery)"]
        }
        if request.batch > 0 {
            arguments += ["--batch", "\(request.batch)"]
        }
        if request.topK > 0 {
            arguments += ["--top-k", "\(request.topK)"]
        }
        if request.crossSubject {
            arguments.append("--cross-subject")
        }
        if request.studio {
            arguments.append("--studio")
        }
        arguments.append("--progress")
        if let fps = request.fps { arguments += ["--fps", "\(fps)"] }
        if request.clean == true { arguments.append("--clean") }
        if let layers = request.layers {
            arguments += ["--form", layers.form.rawValue, "--amount=\(layers.amount)", "--sky", layers.sky.rawValue]
            if layers.meteors { arguments.append("--meteors") }
            if layers.reverse { arguments.append("--reverse") }
            if let seed = layers.cameraSeed { arguments += ["--camera-seed", String(seed)] }
            if let seed = layers.subjectSeed { arguments += ["--subject-seed", String(seed)] }
            if let seed = layers.skySeed { arguments += ["--sky-seed", String(seed)] }
        }
        if let art = request.art {
            // Tiny negative adjustments can be formatted as -1e-05. Bind them to the
            // flag so the CLI cannot mistake the leading minus for another option.
            arguments += [
                "--look", art.look, "--exposure=\(art.exposure)", "--glow=\(art.glow)",
                "--zoom=\(art.zoom)", "--angle=\(art.angle)", "--phase=\(art.phase)",
                "--pan-x=\(art.panX)", "--pan-y=\(art.panY)"
            ]
        }
        switch request.format ?? (request.video ? .video : .gif) {
        case .still: arguments.append("--still")
        case .movie: arguments.append("--movie")
        case .video: arguments.append("--video")
        case .gif: break
        }
        if request.scalePreview {
            arguments.append("--scale-preview")
        }
        return arguments
    }
}
