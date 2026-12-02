import AppKit
import CoreGraphics
import SwiftUI

/// Color palette for crisp retro pixel art sprites.
enum PixelPalette {
    static let map: [Character: (UInt8, UInt8, UInt8, UInt8)] = [
        ".": (0, 0, 0, 0),            // Transparent
        "k": (24, 20, 37, 255),       // Deep ink outline / eyes / nose
        "w": (255, 253, 248, 255),    // Crisp snow white
        "m": (252, 240, 212, 255),    // Soft 20% creamy white (Pomeranian blend)
        "c": (238, 216, 176, 255),    // Warm cream shadow
        "p": (255, 162, 185, 255),    // Pastel pink (blush / nose / inner ears)
        "P": (235, 92, 134, 255),     // Deep rose pink (hearts)
        "o": (255, 158, 72, 255),     // Ginger orange (Orange Cat)
        "O": (208, 98, 34, 255),      // Tabby stripe orange
        "t": (228, 152, 78, 255),     // Shiba tan-sesame
        "T": (178, 102, 42, 255),     // Shiba deep sesame
        "f": (74, 80, 96, 255),       // Felis catus slate charcoal
        "F": (44, 48, 60, 255),       // Felis catus deep charcoal
        "e": (118, 226, 136, 255),    // Emerald cat eye
        "g": (132, 226, 150, 255),    // Mint green
        "y": (255, 224, 102, 255),    // Starlight yellow
        "Y": (240, 172, 54, 255),     // Golden amber
        "b": (132, 212, 255, 255),    // Soap bubble / sky blue
        "B": (74, 154, 232, 255),     // Deep bubble blue
        "d": (140, 92, 62, 255),      // Brown (poop)
        "D": (96, 58, 38, 255),       // Dark brown
        "r": (255, 94, 108, 255),     // Berry red
        "s": (192, 202, 218, 255),    // Silver gray
        "n": (54, 62, 82, 255),       // Nori / dark slate
    ]
}

/// Renders string-grid pixel art into cached CGImages with nearest-neighbor clarity.
/// Supports subtle silvering/aging for Senior pets (Lv 16 -> 30).
@MainActor
final class PixelSpriteCache {
    static let shared = PixelSpriteCache()
    private var cache: [String: CGImage] = [:]

    func image(for key: String, rows: [String], agingLevel: Int = 0) -> CGImage? {
        let cacheKey = agingLevel > 0 ? "\(key)_age\(agingLevel)" : key
        if let existing = cache[cacheKey] {
            return existing
        }
        let height = rows.count
        guard height > 0 else { return nil }
        let width = rows[0].count
        guard width > 0 else { return nil }

        // agingLevel: 0 (normal) ... 3 (distinguished silver senior)
        let silverMix: Double = Double(agingLevel) * 0.14

        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for (y, row) in rows.enumerated() {
            for (x, ch) in row.enumerated() where x < width {
                var rgba = PixelPalette.map[ch] ?? (0, 0, 0, 0)

                // Apply gentle silver frosting to fur pixels as pet grows old (Lv 16+)
                if agingLevel > 0 && rgba.3 > 0 && ch != "k" && ch != "p" && ch != "e" {
                    // Extra gentle frosting around head/muzzle on the right side
                    let faceBoost = (y >= 3 && y <= 8 && x >= 13 && x <= 20) ? 0.14 : 0.0
                    let t = min(0.58, silverMix + faceBoost)
                    let r = Double(rgba.0) * (1.0 - t) + 226.0 * t
                    let g = Double(rgba.1) * (1.0 - t) + 228.0 * t
                    let b = Double(rgba.2) * (1.0 - t) + 235.0 * t
                    rgba = (UInt8(min(255, r)), UInt8(min(255, g)), UInt8(min(255, b)), rgba.3)
                }

                let idx = (y * width + x) * 4
                pixels[idx] = rgba.0
                pixels[idx + 1] = rgba.1
                pixels[idx + 2] = rgba.2
                pixels[idx + 3] = rgba.3
            }
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        guard let cgImage = CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo,
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        ) else { return nil }

        cache[cacheKey] = cgImage
        return cgImage
    }
}

