import StarforgeCore

extension Subject {
    static let shelf: [Subject] = [.blackHole, .neutronStar, .lensedGalaxy, .wormhole, .ringedPlanet,
                                   .binaryStars, .supernova, .comet, .eclipse]

    var name: String { rawValue.replacingOccurrences(of: "-", with: " ").capitalized }

    var shortName: String {
        switch self {
        case .blackHole: "Black hole"
        case .neutronStar: "Pulsar"
        case .lensedGalaxy: "Galaxy"
        case .wormhole: "Wormhole"
        case .ringedPlanet: "Rings"
        case .binaryStars: "Binary"
        case .supernova: "Remnant"
        case .comet: "Comet"
        case .eclipse: "Eclipse"
        }
    }

    var title: String {
        switch self {
        case .blackHole: "Last Light"
        case .neutronStar: "Blue Hour"
        case .lensedGalaxy: "Afterglow"
        case .wormhole: "Elsewhere"
        case .ringedPlanet: "Rings"
        case .binaryStars: "Siphon"
        case .supernova: "Veil"
        case .comet: "Perihelion"
        case .eclipse: "Totality"
        }
    }

    var amountName: String {
        switch self {
        case .blackHole: "Disk opening"
        case .neutronStar: "Star radius"
        case .lensedGalaxy: "Lens radius"
        case .wormhole: "Aperture"
        case .ringedPlanet: "Ring angle"
        case .binaryStars: "Flow width"
        case .supernova: "Shell radius"
        case .comet: "Tail spread"
        case .eclipse: "Sunlight"
        }
    }
}

extension SceneForm {
    var name: String {
        switch self {
        case .original: "Original"
        case .edgeOn: "Edge-on"
        case .openDisk: "Open disk"
        case .cinders: "Cinders"
        case .warped: "Warped"
        case .jets: "Polar jets"
        case .magnetar: "Magnetar"
        case .arcs: "Broken arcs"
        case .twin: "Twin moons"
        case .steep: "Steeper rings"
        case .surge: "Stronger stream"
        case .torn: "Torn shell"
        case .split: "Split tail"
        case .annular: "Annular"
        }
    }
}

extension SkyStyle {
    var name: String {
        switch self {
        case .original: "Starfield"
        case .nebula: "Nebula"
        case .aurora: "Aurora"
        case .starRiver: "Star river"
        }
    }
}

extension VariationLock {
    var subtitle: String {
        switch self {
        case .camera: "Framing, rotation and zoom"
        case .subject: "Form, structure and surface detail"
        case .sky: "Atmosphere, star positions and meteors"
        case .colors: "Palette, exposure and glow"
        case .motion: "Playhead and loop direction"
        }
    }
}

extension SceneRecipe {
    var caption: String {
        let form = details.form
        let label = form == .original ? subject.shortName : form.name
        return label + " · " + preset.name
    }
}
