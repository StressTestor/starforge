import StarforgeCore

/// A small set of starting frames chosen from rendered studies. Applying one
/// changes the artwork but keeps the artist's output dimensions and time base.
struct Featured: Sendable {
    let name: String
    let recipe: SceneRecipe
    private let portrait: SceneRecipe
    private typealias Framing = (angle: Double, zoom: Double, x: Double, y: Double)

    func frame(on canvas: Composition) -> Composition {
        var result = canvas
        // Choose framing only when applying a Featured shot. Resizing the
        // canvas later keeps the artist’s camera settings.
        result.recipe = canvas.size.width < canvas.size.height ? portrait : recipe
        return result
    }

    private init(_ name: String, _ subject: Subject, _ form: SceneForm, _ preset: Preset, _ sky: SkyStyle,
                 seed: Int, angle: Double, exposure: Double, zoom: Double, x: Double, y: Double,
                 amount: Double, phase: Double, meteors: Bool = false, reverse: Bool = false,
                 portrait: Framing) {
        self.name = name
        var recipe = SceneRecipe(subject: subject, seed: seed, preset: preset)
        recipe.art.angle = angle
        recipe.art.exposure = exposure
        recipe.art.zoom = zoom
        recipe.art.panX = x
        recipe.art.panY = y
        recipe.art.phase = phase
        recipe.details.cameraSeed = 260613
        recipe.details.form = form
        recipe.details.sky = sky
        recipe.details.amount = amount
        recipe.details.meteors = meteors
        recipe.details.reverse = reverse
        self.recipe = recipe
        recipe.art.angle = portrait.angle
        recipe.art.zoom = portrait.zoom
        recipe.art.panX = portrait.x
        recipe.art.panY = portrait.y
        self.portrait = recipe
    }

    static let all: [Self] = [
        Self("Undertow", .blackHole, .warped, .deepField, .starRiver,
             seed: 98144, angle: -18, exposure: 0.08, zoom: 0.85, x: -0.09, y: 0.08, amount: 0.2, phase: 0.19, reverse: true,
             portrait: (43, 0.92, 0, -0.14)),
        Self("Heartbeat", .neutronStar, .magnetar, .neonCollapse, .nebula,
             seed: 260613, angle: 19, exposure: -0.33, zoom: 1.14, x: 0.14, y: -0.09, amount: 0.12, phase: 0.88, meteors: true,
             portrait: (32, 1.3, -0.02, -0.085)),
        Self("First Fire", .lensedGalaxy, .arcs, .eventHorizon, .original,
             seed: 530994, angle: -23, exposure: 0.24, zoom: 1.24, x: -0.04, y: 0.02, amount: 0.2, phase: 0.38, reverse: true,
             portrait: (27, 1.29, 0, -0.09)),
        Self("Low Tide", .wormhole, .twin, .coldSingularity, .aurora,
             seed: 10270, angle: 17, exposure: 0.1, zoom: 1.11, x: 0.07, y: -0.13, amount: 0.1, phase: 0.65, meteors: true,
             portrait: (3, 1.16, 0, -0.05)),
        Self("Cassini", .ringedPlanet, .steep, .eventHorizon, .nebula,
             seed: 260613, angle: -6, exposure: -0.31, zoom: 0.9, x: -0.095, y: 0.01, amount: -0.1, phase: 0.58, meteors: true,
             portrait: (-53, 1.16, -0.025, -0.13)),
        Self("Duet", .binaryStars, .surge, .neonCollapse, .nebula,
             seed: 68369, angle: 14, exposure: -0.4, zoom: 0.83, x: 0.03, y: 0.016, amount: 0.41, phase: 0.26,
             portrait: (42, 1.23, 0.045, -0.115)),
        Self("Sea Glass", .supernova, .torn, .eventHorizon, .original,
             seed: 6174, angle: -16, exposure: 0.48, zoom: 1.04, x: -0.065, y: 0.023, amount: 0.03, phase: 0.28, reverse: true,
             portrait: (43, 1.13, -0.045, -0.11)),
        Self("Nightfall", .comet, .split, .coldSingularity, .nebula,
             seed: 849125, angle: -4, exposure: 0.13, zoom: 1.02, x: 0.06, y: -0.05, amount: 0.19, phase: 0.7, meteors: true,
             portrait: (42, 1.27, 0.08, -0.05)),
        Self("Ember", .eclipse, .original, .solarWound, .original,
             seed: 260613, angle: -30, exposure: -0.13, zoom: 1.17, x: -0.11, y: -0.05, amount: 0.58, phase: 0.45,
             portrait: (-24, 1.21, 0, -0.1)),
    ]
}