/// SwiftUI view that displays a crisp pixel art sprite scaled with nearest-neighbor precision.
struct PixelSpriteView: View {
    let key: String
    let rows: [String]
    let pixelSize: CGFloat
    var flipped: Bool = false
    var agingLevel: Int = 0

    var body: some View {
        let width = CGFloat(rows.first?.count ?? 0) * pixelSize
        let height = CGFloat(rows.count) * pixelSize

        Group {
            if let cgImage = PixelSpriteCache.shared.image(for: key, rows: rows, agingLevel: agingLevel) {
                Image(decorative: cgImage, scale: 1.0)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: width, height: height)
                    .scaleEffect(x: flipped ? -1 : 1, y: 1)
            } else {
                Color.clear.frame(width: width, height: height)
            }
        }
    }
}

/// Hand-crafted 2D side-view quadruped pixel art sprites (22x16, facing right) + 8x8 UI icons.
enum PixelSprites {

    static func petSprite(species: PetSpecies, state: String) -> (String, [String]) {
        let key = "\(species.rawValue)_\(state)"
        switch (species, state) {
        // Orange Cat
        case (.orangeCat, "idle1"): return (key, orangeCatWalk1)
        case (.orangeCat, "idle2"): return (key, orangeCatWalk2)
        case (.orangeCat, "front"): return (key, orangeCatFront)
        case (.orangeCat, "happy"): return (key, orangeCatHappy)
        case (.orangeCat, "sleep"): return (key, orangeCatSleep)

        // 20% Creamy-White Pomeranian
        case (.pomeranian, "idle1"): return (key, pomWalk1)
        case (.pomeranian, "idle2"): return (key, pomWalk2)
        case (.pomeranian, "front"): return (key, pomFront)
        case (.pomeranian, "happy"): return (key, pomHappy)
        case (.pomeranian, "sleep"): return (key, pomSleep)

        // Shiba Inu
        case (.shibaInu, "idle1"): return (key, shibaWalk1)
        case (.shibaInu, "idle2"): return (key, shibaWalk2)
        case (.shibaInu, "front"): return (key, shibaFront)
        case (.shibaInu, "happy"): return (key, shibaHappy)
        case (.shibaInu, "sleep"): return (key, shibaSleep)

        // Felis catus
        case (.felisCatus, "idle1"): return (key, felisWalk1)
        case (.felisCatus, "idle2"): return (key, felisWalk2)
        case (.felisCatus, "front"): return (key, felisFront)
        case (.felisCatus, "happy"): return (key, felisHappy)
        case (.felisCatus, "sleep"): return (key, felisSleep)

        default: return ("shiba_idle1", shibaWalk1)
        }
    }

    // MARK: - 1. Orange Cat (22x16 side-view quadruped, ginger tabby with tall curved tail)

    static let orangeCatWalk1: [String] = [
        "......................",
        "..kk..........k...k...",
        ".koOk........kok.kok..",
        ".kOk.........kopOkpok.",
        "..kok.......koOooooook",
        "...kok......kooooookok",
        "...kOk..kkkkkooooooopk",
        "....koOkOoooOooooowwwk",
        "....koooooooooooowwkk.",
        "....koOoooOooooowwk...",
        "....koooooooooowwk....",
        ".....kkwwkk..kkwwk....",
        "....kwwk.kOk.kOk.kwwk.",
        "....kkk..kkk.kkk..kkk.",
        "......................",
        "......................",
    ]

    static let orangeCatWalk2: [String] = [
        "......................",
        "...kk.................",
        "..koOk........k...k...",
        "..kOk........kok.kok..",
        "...kok.......kopOkpok.",
        "...kOk......koOooooook",
        "....kok.kkkkkooooookok",
        "....koOkOoooOooooooopk",
        "....koooooooooooowwwwk",
        "....koOoooOooooowwkkk.",
        "....koooooooooowwk....",
        ".....kkwwkk..kkwwk....",
        ".....kOk.kwwkkwwk.kOk.",
        ".....kkk..kkkkkk..kkk.",
        "......................",
        "......................",
    ]

