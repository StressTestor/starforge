import Foundation
import MetalKit
import StarforgeCore
import StarforgePersistence
import Testing
@testable import StarforgeLab

struct VariationTests {
    private func sample(_ subject: Subject = .ringedPlanet) -> Composition {
        var frame = Composition.opening(subject)
        frame.size = FrameSize(960, 1280)
        frame.seconds = 2.5
        frame.sourceFPS = 60
        frame.recipe.seed = 890
        frame.recipe.details.form = subject.forms.last!
        frame.recipe.details.amount = 1
        frame.recipe.details.sky = .nebula
        frame.recipe.details.reverse = true
        frame.recipe.details.meteors = true
        frame.recipe.details.cameraSeed = 0
        frame.recipe.details.subjectSeed = 55
        frame.recipe.details.skySeed = SceneRecipe.seeds.upperBound
        frame.recipe.art.zoom = 2.5
        frame.recipe.art.angle = -180
        frame.recipe.art.glow = 0
        frame.recipe.art.exposure = -2
        frame.recipe.art.panX = 1
        frame.recipe.art.panY = -1
        frame.recipe.art.phase = 1
        return frame
    }

    @Test func locksAreIndependentAcrossLevels() {
        let base = sample(.blackHole)
        let source = base.recipe
        let layers = VariationLock.allCases
        for level in VariationLevel.allCases {
            var options = VariationOptions()
            options.level = level
            options.locked = []
            let unlocked = base.variations(options)
            for mask in 0..<(1 << layers.count) {
                options.locked = Set(layers.enumerated().compactMap { (mask & (1 << $0.offset)) != 0 ? $0.element : nil })
                let results = base.variations(options)
                #expect(Set(results).count == (options.canVary ? 8 : 0))
                for (shot, free) in zip(results, unlocked) {
                    let r = shot.recipe
                    let camera = options.locked.contains(.camera) ? source : free.recipe
                    let subject = options.locked.contains(.subject) ? source : free.recipe
                    let sky = options.locked.contains(.sky) ? source : free.recipe
                    let colors = options.locked.contains(.colors) ? source : free.recipe
                    let motion = options.locked.contains(.motion) ? source : free.recipe
                    #expect(shot.isValid && shot.size == base.size && shot.frameCount == 150 && shot.sourceFPS == 60)
                    #expect(r.subject == source.subject && r.seed == free.recipe.seed)
                    #expect(r.cameraSeed == camera.cameraSeed && r.art.panX == camera.art.panX
                            && r.art.panY == camera.art.panY && r.art.zoom == camera.art.zoom && r.art.angle == camera.art.angle)
                    #expect(r.subjectSeed == subject.subjectSeed && r.details.form == subject.details.form
                            && r.details.amount == subject.details.amount)
                    #expect(r.skySeed == sky.skySeed && r.details.sky == sky.details.sky && r.details.meteors == sky.details.meteors)
                    #expect(r.preset == colors.preset && r.art.exposure == colors.art.exposure && r.art.glow == colors.art.glow)
                    #expect(r.details.reverse == motion.details.reverse && r.art.phase == motion.art.phase)
                }
            }
        }
    }

    @Test func deterministicBranchesDoNotRecycleSiblings() {
        #expect(Subject.allCases.count == 9)
        #expect(Subject.blackHole.forms.count == 6)
        for subject in Subject.allCases {
            let frame = sample(subject)
            let options = VariationOptions()
            let first = frame.variations(options)
            #expect(first == frame.variations(options))
            var seen: Set<Int> = [frame.recipe.seed]
            for group in [first, frame.variations(options, page: 1)] + first.map({ $0.variations(options) }) {
                #expect(group.allSatisfy { $0.isValid })
                #expect(group.count == 8)
                #expect(Set(group.map(\.recipe.seed)).isDisjoint(with: seen))
                seen.formUnion(group.map(\.recipe.seed))
            }
            #expect(seen.count == 81)
        }
    }

    @Test func repeatedRollsFollowEachEffectiveSeed() {
        var frame = sample().recipe
        frame.reseed(701, keeping: [.camera, .sky])
        frame.reseed(702, keeping: [.camera, .sky])
        #expect(frame.cameraSeed == 0 && frame.skySeed == SceneRecipe.seeds.upperBound && frame.subjectSeed == 702)
        frame.reseed(703, keeping: [.subject])
        #expect(frame.cameraSeed == 703 && frame.skySeed == 703 && frame.subjectSeed == 702)
        frame.reseed(704, keeping: [])
        #expect(frame.cameraSeed == 704 && frame.skySeed == 704 && frame.subjectSeed == 704)
        #expect(frame.details.form == .steep && frame.details.meteors)
    }

    @Test func everyFormAndSkyCanBeShared() throws {
        for subject in Subject.allCases {
            for form in subject.forms {
                for sky in SkyStyle.allCases {
                    var frame = sample(subject)
                    frame.recipe.details.form = form
                    frame.recipe.details.sky = sky
                    let data = try RecipeDocument.encodePin(frame)
                    guard case .pins(let shots) = try RecipeDocument.decode(data) else {
                        Issue.record("Expected one portable pin")
                        return
                    }
                    #expect(shots == [frame])
                    #expect(try frame.request(.still).validated().layers == frame.recipe.layers)
                }
            }
        }
        let data = try RecipeDocument.encodePin(sample())
        let text = String(decoding: data, as: UTF8.self)
        for (before, after) in [("steep", "jets"), ("nebula", "unknown"),
                                ("\"camera_seed\":0", "\"camera_seed\":-1"), ("\"amount\":1", "\"amount\":2"),
                                ("\"recipe_version\":2", "\"recipe_version\":3")] {
            #expect(text.contains(before))
            let changed = Data(text.replacingOccurrences(of: before, with: after).utf8)
            #expect(throws: (any Error).self) { try RecipeDocument.decode(changed) }
        }
        var old = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        old["recipe_version"] = 1
        old.removeValue(forKey: "layers")
        let invalid = try JSONSerialization.data(withJSONObject: old)
        #expect(throws: (any Error).self) { try RecipeDocument.decode(invalid) }
        var request = sample().request(.still)
        request.art = nil
        #expect(throws: RenderRequest.ValidationError.self) { try request.validated() }
    }

    @Test @MainActor func auditionBranchUndoAndReverse() throws {
        let studio = Studio()
        let base = sample()
        studio.open(base)
        studio.moreVariations()
        let first = studio.variants
        let one = try #require(first.first)
        studio.selectVariation(one)
        #expect(studio.variantBase == base && studio.variants == first && studio.current == one)
        studio.selectVariation(base)
        #expect(studio.current == base)
        studio.selectVariation(one)
        studio.moreVariations()
        #expect(studio.variantBase == one && studio.variants != first)
        #expect(studio.canGoBack)
        studio.previousVariations()
        #expect(studio.current == one && studio.variantBase == base && studio.variants == first)
        #expect(!studio.canGoBack)
        studio.moreVariations()
        studio.toggleLock(.sky)
        #expect(!studio.canGoBack)
        #expect(studio.variants.allSatisfy { $0.recipe.skySeed == one.recipe.skySeed })
        studio.saveComposition()
        studio.reverseLoop()
        #expect(studio.current.recipe.details.reverse != one.recipe.details.reverse)
        #expect(studio.current.recipe.art.phase == 1 - one.recipe.art.phase)
        #expect(studio.library.pins == [one])
        studio.undo()
        #expect(studio.current == one)
        studio.undo()
        #expect(studio.current == base)
        for lock in VariationLock.allCases where !studio.variationOptions.locked.contains(lock) { studio.toggleLock(lock) }
        studio.roll()
        #expect(studio.current == base && studio.variants.isEmpty)
    }

    @Test @MainActor func enterSeedAndKeepLockedLayersThroughRepeatedRolls() {
        let studio = Studio()
        let base = sample()
        studio.open(base)
        studio.toggleLock(.subject)
        for seed in [562, 0, SceneRecipe.seeds.upperBound] {
            studio.roll(seed)
            let frame = studio.current.recipe
            #expect(frame.seed == seed && frame.skySeed == seed)
            #expect(frame.subjectSeed == base.recipe.subjectSeed && frame.cameraSeed == base.recipe.cameraSeed)
            #expect(frame.art == base.recipe.art && frame.preset == base.recipe.preset)
        }
        studio.undo()
        #expect(studio.current.recipe.skySeed == 0)
    }

    @Test @MainActor func compareToParentAndReverseWithoutJumpingTheReference() throws {
        let studio = Studio()
        studio.pin(.opening(.neutronStar))
        let parent = sample()
        studio.open(parent)
        studio.moreVariations()
        let child = try #require(studio.variants.first)
        studio.selectVariation(child)
        studio.navigate(to: .compare)
        #expect(studio.referenceFrame == parent)
        studio.step(1)
        let reference = studio.referenceFrame
        let phase = studio.current.recipe.art.phase
        studio.reverseLoop()
        #expect(!studio.playback.isPlaying)
        #expect(studio.current.recipe.art.phase == 1 - phase)
        #expect(abs(studio.referenceFrame.recipe.art.phase - reference.recipe.art.phase) < 1e-12)
        studio.undo()
        #expect(studio.current.recipe.art.phase == phase)
        #expect(abs(studio.referenceFrame.recipe.art.phase - reference.recipe.art.phase) < 1e-12)
        studio.playPause()
        studio.reverseLoop()
        #expect(studio.playback.isPlaying)
        studio.pause()
        let explicit = Composition.opening(.wormhole)
        studio.setReference(explicit)
        studio.navigate(to: .canvas)
        studio.navigate(to: .compare)
        #expect(studio.referenceFrame == explicit)
    }

    @Test @MainActor func browseFeaturedWithoutEditingAndUndoSelection() throws {
        let studio = Studio()
        let base = sample()
        studio.open(base)
        studio.showFeatured()
        #expect(studio.current == base && studio.showingFeatured && studio.escapeTarget == .scenes)
        #expect(Set(Featured.all.map(\.recipe.subject)) == Set(Subject.allCases))
        for study in Featured.all {
            let frame = study.frame(on: studio.current)
            #expect(frame.isValid && frame.size == base.size && frame.seconds == base.seconds)
            #expect(frame.sourceFPS == base.sourceFPS && frame.recipe != study.recipe)
            #expect(frame.recipe.seed == study.recipe.seed && frame.recipe.layers == study.recipe.layers)
            #expect(frame.recipe.art.phase == study.recipe.art.phase)
            #expect(study.frame(on: Composition()).recipe == study.recipe)
            studio.chooseFeatured(frame)
            #expect(studio.current == frame)
            studio.change { $0.size = .landscape }
            #expect(studio.current.recipe == frame.recipe)
            studio.undo()
            #expect(studio.current == frame)
            studio.undo()
            #expect(studio.current == base)
        }
        studio.moreVariations()
        #expect(studio.exploring && !studio.showingFeatured)
        studio.showScenes()
        #expect(!studio.exploring && !studio.showingFeatured && studio.escapeTarget == nil)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["STARFORGE_TEST_METAL"] == "1"))
    @MainActor func focusResizesTheDrawableOnlyUnderOneSizingPolicy() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let view = PreviewSurface(frame: CGRect(x: 0, y: 0, width: 220, height: 380), device: device)
        let budget: CGFloat = 1280 * 720
        view.motionBudget = budget
        #expect(!view.autoResizeDrawable)
        #expect(view.drawableSize == view.preferredDrawableSize)
        view.setFrameSize(CGSize(width: 1200, height: 2200))
        view.layoutSubtreeIfNeeded()
        #expect(!view.autoResizeDrawable)
        #expect(view.drawableSize.width * view.drawableSize.height <= budget + 2000)
        view.motionBudget = nil
        #expect(view.autoResizeDrawable)
        #expect(view.drawableSize == view.preferredDrawableSize)
    }

    @Test @MainActor func expensiveShotsOnlyScaleDuringMotion() {
        let native = CGSize(width: 1800, height: 3200)
        for subject in Subject.allCases {
            let budget = PreviewSurface.budget(for: sample(subject).recipe)
            let size = PreviewSurface.resolution(native, interactive: true, budget: budget)
            #expect(size.width * size.height <= budget + 2000)
            #expect(abs(size.width / size.height - 9.0 / 16.0) < 0.001)
            #expect(PreviewSurface.resolution(native, interactive: false, budget: budget) == native)
        }
    }

    @Test func libraryUpgradeLeavesVersionOneUntouched() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = root.appendingPathComponent("Canvas")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = folder.appendingPathComponent("studio-v1.json")
        var old = StudioLibrary()
        old.remember(.opening(.lensedGalaxy))
        old.pins = [old.active]
        let original = try JSONEncoder().encode(old)
        try original.write(to: file)
        let store = LibraryStore(root: root)
        var library = try await store.load().0
        #expect(library.active == old.active && library.pins == old.pins)
        library.remember(sample())
        library.variationOptions = .init()
        library.variationOptions?.locked = [.sky, .subject]
        library.variationOptions?.level = .wild
        try await store.save(library)
        let reopened = try await LibraryStore(root: root).load().0
        #expect(reopened.active == sample() && reopened.variationOptions == library.variationOptions)
        #expect(try Data(contentsOf: file) == original)
    }
}
