import UIKit

/// Bespoke minimalist geometric vector icon kit for N&N Web / Media native UI.
/// Drawn on a normalized 24x24 grid with consistent rounded stroke weights so
/// every dock, edge panel, menu, HUD, and player icon feels cohesive and non-generic.
enum NNIconKind {
    case back
    case forward
    case home
    case menu
    case reload
    case media
    case web
    case cloud
    case chevronRight
    case vpnShield
    case adblockShield
    case nightMoon
    case sunLight
    case incognitoMask
    case historyClock
    case bookmarkRibbon
    case downloadTray
    case starSave
    case userCircle
    case closeX
    case play
    case pause
    case lock
    case unlock
    case aspectExpand
    case rotateArrow
    case pipWindow
    case volumeUp
    case volumeMute
    case speedBolt
    case seekForward
    case seekBackward
    case videoDoc
    case imageDoc
    case fileDoc
}

enum NNIconKit {
    static func image(_ kind: NNIconKind, size: CGFloat = 20, strokeWidth: CGFloat = 1.9) -> UIImage {
        let box = CGSize(width: size, height: size)
        let renderer = UIGraphicsImageRenderer(size: box)
        let img = renderer.image { ctx in
            let cg = ctx.cgContext
            cg.scaleBy(x: size / 24.0, y: size / 24.0)
            UIColor.white.setStroke()
            UIColor.white.setFill()
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            cg.setLineWidth(strokeWidth)

            switch kind {
            case .back:
                stroke(cg) { p in
                    p.move(to: pt(15, 5))
                    p.addLine(to: pt(8, 12))
                    p.addLine(to: pt(15, 19))
                }
            case .forward:
                stroke(cg) { p in
                    p.move(to: pt(9, 5))
                    p.addLine(to: pt(16, 12))
                    p.addLine(to: pt(9, 19))
                }
            case .chevronRight:
                stroke(cg) { p in
                    p.move(to: pt(9.5, 6.5))
                    p.addLine(to: pt(15, 12))
                    p.addLine(to: pt(9.5, 17.5))
                }
            case .home:
                stroke(cg) { p in
                    p.move(to: pt(3.5, 10.8))
                    p.addLine(to: pt(12, 4))
                    p.addLine(to: pt(20.5, 10.8))
                    p.addLine(to: pt(20.5, 18.8))
                    p.addQuadCurve(to: pt(18.5, 20.5), controlPoint: pt(20.5, 20.5))
                    p.addLine(to: pt(5.5, 20.5))
                    p.addQuadCurve(to: pt(3.5, 18.8), controlPoint: pt(3.5, 20.5))
                    p.close()
                    p.move(to: pt(12, 20.5))
                    p.addLine(to: pt(12, 15))
                }
            case .menu:
                stroke(cg) { p in
                    p.move(to: pt(4, 7))
                    p.addLine(to: pt(19, 7))
                    p.move(to: pt(4, 12))
                    p.addLine(to: pt(14, 12))
                    p.move(to: pt(4, 17))
                    p.addLine(to: pt(20, 17))
                }
            case .reload:
                stroke(cg) { p in
                    p.addArc(withCenter: pt(12, 12), radius: 7.2, startAngle: -0.45, endAngle: .pi * 1.45, clockwise: true)
                    p.move(to: pt(16.2, 5.2))
                    p.addLine(to: pt(19.2, 8.2))
                    p.addLine(to: pt(15.2, 8.8))
                }
            case .media:
                let rect = UIBezierPath(roundedRect: CGRect(x: 3, y: 4.5, width: 18, height: 15), cornerRadius: 4)
                rect.lineWidth = strokeWidth
                rect.lineCapStyle = .round
                rect.lineJoinStyle = .round
                rect.stroke()
                fillPoly(cg, [pt(10, 8.8), pt(15.8, 12), pt(10, 15.2)])
            case .web:
                stroke(cg) { p in
                    p.addArc(withCenter: pt(12, 12), radius: 8.5, startAngle: 0, endAngle: .pi * 2, clockwise: true)
                    p.move(to: pt(4.2, 9.2))
                    p.addLine(to: pt(19.8, 9.2))
                    p.move(to: pt(4.2, 14.8))
                    p.addLine(to: pt(19.8, 14.8))
                    p.move(to: pt(12, 3.5))
                    p.addQuadCurve(to: pt(12, 20.5), controlPoint: pt(16, 12))
                    p.move(to: pt(12, 3.5))
                    p.addQuadCurve(to: pt(12, 20.5), controlPoint: pt(8, 12))
                }
            case .cloud:
                stroke(cg) { p in
                    p.move(to: pt(7, 18.5))
                    p.addLine(to: pt(17.2, 18.5))
                    p.addCurve(to: pt(17.8, 10.7), controlPoint1: pt(20.6, 18.5), controlPoint2: pt(21, 11.4))
                    p.addCurve(to: pt(7.4, 9.4), controlPoint1: pt(16.8, 5.2), controlPoint2: pt(8.8, 4.6))
                    p.addCurve(to: pt(7, 18.5), controlPoint1: pt(3.2, 9.8), controlPoint2: pt(3.2, 18.5))
                }
            case .vpnShield:
                stroke(cg) { p in
                    p.move(to: pt(12, 3))
                    p.addLine(to: pt(19, 6))
                    p.addLine(to: pt(19, 11.5))
                    p.addCurve(to: pt(12, 21), controlPoint1: pt(19, 16.2), controlPoint2: pt(15.8, 19.6))
                    p.addCurve(to: pt(5, 11.5), controlPoint1: pt(8.2, 19.6), controlPoint2: pt(5, 16.2))
                    p.addLine(to: pt(5, 6))
                    p.close()
                    p.move(to: pt(9.2, 12.2))
                    p.addLine(to: pt(11.3, 14.3))
                    p.addLine(to: pt(15.2, 10))
                }
            case .adblockShield:
                stroke(cg) { p in
                    p.move(to: pt(12, 3))
                    p.addLine(to: pt(19, 6))
                    p.addLine(to: pt(19, 11.5))
                    p.addCurve(to: pt(12, 21), controlPoint1: pt(19, 16.2), controlPoint2: pt(15.8, 19.6))
                    p.addCurve(to: pt(5, 11.5), controlPoint1: pt(8.2, 19.6), controlPoint2: pt(5, 16.2))
                    p.addLine(to: pt(5, 6))
                    p.close()
                    p.move(to: pt(9, 12))
                    p.addLine(to: pt(15, 12))
                }
            case .nightMoon:
                stroke(cg) { p in
                    p.move(to: pt(19.5, 14.2))
                    p.addCurve(to: pt(9.8, 4.5), controlPoint1: pt(14.2, 15.8), controlPoint2: pt(8.2, 9.8))
                    p.addCurve(to: pt(19.5, 14.2), controlPoint1: pt(4.2, 6.4), controlPoint2: pt(13.8, 22.8))
                }
            case .sunLight:
                stroke(cg) { p in
                    p.addArc(withCenter: pt(12, 12), radius: 4.2, startAngle: 0, endAngle: .pi * 2, clockwise: true)
                    for deg in stride(from: 0.0, to: 360.0, by: 45.0) {
                        let rad = deg * .pi / 180.0
                        p.move(to: pt(12 + cos(rad) * 6.8, 12 + sin(rad) * 6.8))
                        p.addLine(to: pt(12 + cos(rad) * 9.2, 12 + sin(rad) * 9.2))
                    }
                }
            case .incognitoMask:
                stroke(cg) { p in
                    p.move(to: pt(3.5, 11))
                    p.addLine(to: pt(20.5, 11))
                    p.move(to: pt(6.5, 11))
                    p.addLine(to: pt(8.2, 5.2))
                    p.addLine(to: pt(15.8, 5.2))
                    p.addLine(to: pt(17.5, 11))
                    p.addArc(withCenter: pt(8, 16), radius: 2.6, startAngle: 0, endAngle: .pi * 2, clockwise: true)
                    p.move(to: pt(18.6, 16))
                    p.addArc(withCenter: pt(16, 16), radius: 2.6, startAngle: 0, endAngle: .pi * 2, clockwise: true)
                    p.move(to: pt(10.6, 16))
                    p.addLine(to: pt(13.4, 16))
                }
            case .historyClock:
                stroke(cg) { p in
                    p.addArc(withCenter: pt(12, 12), radius: 8.5, startAngle: 0, endAngle: .pi * 2, clockwise: true)
                    p.move(to: pt(12, 7.5))
                    p.addLine(to: pt(12, 12.2))
                    p.addLine(to: pt(15.2, 14))
                }
            case .bookmarkRibbon:
                stroke(cg) { p in
                    p.move(to: pt(6.5, 4))
                    p.addLine(to: pt(17.5, 4))
                    p.addLine(to: pt(17.5, 20))
                    p.addLine(to: pt(12, 16))
                    p.addLine(to: pt(6.5, 20))
                    p.close()
                }
            case .downloadTray:
                stroke(cg) { p in
                    p.move(to: pt(12, 3.8))
                    p.addLine(to: pt(12, 14.5))
                    p.move(to: pt(8.2, 11))
                    p.addLine(to: pt(12, 14.8))
                    p.addLine(to: pt(15.8, 11))
                    p.move(to: pt(4.5, 16.5))
                    p.addLine(to: pt(4.5, 19))
                    p.addQuadCurve(to: pt(6, 20.2), controlPoint: pt(4.5, 20.2))
                    p.addLine(to: pt(18, 20.2))
                    p.addQuadCurve(to: pt(19.5, 19), controlPoint: pt(19.5, 20.2))
                    p.addLine(to: pt(19.5, 16.5))
                }
            case .starSave:
                stroke(cg) { p in
                    let pts = [
                        pt(12, 3.5), pt(14.5, 8.6), pt(20.1, 9.4),
                        pt(16, 13.3), pt(17, 19), pt(12, 16.3),
                        pt(7, 19), pt(8, 13.3), pt(3.9, 9.4), pt(9.5, 8.6)
                    ]
                    p.move(to: pts[0])
                    for q in pts.dropFirst() { p.addLine(to: q) }
                    p.close()
                }
            case .userCircle:
                stroke(cg) { p in
                    p.addArc(withCenter: pt(12, 12), radius: 8.8, startAngle: 0, endAngle: .pi * 2, clockwise: true)
                    p.move(to: pt(14.8, 9.4))
                    p.addArc(withCenter: pt(12, 9.4), radius: 2.8, startAngle: 0, endAngle: .pi * 2, clockwise: true)
                    p.move(to: pt(6.8, 18.6))
                    p.addQuadCurve(to: pt(17.2, 18.6), controlPoint: pt(12, 14.5))
                }
            case .closeX:
                stroke(cg) { p in
                    p.move(to: pt(6.5, 6.5))
                    p.addLine(to: pt(17.5, 17.5))
                    p.move(to: pt(17.5, 6.5))
                    p.addLine(to: pt(6.5, 17.5))
                }
            case .play:
                fillPoly(cg, [pt(7.2, 5.2), pt(19.2, 12), pt(7.2, 18.8)])
            case .pause:
                stroke(cg, width: strokeWidth + 0.6) { p in
                    p.move(to: pt(8.5, 6.2))
                    p.addLine(to: pt(8.5, 17.8))
                    p.move(to: pt(15.5, 6.2))
                    p.addLine(to: pt(15.5, 17.8))
                }
            case .lock:
                let boxR = UIBezierPath(roundedRect: CGRect(x: 5, y: 10.5, width: 14, height: 10), cornerRadius: 2.6)
                boxR.lineWidth = strokeWidth
                boxR.stroke()
                stroke(cg) { p in
                    p.move(to: pt(8.2, 10.5))
                    p.addLine(to: pt(8.2, 7.6))
                    p.addArc(withCenter: pt(12, 7.6), radius: 3.8, startAngle: .pi, endAngle: 0, clockwise: true)
                    p.addLine(to: pt(15.8, 10.5))
                }
            case .unlock:
                let boxR = UIBezierPath(roundedRect: CGRect(x: 5, y: 10.5, width: 14, height: 10), cornerRadius: 2.6)
                boxR.lineWidth = strokeWidth
                boxR.stroke()
                stroke(cg) { p in
                    p.move(to: pt(8.2, 10.5))
                    p.addLine(to: pt(8.2, 7.6))
                    p.addArc(withCenter: pt(12, 7.6), radius: 3.8, startAngle: .pi, endAngle: -0.35, clockwise: true)
                }
            case .aspectExpand:
                stroke(cg) { p in
                    p.move(to: pt(4.5, 9)); p.addLine(to: pt(4.5, 4.5)); p.addLine(to: pt(9, 4.5))
                    p.move(to: pt(15, 4.5)); p.addLine(to: pt(19.5, 4.5)); p.addLine(to: pt(19.5, 9))
                    p.move(to: pt(19.5, 15)); p.addLine(to: pt(19.5, 19.5)); p.addLine(to: pt(15, 19.5))
                    p.move(to: pt(9, 19.5)); p.addLine(to: pt(4.5, 19.5)); p.addLine(to: pt(4.5, 15))
                }
            case .rotateArrow:
                stroke(cg) { p in
                    p.addArc(withCenter: pt(12, 12), radius: 7, startAngle: -.pi * 0.85, endAngle: .pi * 0.55, clockwise: true)
                    p.move(to: pt(16.8, 5))
                    p.addLine(to: pt(19.4, 8.2))
                    p.addLine(to: pt(15.6, 8.8))
                }
            case .pipWindow:
                let outer = UIBezierPath(roundedRect: CGRect(x: 3, y: 4.5, width: 18, height: 14), cornerRadius: 2.5)
                outer.lineWidth = strokeWidth
                outer.stroke()
                let inner = UIBezierPath(roundedRect: CGRect(x: 11.5, y: 10.5, width: 7, height: 5.2), cornerRadius: 1.2)
                inner.fill()
            case .volumeUp:
                stroke(cg) { p in
                    p.move(to: pt(4, 9.5)); p.addLine(to: pt(7.5, 9.5)); p.addLine(to: pt(12, 5.5))
                    p.addLine(to: pt(12, 18.5)); p.addLine(to: pt(7.5, 14.5)); p.addLine(to: pt(4, 14.5)); p.close()
                    p.move(to: pt(15.5, 9))
                    p.addQuadCurve(to: pt(15.5, 15), controlPoint: pt(17.5, 12))
                    p.move(to: pt(18.2, 6.5))
                    p.addQuadCurve(to: pt(18.2, 17.5), controlPoint: pt(21.2, 12))
                }
            case .volumeMute:
                stroke(cg) { p in
                    p.move(to: pt(4, 9.5)); p.addLine(to: pt(7.5, 9.5)); p.addLine(to: pt(12, 5.5))
                    p.addLine(to: pt(12, 18.5)); p.addLine(to: pt(7.5, 14.5)); p.addLine(to: pt(4, 14.5)); p.close()
                    p.move(to: pt(16, 9.5)); p.addLine(to: pt(20.5, 14.5))
                    p.move(to: pt(20.5, 9.5)); p.addLine(to: pt(16, 14.5))
                }
            case .speedBolt:
                stroke(cg) { p in
                    p.move(to: pt(13.2, 3.5)); p.addLine(to: pt(6, 13)); p.addLine(to: pt(12, 13))
                    p.addLine(to: pt(10.8, 20.5)); p.addLine(to: pt(18, 11)); p.addLine(to: pt(12, 11)); p.close()
                }
            case .seekForward:
                stroke(cg) { p in
                    p.move(to: pt(5.5, 7)); p.addLine(to: pt(11.5, 12)); p.addLine(to: pt(5.5, 17))
                    p.move(to: pt(12.5, 7)); p.addLine(to: pt(18.5, 12)); p.addLine(to: pt(12.5, 17))
                }
            case .seekBackward:
                stroke(cg) { p in
                    p.move(to: pt(18.5, 7)); p.addLine(to: pt(12.5, 12)); p.addLine(to: pt(18.5, 17))
                    p.move(to: pt(11.5, 7)); p.addLine(to: pt(5.5, 12)); p.addLine(to: pt(11.5, 17))
                }
            case .videoDoc:
                let boxR = UIBezierPath(roundedRect: CGRect(x: 3.5, y: 5, width: 17, height: 14), cornerRadius: 3)
                boxR.lineWidth = strokeWidth
                boxR.stroke()
                fillPoly(cg, [pt(10, 9), pt(15.5, 12), pt(10, 15)])
            case .imageDoc:
                let boxR = UIBezierPath(roundedRect: CGRect(x: 3.5, y: 4.5, width: 17, height: 15), cornerRadius: 3)
                boxR.lineWidth = strokeWidth
                boxR.stroke()
                stroke(cg) { p in
                    p.move(to: pt(5.5, 16.5)); p.addLine(to: pt(10, 12)); p.addLine(to: pt(13.5, 15.2))
                    p.addLine(to: pt(16, 12.8)); p.addLine(to: pt(18.8, 16.5))
                }
            case .fileDoc:
                stroke(cg) { p in
                    p.move(to: pt(6, 3.8)); p.addLine(to: pt(14.5, 3.8)); p.addLine(to: pt(18.2, 7.5))
                    p.addLine(to: pt(18.2, 20.2)); p.addLine(to: pt(6, 20.2)); p.close()
                    p.move(to: pt(9, 12)); p.addLine(to: pt(15, 12))
                    p.move(to: pt(9, 15.8)); p.addLine(to: pt(13, 15.8))
                }
            }
        }
        return img.withRenderingMode(.alwaysTemplate)
    }

    private static func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

    private static func stroke(_ cg: CGContext, width: CGFloat? = nil, draw: (UIBezierPath) -> Void) {
        let p = UIBezierPath()
        p.lineCapStyle = .round
        p.lineJoinStyle = .round
        p.lineWidth = width ?? 1.9
        draw(p)
        p.stroke()
    }

    private static func fillPoly(_ cg: CGContext, _ pts: [CGPoint]) {
        guard let first = pts.first else { return }
        let p = UIBezierPath()
        p.move(to: first)
        for q in pts.dropFirst() { p.addLine(to: q) }
        p.close()
        p.fill()
    }
}