    static let orangeCatHappy: [String] = [
        "..kk..........k...k...",
        ".koOk........kok.kok..",
        ".kOk.........kopOkpok.",
        "..kok.......koOooooook",
        "...kok......koooookkok",
        "...kOk..kkkkkooooooopk",
        "....koOkOoooOooooowwwk",
        "....koooooooooooowwkk.",
        "....koOoooOooooowwk...",
        ".....kkwwkk..kkwwk....",
        "....kwwk........kwwk..",
        "....kkk..........kkk..",
        "......................",
        "......................",
        "......................",
        "......................",
    ]

    static let orangeCatSleep: [String] = [
        "......................",
        "......................",
        "......................",
        "......................",
        "......................",
        "......................",
        "..........k...k.......",
        "....kkkkkkok.kok......",
        "...kOoooOoopOkpok.....",
        "..kooooooooooooook....",
        "..koOoooOoooookkok....",
        "..kkoooooooowwwppk....",
        "...kOooooOowwwwwkk....",
        "....kkkkkkkkkkkkk.....",
        "......................",
        "......................",
    ]

    // MARK: - 2. 20% Creamy-White Pomeranian (22x16 side-view, fluffy cloud coat + curled plume tail)

    static let pomWalk1: [String] = [
        "......................",
        "......................",
        ".....kkk......k..k....",
        "....kwwmk....kwkkwk...",
        "...kwmwwwk..kwwmmwwk..",
        "...kwwwwmk.kwwwwwwwwk.",
        "....kwwmkkkwwwwwwkwwk.",
        "...kkwwwwwwwwmwwwwwwkk",
        "..kwwmwwwwwwwwwmwwwpwk",
        "..kwwwwwwwwwwwwwwwkkk.",
        "...kwwmwwwwwwwwmwwk...",
        "....kkccwwwwwwcckk....",
        ".....kwwk.kcck.kwwk...",
        ".....kkk..kkk..kkk....",
        "......................",
        "......................",
    ]

    static let pomWalk2: [String] = [
        "......................",
        "......................",
        "......................",
        ".....kkk......k..k....",
        "....kwwmk....kwkkwk...",
        "...kwmwwwk..kwwmmwwk..",
        "...kwwwwmk.kwwwwwwwwk.",
        "...kkwwmkkkwwwwwwkwwk.",
        "..kwwmwwwwwwwmwwwwwwkk",
        "..kwwwwwwwwwwwwmwwwpwk",
        "...kwwmwwwwwwwwwwwkkk.",
        "....kkccwwwwwwcckk....",
        "......kcckkwwkkcck....",
        "......kkk.kkk.kkk.....",
        "......................",
        "......................",
    ]

    static let pomHappy: [String] = [
        "......................",
        ".....kkk......k..k....",
        "....kwwmk....kwkkwk...",
        "...kwmwwwk..kwwmmwwk..",
        "...kwwwwmk.kwwwwwwwwk.",
        "....kwwmkkkwwwwwkkwwk.",
        "...kkwwwwwwwwmwwwpwwkk",
        "..kwwmwwwwwwwwwmwwwpwk",
        "..kwwwwwwwwwwwwwwwkkk.",
        "...kkccwwwwwwwwcckk...",
        "....kwwk........kwwk..",
        "....kkk..........kkk..",
        "......................",
        "......................",
        "......................",
        "......................",
    ]

    static let pomSleep: [String] = [
        "......................",
        "......................",
        "......................",
        "......................",
        "......................",
        "......................",
        "...........k..k.......",
        "....kkkkkkkwkkwk......",
        "...kwwmwwwwmmwwwk.....",
        "..kwwwwwwwwwwwwwwk....",
        "..kwwmwwwwwwwkkwwk....",
        "..kwwwwwwwwwmwwppk....",
        "...kccwwwwwwwwcckk....",
        "....kkkkkkkkkkkkk.....",
        "......................",
        "......................",
    ]

    // MARK: - 3. Shiba Inu (22x16 side-view, fox-like snout, urajiro cream cheeks/belly, curled donut tail)

