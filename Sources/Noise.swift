import Foundation

struct PerlinNoise {
    private let perm: [Int]

    init(seed: Int = 42) {
        var p = Array(0..<256)
        var rng = seed
        for i in stride(from: 255, through: 1, by: -1) {
            rng = (rng &* 1103515245 &+ 12345) & 0x7fffffff
            let j = rng % (i + 1)
            p.swapAt(i, j)
        }
        self.perm = p + p
    }

    /// Returns value in [-1, 1]
    func noise(_ x: Double) -> Double {
        let xi = Int(floor(x)) & 255
        let xf = x - floor(x)
        let u = xf * xf * xf * (xf * (xf * 6 - 15) + 10)

        let a = perm[xi]
        let b = perm[xi + 1]
        let ga = (a & 1 == 0) ? xf : -xf
        let gb = (b & 1 == 0) ? (xf - 1) : -(xf - 1)

        return ga + u * (gb - ga)
    }

    /// Layered noise for more organic feel, returns [-1, 1]
    func fbm(_ x: Double, octaves: Int = 3) -> Double {
        var value = 0.0
        var amplitude = 1.0
        var frequency = 1.0
        var maxAmp = 0.0

        for _ in 0..<octaves {
            value += noise(x * frequency) * amplitude
            maxAmp += amplitude
            amplitude *= 0.5
            frequency *= 2.0
        }

        return value / maxAmp
    }
}
