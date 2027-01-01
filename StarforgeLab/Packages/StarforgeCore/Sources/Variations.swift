import Foundation

public enum VariationLevel: String, Codable, CaseIterable, Sendable {
    case subtle, explore, wild
}

public enum VariationLock: String, Codable, CaseIterable, Sendable {
    case camera, subject, sky, colors, motion
}

/// Editor preferences only. Exported recipes always describe the resolved shot.
public struct VariationOptions: Codable, Equatable, Sendable {
    public var level = VariationLevel.explore
    public var locked: Set<VariationLock> = [.camera, .motion]
    public init() {}

    public var canVary: Bool { locked.count < VariationLock.allCases.count }
    public var canRoll: Bool { !locked.isSuperset(of: [.camera, .subject, .sky]) }
}

extension SceneRecipe {
    public var cameraSeed: Int { layers?.cameraSeed ?? seed }
    public var subjectSeed: Int { layers?.subjectSeed ?? seed }
    public var skySeed: Int { layers?.skySeed ?? seed }

    /// A second roll must still refer to the originally locked seed.
    public mutating func reseed(_ value: Int, keeping locks: Set<VariationLock>) {
        var settings = details
        settings.cameraSeed = locks.contains(.camera) ? cameraSeed : nil
        settings.subjectSeed = locks.contains(.subject) ? subjectSeed : nil
        settings.skySeed = locks.contains(.sky) ? skySeed : nil
        seed = value
        details = settings
    }
}

extension Composition {
    /// Stratify each control across the eight cards, with different orderings
    /// per layer. A lock cannot shift the random sequence for another layer.
    public func variations(_ options: VariationOptions, page: Int = 0) -> [Composition] {
        guard isValid, options.canVary else { return [] }
        let locks = options.locked
        let level = options.level
        let subtle = level == .subtle
        let wild = level == .wild
        let strength = subtle ? 0.24 : wild ? 1.0 : 0.61
        let forms = recipe.subject.forms
        let skies = SkyStyle.allCases
        let colors = Preset.allCases
        // Mix the parent into the page before picking slots. A plain arithmetic
        // progression would give a child seven of its parent's eight seeds.
        let batch = shuffled(UInt64(recipe.seed) &+ UInt64(truncatingIfNeeded: page) &* 0x9e3779b97f4a7c15)
        let start = Int(batch & 7)
        return (0..<8).map { index in
            let key = shuffled(batch &+ UInt64(index + 1) &* 0x9e3779b97f4a7c15)
            let nextSeed = Int(key & UInt64(SceneRecipe.seeds.upperBound))
            let number = start + index
            // Alternate directions so neighboring cards differ even with one unlocked layer.
            func offset(_ lane: Int, _ stride: Int) -> Double {
                let slot = (number * stride + lane) & 7
                let jitter = Double((key >> (lane * 7)) & 1023) / 1024.0
                return (Double(slot) + 0.18 + jitter * 0.64) / 4.0 - 1
            }
            func shifted(_ value: Double, by delta: Double, in range: ClosedRange<Double>) -> Double {
                let result = value + delta
                if result > range.upperBound { return range.upperBound - (result - range.upperBound) }
                if result < range.lowerBound { return range.lowerBound + (range.lowerBound - result) }
                return result
            }

            var shot = self
            shot.recipe.reseed(nextSeed, keeping: locks)
            var layers = shot.recipe.details
            var art = recipe.art
            if !locks.contains(.camera) {
                // Nudge the known framing for nearby variants. Only Wild moves
                // to a wholly new seeded camera.
                if !wild { layers.cameraSeed = recipe.cameraSeed }
                art.angle = shifted(art.angle, by: 22 * strength * offset(1, 3), in: -180...180)
                art.zoom = shifted(art.zoom, by: 0.27 * strength * offset(2, 5), in: 0.5...2.5)
                art.panX = shifted(art.panX, by: 0.10 * strength * offset(3, 7), in: -1...1)
                art.panY = shifted(art.panY, by: 0.08 * strength * offset(4, 1), in: -1...1)
            }
            if !locks.contains(.subject) {
                if subtle { layers.subjectSeed = recipe.subjectSeed }
                if wild || (!subtle && index >= 3) {
                    let base = forms.firstIndex(of: recipe.details.form) ?? 0
                    let step = 1 + (wild ? number : index - 3 + start)
                    layers.form = forms[(base + step) % forms.count]
                }
                layers.amount = shifted(layers.amount, by: strength * offset(0, 5), in: -1...1)
            }
            if !locks.contains(.sky) {
                if wild || (!subtle && index % 3 != 0) {
                    let start = skies.firstIndex(of: recipe.details.sky) ?? 0
                    layers.sky = skies[(start + (number * 3 + 1)) % skies.count]
                }
                if wild { layers.meteors = index % 3 == 0 }
            }
            if !locks.contains(.colors) {
                let start = colors.firstIndex(of: recipe.preset) ?? 0
                if wild || (!subtle && index % 2 == 1) {
                    let step = wild ? number + 1 : 1 + (index / 2 + Int(batch & 3)) % (colors.count - 1)
                    shot.recipe.preset = colors[(start + step) % colors.count]
                }
                art.exposure = shifted(art.exposure, by: 0.64 * strength * offset(2, 3), in: -2...2)
                art.glow = shifted(art.glow, by: 0.5 * strength * offset(5, 1), in: 0...2)
            }
            if !locks.contains(.motion) {
                let phase = art.phase + 0.5 * strength * offset(6, 7)
                art.phase = phase - floor(phase)
                if !subtle && index % 2 == 1 { layers.reverse.toggle() }
            }
            shot.recipe.art = art
            shot.recipe.details = layers
            return shot
        }
    }

    // SplitMix64 finalizer, independent of Swift's process-specific hash seed.
    private func shuffled(_ value: UInt64) -> UInt64 {
        var x = (value ^ (value >> 30)) &* 0xbf58476d1ce4e5b9
        x = (x ^ (x >> 27)) &* 0x94d049bb133111eb
        return x ^ (x >> 31)
    }
}