    static let shibaWalk1: [String] = [
        "......................",
        "..............k...k...",
        "....kkk......ktk.ktk..",
        "...kttwk....ktctktctk.",
        "...ktkttk...kttttttttk",
        "...kttttk..ktttttkttwk",
        "....ktttkkktttttttwwkk",
        "....kttttttttttttwwwk.",
        "....ktttttttttttwwwwk.",
        "....ktTtttttttwwwwwk..",
        ".....ktwwwwwwwwwwwk...",
        ".....kkwwkk..kkwwkk...",
        "....kwwk.kTk.kTk.kwwk.",
        "....kkk..kkk.kkk..kkk.",
        "......................",
        "......................",
    ]

    static let shibaWalk2: [String] = [
        "......................",
        "......................",
        "....kkk.......k...k...",
        "...kttwk.....ktk.ktk..",
        "...ktkttk...ktctktctk.",
        "...kttttk...kttttttttk",
        "....ktttkkkktttttkttwk",
        "....ktttttttttttttwwkk",
        "....kttttttttttttwwwk.",
        "....ktTtttttttwwwwwwk.",
        ".....ktwwwwwwwwwwwkk..",
        ".....kkwwkk..kkwwkk...",
        ".....kTk.kwwkkwwk.kTk.",
        ".....kkk..kkkkkk..kkk.",
        "......................",
        "......................",
    ]

    static let shibaHappy: [String] = [
        "..............k...k...",
        "....kkk......ktk.ktk..",
        "...kttwk....ktctktctk.",
        "...ktkttk...kttttttttk",
        "...kttttk..kttttttwttk",
        "....ktttkkkttttttkkttk",
        "....kttttttttttttpwkkk",
        "....ktTtttttttwwwwwwkk",
        ".....ktwwwwwwwwwwwkk..",
        ".....kkwwkk..kkwwkk...",
        "....kwwk........kwwk..",
        "....kkk..........kkk..",
        "......................",
        "......................",
        "......................",
        "......................",
    ]

    static let shibaSleep: [String] = [
        "......................",
        "......................",
        "......................",
        "......................",
        "......................",
        "......................",
        "..........k...k.......",
        "....kkkkkktk.ktk......",
        "...kttttttctktctk.....",
        "..kttttttttttttttk....",
        "..ktTttttttttkkttk....",
        "..kkttttttwwwwwppk....",
        "...kTTttwwwwwwwwkk....",
        "....kkkkkkkkkkkkk.....",
        "......................",
        "......................",
    ]

    // MARK: - 4. Felis catus (22x16 side-view sleek tuxedo domestic cat, emerald eye, tall tail)

    static let felisWalk1: [String] = [
        "......................",
        "..kk..........k...k...",
        ".kffk........kfk.kfk..",
        ".kFk.........kfpFkpfk.",
        "..kfk.......kffffffffk",
        "...kfk......kfffffeffk",
        "...kFk..kkkkkfffffffpk",
        "....kffFffffffffffwwwk",
        "....kffffffffffffwwkk.",
        "....kFffffffffffwwk...",
        "....kffffffffffwwk....",
        ".....kkwwkk..kkwwk....",
        "....kwwk.kFk.kFk.kwwk.",
        "....kkk..kkk.kkk..kkk.",
        "......................",
        "......................",
    ]

    static let felisWalk2: [String] = [
        "......................",
        "...kk.................",
        "..kffk........k...k...",
        "..kFk........kfk.kfk..",
        "...kfk.......kfpFkpfk.",
        "...kFk......kffffffffk",
        "....kfk.kkkkkfffffeffk",
        "....kffFffffffffffffpk",
        "....kffffffffffffwwwwk",
        "....kFffffffffffwwkkk.",
        "....kffffffffffwwk....",
        ".....kkwwkk..kkwwk....",
        ".....kFk.kwwkkwwk.kFk.",
        ".....kkk..kkkkkk..kkk.",
        "......................",
        "......................",
    ]

