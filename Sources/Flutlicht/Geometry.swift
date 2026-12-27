import SceneKit
import MatchCore

typealias F3 = SIMD3<Float>

func color(_ v: V3, _ a: Double = 1) -> NSColor { NSColor(srgbRed: v.x, green: v.y, blue: v.z, alpha: a) }

func material(_ c: Any, rough: Double = 0.8, metal: Double = 0) -> SCNMaterial {
    let m = SCNMaterial()
    m.lightingModel = .physicallyBased
    m.diffuse.contents = c; m.roughness.contents = rough; m.metalness.contents = metal
    return m
}

/// Sammelt Dreiecke mit Farbe, damit große statische Teile ein einziger Draw-Call bleiben.
struct Mesh {
    var pos: [SCNVector3] = [], nor: [SCNVector3] = [], col: [Float] = [], uv: [CGPoint] = [], idx: [Int32] = []

    mutating func quad(_ a: F3, _ b: F3, _ c: F3, _ d: F3, color k: F3 = F3(1, 1, 1), uv t: [CGPoint] = [.init(x: 0, y: 1), .init(x: 1, y: 1), .init(x: 1, y: 0), .init(x: 0, y: 0)]) {
        let n = SCNVector3(simd_normalize(simd_cross(b - a, d - a))), s = Int32(pos.count)
        for (i, p) in [a, b, c, d].enumerated() {
            pos.append(SCNVector3(p)); nor.append(n); col += [k.x, k.y, k.z, 1]; uv.append(t[i])
        }
        idx += [s, s + 1, s + 2, s, s + 2, s + 3]
    }

    mutating func box(_ lo: F3, _ hi: F3, color k: F3) {
        let p = { (x: Int, y: Int, z: Int) in F3(x == 0 ? lo.x : hi.x, y == 0 ? lo.y : hi.y, z == 0 ? lo.z : hi.z) }
        quad(p(0, 0, 1), p(1, 0, 1), p(1, 1, 1), p(0, 1, 1), color: k)
        quad(p(1, 0, 0), p(0, 0, 0), p(0, 1, 0), p(1, 1, 0), color: k)
        quad(p(1, 0, 1), p(1, 0, 0), p(1, 1, 0), p(1, 1, 1), color: k)
        quad(p(0, 0, 0), p(0, 0, 1), p(0, 1, 1), p(0, 1, 0), color: k)
        quad(p(0, 1, 1), p(1, 1, 1), p(1, 1, 0), p(0, 1, 0), color: k)
    }

    func geometry(_ m: SCNMaterial) -> SCNGeometry {
        let c = SCNGeometrySource(data: col.withUnsafeBufferPointer { Data(buffer: $0) }, semantic: .color, vectorCount: pos.count,
                                  usesFloatComponents: true, componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0, dataStride: 16)
        let g = SCNGeometry(sources: [.init(vertices: pos), .init(normals: nor), c, .init(textureCoordinates: uv)],
                            elements: [.init(indices: idx, primitiveType: .triangles)])
        g.materials = [m]
        return g
    }
}

/// Organische Form aus elliptischen Querschnitten (Höhe, Radius x, Radius z, Versatz z).
func loft(_ rings: [(y: Float, rx: Float, rz: Float, oz: Float)], segments n: Int = 20) -> SCNGeometry {
    var pos: [SCNVector3] = [], nor: [SCNVector3] = [], uv: [CGPoint] = [], idx: [Int32] = []
    let lo = rings.map(\.y).min()!, hi = rings.map(\.y).max()!
    let r = [(y: rings[0].y, rx: Float(0.001), rz: Float(0.001), oz: rings[0].oz)] + rings
        + [(y: rings.last!.y, rx: Float(0.001), rz: Float(0.001), oz: rings.last!.oz)]
    for (k, q) in r.enumerated() {
        let a = r[max(k - 1, 0)], b = r[min(k + 1, r.count - 1)]
        let slope = (b.rx - a.rx) / (abs(b.y - a.y) < 1e-4 ? 1e-4 : b.y - a.y)
        for i in 0...n {
            let t = Float(i) / Float(n) * 2 * .pi
            // Textur: u 0,75 = vorn, u 0,25 = hinten; v 0 = oben
            uv.append(CGPoint(x: 1 - Double(i) / Double(n), y: Double((hi - q.y) / (hi - lo))))
            pos.append(SCNVector3(cos(t) * q.rx, q.y, sin(t) * q.rz + q.oz))
            nor.append(SCNVector3(simd_normalize(F3(cos(t) / max(q.rx, 0.01), -max(-3, min(3, slope)) / max((q.rx + q.rz) / 2, 0.01), sin(t) / max(q.rz, 0.01)))))
        }
    }
    let up = r.last!.y > r[0].y
    for k in 0..<r.count - 1 {
        for i in 0..<n {
            let a = Int32(k * (n + 1) + i), b = a + 1, c = a + Int32(n + 1), d = c + 1
            idx += up ? [a, c, b, b, c, d] : [a, b, c, b, d, c]
        }
    }
    return SCNGeometry(sources: [.init(vertices: pos), .init(normals: nor), .init(textureCoordinates: uv)], elements: [.init(indices: idx, primitiveType: .triangles)])
}

/// Zeichnet eine Textur mit CoreGraphics (Ursprung unten links).
func paint(_ w: Int, _ h: Int, _ draw: (CGContext) -> Void) -> CGImage {
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    draw(c)
    return c.makeImage()!
}

func drawText(_ c: CGContext, _ s: String, in r: CGRect, size: CGFloat, color k: NSColor, weight: NSFont.Weight = .black) {
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    let a = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: k])
    let b = a.size()
    a.draw(at: CGPoint(x: r.midX - b.width / 2, y: r.midY - b.height / 2))
    NSGraphicsContext.restoreGraphicsState()
}
