//
//  ScrollNotchPassthrough.swift
//  Mos
//
//  "Un cran, un pas" : applications qui comptent les crans de molette au lieu des pixels
//  (Blender, League of Legends, clients de cloud gaming / streaming).
//
//  Ces applications ne doivent pas recevoir de défilement lissé : Blender compte un pas par
//  événement reçu, les clients de streaming lisent le champ « lignes ». Un cran découpé en
//  dizaines d'images y devient donc trop rapide, trop lent ou saccadé.
//
//  L'événement d'origine est réécrit en un cran entier et rendu tout de suite au système :
//  pas d'animation, pas de file d'attente, donc ni retard, ni suite après l'arrêt, ni reste
//  de l'ancien sens au moment d'une inversion. L'accélération de macOS est ignorée (elle
//  rend un cran lent minuscule, 0,1 ligne, et un cran rapide énorme).
//

import Cocoa

/// Applications concernées
enum NotchScrollApplication {
    static let bundleIdentifiers: Set<String> = [
        "com.boosteroid.macclient",                    // Boosteroid
        "org.blenderfoundation.blender",               // Blender
        "tv.parsec.www",                               // Parsec
        "com.riotgames.LeagueofLegends.GameClient",    // League of Legends (en partie)
    ]
    /// Un même éditeur publie plusieurs variantes sous ces préfixes
    static let bundleIdentifierPrefixes: [String] = [
        "com.nvidia.gfn",                              // NVIDIA GeForce NOW
        "com.blade.shadow",                            // Shadow PC
        "com.moonlight-stream.",                       // Moonlight
    ]

#if DEBUG
    static var extraBundleIdentifierForTests: String?
#endif

    static func matches(bundleIdentifier: String?) -> Bool {
        guard let id = bundleIdentifier, !id.isEmpty else { return false }
#if DEBUG
        if id == extraBundleIdentifierForTests { return true }
#endif
        return bundleIdentifiers.contains(id) || bundleIdentifierPrefixes.contains { id.hasPrefix($0) }
    }
}

enum ScrollNotchPassthrough {
    /// Points d'une ligne dans un événement de molette classique de macOS
    static let pointsPerLine = 10.0

    /// Lignes envoyées par cran : toujours au moins une, pour qu'un cran ne soit jamais perdu
    static func linesPerNotch(multiplier: Double) -> Int64 {
        guard multiplier.isFinite else { return 1 }
        return Int64(min(max(multiplier.rounded(), 1.0), 100.0))
    }

    /// Réécrit les axes demandés en crans entiers. Un axe non demandé n'est pas modifié.
    /// - Parameter shiftToHorizontal: touche « changer de sens » active, le cran vertical devient horizontal
    static func rewrite(_ scrollEvent: ScrollEvent, vertical: Bool, horizontal: Bool,
                        lines: Int64, shiftToHorizontal: Bool) {
        let y = vertical ? signedLines(scrollEvent.Y.usableValue, lines) : 0
        let x = horizontal ? signedLines(scrollEvent.X.usableValue, lines) : 0
        let event = scrollEvent.event
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 0)
        if shiftToHorizontal && vertical {
            setVertical(event, 0)
            setHorizontal(event, y)
            return
        }
        if vertical { setVertical(event, y) }
        if horizontal { setHorizontal(event, x) }
    }

    private static func signedLines(_ value: Double, _ lines: Int64) -> Int64 {
        if value > 0 { return lines }
        if value < 0 { return -lines }
        return 0
    }

    // Écrire le champ « lignes » recalcule les deux autres : il passe donc en premier.
    private static func setVertical(_ event: CGEvent, _ lines: Int64) {
        event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: lines)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: Double(lines))
        event.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: Double(lines) * pointsPerLine)
    }

    private static func setHorizontal(_ event: CGEvent, _ lines: Int64) {
        event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: lines)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: Double(lines))
        event.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: Double(lines) * pointsPerLine)
    }
}