    static let felisHappy: [String] = [
        "..kk..........k...k...",
        ".kffk........kfk.kfk..",
        ".kFk.........kfpFkpfk.",
        "..kfk.......kffffffffk",
        "...kfk......kffffkkffk",
        "...kFk..kkkkkfffffffpk",
        "....kffFffffffffffwwwk",
        "....kffffffffffffwwkk.",
        "....kFffffffffffwwk...",
        ".....kkwwkk..kkwwk....",
        "....kwwk........kwwk..",
        "....kkk..........kkk..",
        "......................",
        "......................",
        "......................",
        "......................",
    ]

    static let felisSleep: [String] = [
        "......................",
        "......................",
        "......................",
        "......................",
        "......................",
        "......................",
        "..........k...k.......",
        "....kkkkkkfk.kfk......",
        "...kFfffffpfFkpfk.....",
        "..kffffffffffffffk....",
        "..kFfffffffffkkffk....",
        "..kkfffffffwwwwppk....",
        "...kFFfffwwwwwwwkk....",
        "....kkkkkkkkkkkkk.....",
        "......................",
        "......................",
    ]

    // MARK: - Front-Facing Sitting Poses (22x16, facing the user!)

    static let orangeCatFront: [String] = [
        "......................",
        "......kk......kk......",
        ".....kokk....kkok.....",
        ".....kopOkkkkOpok.....",
        ".....koooOkkOookk.....",
        "....kooooooooooook....",
        "....koOkoooooookOk....",
        "....koooowppwooook....",
        ".....kowwwwwwwwok.....",
        "....kk.kOwwwwOk.......",
        "...koOk.kwwwwk........",
        "...kOk.kowwwwok.......",
        "....koOkkwwkkwwk......",
        ".....kkkwwkkwwkk......",
        ".......kkkkkkkk.......",
        "......................",
    ]

    static let pomFront: [String] = [
        "......................",
        "......................",
        "......kk......kk......",
        ".....kwwk....kwwk.....",
        ".....kwmwkkkkwmwk.....",
        "....kwwmwwwwwwmwwk....",
        "...kwwwwkwwwwkwwwwk...",
        "...kwwmwwwkkwwwmwwk...",
        "...kwwwwwwppwwwwwwk...",
        "....kwwmwwwwwwmwwk....",
        "....kwwwwwwwwwwwwk....",
        "....kccwwmwwmwwcck....",
        ".....kkwwk..kwwkk.....",
        "......kwwk..kwwk......",
        "......kkkk..kkkk......",
        "......................",
    ]

    static let shibaFront: [String] = [
        "......................",
        "......kk......kk......",
        ".....ktkk....kktk.....",
        ".....ktctkkkktctk.....",
        "....kttttttttttttk....",
        "....kttwttttttwttk....",
        "....kttkttttttkttk....",
        "....kwwtttkktttwwk....",
        "....kwwwwwppwwwwwk....",
        ".....kwwwwwwwwwwk.....",
        "...kk.ktwwwwwwtk......",
        "...ktk.ktwwwwtk.......",
        "....kTtkkwwkkwwk......",
        ".....kkkwwkkwwkk......",
        ".......kkkkkkkk.......",
        "......................",
    ]

    static let felisFront: [String] = [
        "......................",
        "......kk......kk......",
        ".....kfkk....kkfk.....",
        ".....kfpFkkkkFpfk.....",
        "....kffffffffffffk....",
        "....kffffffffffffk....",
        "....kffekffffkeffk....",
        "....kffffwppwffffk....",
        ".....kffwwwwwwffk.....",
        "....kk.kFwwwwFk.......",
        "...kffk.kwwwwk........",
        "...kFk.kffwwwffk......",
        "....kFfkwwkkwwkk......",
        ".....kkwwkkwwkk.......",
        ".......kkkkkkkk.......",
        "......................",
    ]

    // MARK: - Pixel-Art Love Emotion Speech Bubble (13x11)

    static let loveBubbleIcon: [String] = [
        "..kkkkkkkkk..",
        ".kwwwwwwwwwk.",
        "kwwPPwwwPPwwk",
        "kwPppPwPppPwk",
        "kwPPPPPPPPPwk",
        "kwwPPPPPPPwwk",
        "kwwwPPPPPwwwk",
        ".kwwwwPwwwwk.",
        "..kkkkwkkkk..",
        ".....kwk.....",
        "......k......",
    ]

    // MARK: - Celestial & Sky Pixel Sprites (Sun, Moon, Cloud)

    static let sunIcon: [String] = [
        "....y.....",
        ".y..Y..y..",
        "..yYYYYy..",
        "..YyyyyY..",
        "yYYywwyYYy",
        "..YyyyyY..",
        "..yYYYYy..",
        ".y..Y..y..",
        "....y.....",
        "..........",
    ]

    static let crescentMoonIcon: [String] = [
        "....yyyy..",
        "..yywwY...",
        ".ywwy.....",
        ".ywy......",
        ".ywy......",
        ".ywwy.....",
        "..yywwY...",
        "....yyyy..",
        "..........",
        "..........",
    ]

    static let cloudIcon: [String] = [
        "....wwww....",
        "..wwwwwwww..",
        ".wwwwwwwwww.",
        "wwwwwwwwwwww",
        ".ssssssssss.",
    ]

    // MARK: - Small Pixel Icons (8x8)

    static let heartIcon: [String] = [
        ".PP..PP.",
        "PppPPppP",
        "PpPPPPPP",
        "PPPPPPPP",
        ".PPPPPP.",
        "..PPPP..",
        "...PP...",
        "........",
    ]

    static let onigiriIcon: [String] = [
        "...kk...",
        "..kwwk..",
        ".kwwwwk.",
        ".kwwwwk.",
        "kwwnnwwk",
        "kwwnnwwk",
        "kccnncck",
        ".kkkkkk.",
    ]

    static let bathIcon: [String] = [
        "..bb..b.",
        ".bwwbbwb",
        "..bb..b.",
        "b....bb.",
        "bwb.bwwb",
        ".b...bb.",
        "..bbbb..",
        "........",
    ]

    static let bubbleIcon: [String] = [
        "..bbbb..",
        ".bwwbbb.",
        "bwbbbbbb",
        "bbbbbbbB",
        "bbbbbbBB",
        ".bbBBBB.",
        "..BBBB..",
        "........",
    ]

    static let starIcon: [String] = [
        "...yy...",
        "...yy...",
        ".yyYYyy.",
        "yyYwwYyy",
        ".yyYYyy.",
        "..y..y..",
        ".y....y.",
        "........",
    ]

    static let moonIcon: [String] = [
        "...yyy..",
        "..yyY...",
        ".yyY....",
        ".yyY....",
        ".yyY....",
        "..yyY...",
        "...yyy..",
        "........",
    ]

    static let poopIcon: [String] = [
        "...dd...",
        "..dddd..",
        ".ddDDdd.",
        ".dddddd.",
        "ddDDDDdd",
        "dDDDDDDd",
        ".kkkkkk.",
        "........",
    ]

    static let sparkleIcon: [String] = [
        "...w....",
        "...y....",
        "..yyy...",
        "wyywyyw.",
        "..yyy...",
        "...y....",
        "...w....",
        "........",
    ]

    static let zzzIcon: [String] = [
        "bbbb....",
        "..b.....",
        ".b..bbb.",
        "bbbb..b.",
        ".....b..",
        "....bbb.",
        "........",
        "........",
    ]

    static let boltIcon: [String] = [
        "....yy..",
        "...yy...",
        "..yy....",
        ".yyyyyy.",
        "...yy...",
        "..yy....",
        ".y......",
        "........",
    ]

    static let gameIcon: [String] = [
        "........",
        ".kkkkkk.",
        "ksskkssk",
        "ksrkksbk",
        "ksskkssk",
        ".kkkkkk.",
        "........",
        "........",
    ]

    static let musicNoteIcon: [String] = [
        "....yyyy",
        "....y..y",
        "....y..y",
        "....y...",
        "..yyy...",
        ".yyyy...",
        "..yy....",
        "........",
    ]

    static let doubleNoteIcon: [String] = [
        "..bbbbbb",
        "..b....b",
        "..b....b",
        "..b....b",
        "bbb..bbb",
        "bbb..bbb",
        ".b....b.",
        "........",
    ]
}
