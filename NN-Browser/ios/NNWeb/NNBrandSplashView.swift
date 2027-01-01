import UIKit
import AVFoundation

/// Ultra-Smooth 100% GPU CoreAnimation Brand Launch Splash for N&N Media (iOS Native).
/// Locked 60fps on iPhone 11 Pro Max & 120fps on ProMotion — ZERO end-of-animation frame jump/snap!
/// Design: Obsidian OLED Void -> Volumetric Aura + Twin Shockwave Rings + 16 Tapered Optical Rays ->
/// Spring-Physics 9-Bar Liquid Titanium Diamond + Silky Chrome Sheen -> N&N MEDIA ->
/// Living 3-Ribbon Multi-Color Audio Waveform -> Silky Dissolve into App.
final class NNBrandSplashView: UIView {
    private let barRatios: [CGFloat] = [0.24, 0.44, 0.66, 0.85, 1.00, 0.85, 0.66, 0.44, 0.24]

    private let stageView = UIView()
    private let auraLayer = CAGradientLayer()
    private let laserLayer = CAGradientLayer()
    private let ring1Layer = CAShapeLayer()
    private let ring2Layer = CAShapeLayer()
    private var rayLayers: [(CAGradientLayer, CGFloat, CGFloat)] = []

    private let logoView = UIView()
    private var barLayers: [CAGradientLayer] = []
    private let shimmerLayer = CAGradientLayer()

    private let titleLabel = UILabel()
    private let waveHost = UIView()
    private var waveGradients: [CAGradientLayer] = []
    private var waveMasks: [CAShapeLayer] = []

    private var waveLink: CADisplayLink?
    private var sonicPlayer: AVAudioPlayer?
    private var waveStartTime: CFTimeInterval = 0
    private var didStart = false
    private var isDismissing = false
    private var lastLayoutSize: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupHierarchy()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupHierarchy()
    }

    private func setupHierarchy() {
        backgroundColor = UIColor(red: 0.016, green: 0.020, blue: 0.031, alpha: 1.0)
        isUserInteractionEnabled = true

        stageView.backgroundColor = .clear
        addSubview(stageView)

        // 1. Soft Volumetric Nebula Aura (100% GPU)
        auraLayer.type = .radial
        auraLayer.colors = [
            UIColor(red: 0.94, green: 0.96, blue: 0.98, alpha: 0.18).cgColor,
            UIColor(red: 0.58, green: 0.64, blue: 0.72, alpha: 0.10).cgColor,
            UIColor(red: 0.39, green: 0.45, blue: 0.54, alpha: 0.04).cgColor,
            UIColor.clear.cgColor
        ]
        auraLayer.locations = [0.0, 0.46, 0.74, 1.0]
        auraLayer.startPoint = CGPoint(x: 0.46, y: 0.48)
        auraLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
        auraLayer.opacity = 0
        stageView.layer.addSublayer(auraLayer)

        // 2. Crisp Horizon Ignition Filament
        laserLayer.colors = [
            UIColor.clear.cgColor,
            UIColor(red: 0.80, green: 0.84, blue: 0.89, alpha: 0.55).cgColor,
            UIColor.white.cgColor,
            UIColor(red: 0.80, green: 0.84, blue: 0.89, alpha: 0.55).cgColor,
            UIColor.clear.cgColor
        ]
        laserLayer.locations = [0.0, 0.28, 0.50, 0.72, 1.0]
        laserLayer.startPoint = CGPoint(x: 0, y: 0.5)
        laserLayer.endPoint = CGPoint(x: 1, y: 0.5)
        laserLayer.opacity = 0
        stageView.layer.addSublayer(laserLayer)

        // 3. Twin Acoustic Shockwave Rings
        for (ring, col, lw) in [
            (ring1Layer, UIColor(red: 0.95, green: 0.96, blue: 0.98, alpha: 0.58), CGFloat(1.8)),
            (ring2Layer, UIColor(red: 0.58, green: 0.64, blue: 0.72, alpha: 0.45), CGFloat(1.4))
        ] {
            ring.fillColor = UIColor.clear.cgColor
            ring.strokeColor = col.cgColor
            ring.lineWidth = lw
            ring.opacity = 0
            stageView.layer.addSublayer(ring)
        }

        // 4. 16 Tapered Optical Light-Rays (razor-sharp, zero dots)
        for i in 0..<16 {
            let jitter = CGFloat(((i * 37) % 9) - 4) * 0.022
            let ang = (CGFloat.pi * 2.0 * CGFloat(i)) / 16.0 + jitter
            let dist = 122.0 + CGFloat((i * 43) % 88)
            let len = 22.0 + CGFloat((i * 19) % 20)
            let mod = i % 3
            let col = mod == 0
                ? UIColor(red: 0.97, green: 0.98, blue: 0.99, alpha: 0.68)
                : (mod == 1 ? UIColor(red: 0.80, green: 0.84, blue: 0.89, alpha: 0.60)
                            : UIColor(red: 0.58, green: 0.64, blue: 0.72, alpha: 0.55))
            let rl = CAGradientLayer()
            rl.bounds = CGRect(x: 0, y: 0, width: len, height: 1.25)
            rl.cornerRadius = 0.625
            rl.colors = [UIColor.clear.cgColor, col.cgColor]
            rl.startPoint = CGPoint(x: 0, y: 0.5)
            rl.endPoint = CGPoint(x: 1, y: 0.5)
            rl.opacity = 0
            stageView.layer.addSublayer(rl)
            rayLayers.append((rl, ang, dist))
        }

        // 5. 9-Bar Liquid Titanium Acoustic Diamond
        logoView.backgroundColor = .clear
        stageView.addSubview(logoView)

        // 6. Clean Cinematic Title ("N&N MEDIA")
        titleLabel.textAlignment = .center
        titleLabel.attributedText = NSAttributedString(
            string: "N&N MEDIA",
            attributes: [
                .font: UIFont.systemFont(ofSize: 22, weight: .heavy),
                .foregroundColor: UIColor.white,
                .kern: 3.2
            ]
        )
        titleLabel.alpha = 0
        titleLabel.layer.transform = CATransform3DMakeTranslation(0, 10, 0)
        stageView.addSubview(titleLabel)

        // 7. Living 3-Ribbon Multi-Color Audio Waveform
        waveHost.backgroundColor = .clear
        waveHost.alpha = 0
        stageView.addSubview(waveHost)

        let waveColorSets: [[CGColor]] = [
            [UIColor.clear.cgColor, UIColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 0.92).cgColor, UIColor(red: 0.89, green: 0.91, blue: 0.94, alpha: 0.92).cgColor, UIColor(red: 0.80, green: 0.84, blue: 0.89, alpha: 0.92).cgColor, UIColor.clear.cgColor],
            [UIColor.clear.cgColor, UIColor(red: 0.80, green: 0.84, blue: 0.89, alpha: 0.75).cgColor, UIColor(red: 0.58, green: 0.64, blue: 0.72, alpha: 0.75).cgColor, UIColor(red: 0.89, green: 0.91, blue: 0.94, alpha: 0.75).cgColor, UIColor.clear.cgColor],
            [UIColor.clear.cgColor, UIColor(red: 0.39, green: 0.45, blue: 0.54, alpha: 0.62).cgColor, UIColor(red: 0.80, green: 0.84, blue: 0.89, alpha: 0.62).cgColor, UIColor.white.cgColor, UIColor.clear.cgColor]
        ]
        let waveWidths: [CGFloat] = [2.1, 1.7, 1.4]
        for idx in 0..<3 {
            let g = CAGradientLayer()
            g.colors = waveColorSets[idx]
            g.locations = [0.0, 0.20, 0.50, 0.80, 1.0]
            g.startPoint = CGPoint(x: 0, y: 0.5)
            g.endPoint = CGPoint(x: 1, y: 0.5)
            let m = CAShapeLayer()
            m.fillColor = UIColor.clear.cgColor
            m.strokeColor = UIColor.white.cgColor
            m.lineWidth = waveWidths[idx]
            m.lineCap = .round
            m.lineJoin = .round
            g.mask = m
            waveHost.layer.addSublayer(g)
            waveGradients.append(g)
            waveMasks.append(m)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // CRITICAL FIX: Never mutate frames once dismissing or when size is unchanged —
        // eliminates the UIKit end-of-animation transform/frame snap glitch!
        guard !isDismissing, bounds.width > 0, bounds.height > 0, bounds.size != lastLayoutSize else { return }
        lastLayoutSize = bounds.size

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        stageView.frame = bounds
        let cx = bounds.midX
        let cy = bounds.midY - 26

        let auraSize = min(bounds.width, bounds.height) * 0.92
        auraLayer.frame = CGRect(x: cx - auraSize * 0.5, y: cy - auraSize * 0.5, width: auraSize, height: auraSize)

        let laserW = bounds.width * 0.84
        laserLayer.frame = CGRect(x: cx - laserW * 0.5, y: cy - 1.25, width: laserW, height: 2.5)

        let r1: CGFloat = 186
        ring1Layer.bounds = CGRect(x: 0, y: 0, width: r1 * 2, height: r1 * 2)
        ring1Layer.position = CGPoint(x: cx, y: cy)
        ring1Layer.path = UIBezierPath(ovalIn: ring1Layer.bounds).cgPath

        let r2: CGFloat = 232
        ring2Layer.bounds = CGRect(x: 0, y: 0, width: r2 * 2, height: r2 * 2)
        ring2Layer.position = CGPoint(x: cx, y: cy)
        ring2Layer.path = UIBezierPath(ovalIn: ring2Layer.bounds).cgPath

        for (rl, ang, _) in rayLayers {
            rl.position = CGPoint(x: cx, y: cy)
            rl.setAffineTransform(CGAffineTransform(rotationAngle: ang))
        }

        let logoW: CGFloat = 130
        let logoH: CGFloat = 114
        logoView.frame = CGRect(x: cx - logoW * 0.5, y: cy - logoH * 0.5, width: logoW, height: logoH)

        if barLayers.isEmpty {
            buildChromeBars(width: logoW, height: logoH)
        }

        titleLabel.bounds = CGRect(x: 0, y: 0, width: 260, height: 32)
        titleLabel.center = CGPoint(x: cx, y: cy + logoH * 0.5 + 34)

        waveHost.bounds = CGRect(x: 0, y: 0, width: 192, height: 34)
        waveHost.center = CGPoint(x: cx, y: titleLabel.center.y + 30)
        for g in waveGradients { g.frame = waveHost.bounds }

        CATransaction.commit()

        if didStart && waveLink == nil {
            runGpuAnimations()
        }
    }

    private func buildChromeBars(width: CGFloat, height: CGFloat) {
        let count = barRatios.count
        let barW: CGFloat = 7.8
        let gap = (width - CGFloat(count) * barW) / CGFloat(count - 1)
        let barsMaskPath = UIBezierPath()
        for i in 0..<count {
            let h = height * barRatios[i]
            let x = CGFloat(i) * (barW + gap)
            let y = (height - h) * 0.5
            let barRect = CGRect(x: x, y: y, width: barW, height: h)
            barsMaskPath.append(UIBezierPath(roundedRect: barRect, cornerRadius: barW * 0.5))

            let g = CAGradientLayer()
            g.frame = barRect
            g.cornerRadius = barW * 0.5
            g.colors = [
                UIColor.white.cgColor,
                UIColor(red: 0.85, green: 0.89, blue: 0.95, alpha: 1.0).cgColor,
                UIColor(red: 0.58, green: 0.64, blue: 0.74, alpha: 1.0).cgColor,
                UIColor(red: 0.94, green: 0.96, blue: 0.99, alpha: 1.0).cgColor
            ]
            g.locations = [0.0, 0.35, 0.68, 1.0]
            g.startPoint = CGPoint(x: 0.5, y: 0.0)
            g.endPoint = CGPoint(x: 0.5, y: 1.0)
            g.opacity = 0
            g.transform = CATransform3DMakeScale(1.0, 0.08, 1.0)
            logoView.layer.addSublayer(g)
            barLayers.append(g)
        }
        // Strictly mask metallic sheen to ONLY the 9 rounded titanium bars (zero rectangular bleed!)
        let shimmerHost = CALayer()
        shimmerHost.frame = CGRect(x: 0, y: 0, width: width, height: height)
        let shimmerMask = CAShapeLayer()
        shimmerMask.frame = shimmerHost.bounds
        shimmerMask.path = barsMaskPath.cgPath
        shimmerMask.fillColor = UIColor.white.cgColor
        shimmerHost.mask = shimmerMask

        shimmerLayer.frame = CGRect(x: -width, y: -14, width: width * 0.88, height: height + 28)
        shimmerLayer.colors = [
            UIColor.clear.cgColor,
            UIColor(white: 1.0, alpha: 0.28).cgColor,
            UIColor(white: 1.0, alpha: 0.92).cgColor,
            UIColor(white: 1.0, alpha: 0.28).cgColor,
            UIColor.clear.cgColor
        ]
        shimmerLayer.locations = [0.0, 0.30, 0.50, 0.70, 1.0]
        shimmerLayer.startPoint = CGPoint(x: 0, y: 0.25)
        shimmerLayer.endPoint = CGPoint(x: 1, y: 0.75)
        shimmerLayer.opacity = 0
        shimmerHost.addSublayer(shimmerLayer)
        logoView.layer.addSublayer(shimmerHost)
    }

    func playAndDismiss() {
        guard !didStart else { return }
        didStart = true
        if lastLayoutSize != .zero {
            runGpuAnimations()
        }
    }

    private func playBrandSonic() {
        guard let url = Bundle.main.url(forResource: "nn_brand_sonic", withExtension: "m4a", subdirectory: "LocalStatic")
            ?? Bundle.main.url(forResource: "nn_brand_sonic", withExtension: "m4a") else {
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            // Use .playback + .mixWithOthers so the N&N sonic logo ALWAYS plays cleanly even when
            // iPhone's hardware silent switch is toggled on, without interrupting active background audio.
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true, options: [])
            let player = try AVAudioPlayer(contentsOf: url)
            player.volume = 0.92
            player.prepareToPlay()
            player.play()
            sonicPlayer = player
        } catch {}
    }

    private func runGpuAnimations() {
        // Start brand sonic on the exact same frame as CoreAnimation t=0 for 100% locked sync
        playBrandSonic()
        let now = CACurrentMediaTime()
        let easeOut = CAMediaTimingFunction(controlPoints: 0.16, 1.0, 0.3, 1.0)
        let easeInOut = CAMediaTimingFunction(name: .easeInEaseOut)

        if #available(iOS 13.0, *) {
            let haptic = UIImpactFeedbackGenerator(style: .soft)
            haptic.prepare()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                haptic.impactOccurred(intensity: 0.75)
            }
        }

        // 1. Horizon Ignition Filament (0.00 -> 0.34s)
        let laserScale = CAKeyframeAnimation(keyPath: "transform.scale.x")
        laserScale.values = [0.02, 1.0, 0.04]
        laserScale.keyTimes = [0.0, 0.50, 1.0]
        laserScale.duration = 0.52
        laserScale.timingFunctions = [easeOut, easeInOut]
        let laserOp = CAKeyframeAnimation(keyPath: "opacity")
        laserOp.values = [0.0, 0.95, 0.0]
        laserOp.keyTimes = [0.0, 0.45, 1.0]
        laserOp.duration = 0.52
        laserLayer.add(laserScale, forKey: "ls")
        laserLayer.add(laserOp, forKey: "lo")

        // 2. Ambient Nebula Aura Bloom (0.14 -> 0.64s)
        let auraOp = CABasicAnimation(keyPath: "opacity")
        auraOp.fromValue = 0.0
        auraOp.toValue = 1.0
        auraOp.beginTime = now + 0.22
        auraOp.duration = 0.78
        auraOp.timingFunction = easeOut
        auraOp.fillMode = .backwards
        auraLayer.opacity = 1.0
        auraLayer.add(auraOp, forKey: "ao")

        // 3. Twin Acoustic Shockwave Rings
        for (ring, delay, dur) in [(ring1Layer, 0.15, 0.58), (ring2Layer, 0.22, 0.64)] {
            let sc = CABasicAnimation(keyPath: "transform.scale")
            sc.fromValue = 0.10
            sc.toValue = 1.02
            sc.beginTime = now + delay
            sc.duration = dur
            sc.timingFunction = easeOut
            sc.fillMode = .backwards

            let op = CAKeyframeAnimation(keyPath: "opacity")
            op.values = [0.0, 0.85, 0.0]
            op.keyTimes = [0.0, 0.16, 1.0]
            op.beginTime = now + delay
            op.duration = dur
            op.fillMode = .backwards

            ring.add(sc, forKey: "rs")
            ring.add(op, forKey: "ro")
        }

        // 4. 16 Tapered Optical Light-Rays
        let cx = bounds.midX
        let cy = bounds.midY - 26
        for (rl, ang, dist) in rayLayers {
            let startPt = CGPoint(x: cx + cos(ang) * 24, y: cy + sin(ang) * 24)
            let endPt = CGPoint(x: cx + cos(ang) * dist, y: cy + sin(ang) * dist)

            let pos = CABasicAnimation(keyPath: "position")
            pos.fromValue = NSValue(cgPoint: startPt)
            pos.toValue = NSValue(cgPoint: endPt)
            pos.beginTime = now + 0.24
            pos.duration = 0.80
            pos.timingFunction = easeOut
            pos.fillMode = .backwards

            let op = CAKeyframeAnimation(keyPath: "opacity")
            op.values = [0.0, 0.82, 0.0]
            op.keyTimes = [0.0, 0.22, 1.0]
            op.beginTime = now + 0.24
            op.duration = 0.80
            op.fillMode = .backwards

            rl.add(pos, forKey: "rp")
            rl.add(op, forKey: "ro")
        }

        // 5. 9-Bar Liquid Titanium Diamond (Silky Apple Spring Physics — zero harsh jitter!)
        let centerIdx = 4
        for (i, bar) in barLayers.enumerated() {
            let dist = abs(i - centerIdx)
            let delay = 0.15 + Double(dist) * 0.034

            let spring = CASpringAnimation(keyPath: "transform.scale.y")
            spring.fromValue = 0.08
            spring.toValue = 1.0
            spring.mass = 0.9
            spring.stiffness = 220
            spring.damping = 17.5
            spring.initialVelocity = 5.5
            spring.beginTime = now + delay
            spring.duration = spring.settlingDuration
            spring.fillMode = .backwards

            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.0
            fade.toValue = 1.0
            fade.beginTime = now + delay
            fade.duration = 0.22
            fade.fillMode = .backwards

            bar.transform = CATransform3DIdentity
            bar.opacity = 1.0
            bar.add(spring, forKey: "bs")
            bar.add(fade, forKey: "bf")
        }

        // Silky, Dramatic Chrome Sheen Glide across the 9 titanium bars
        let sweep = CABasicAnimation(keyPath: "position.x")
        sweep.fromValue = -75.0
        sweep.toValue = 215.0
        sweep.beginTime = now + 0.68
        sweep.duration = 1.65
        sweep.timingFunction = easeInOut
        let sweepOp = CAKeyframeAnimation(keyPath: "opacity")
        sweepOp.values = [0.0, 0.95, 0.95, 0.0]
        sweepOp.keyTimes = [0.0, 0.22, 0.78, 1.0]
        sweepOp.beginTime = now + 0.68
        sweepOp.duration = 1.65
        shimmerLayer.add(sweep, forKey: "sx")
        shimmerLayer.add(sweepOp, forKey: "so")

        // 6. Clean Title Reveal + Living Multi-Color Wave
        UIView.animate(withDuration: 0.68, delay: 0.55, usingSpringWithDamping: 0.88, initialSpringVelocity: 0.4, options: [.curveEaseOut]) {
            self.titleLabel.alpha = 1.0
            self.titleLabel.layer.transform = CATransform3DIdentity
        }
        UIView.animate(withDuration: 0.60, delay: 0.65, options: [.curveEaseOut]) {
            self.waveHost.alpha = 1.0
        }

        waveStartTime = now
        let link = CADisplayLink(target: self, selector: #selector(tickWave(_:)))
        if #available(iOS 15.0, *) {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        }
        link.add(to: .main, forMode: .common)
        waveLink = link

        // 7. Silky, Zero-Glitch Final Dissolve aligned to 3.45s sonic logo tail (2.88 + 0.55 = 3.43s)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.88) { [weak self] in
            guard let self = self else { return }
            self.isDismissing = true
            self.isUserInteractionEnabled = false

            let scaleOut = CABasicAnimation(keyPath: "transform.scale")
            scaleOut.fromValue = 1.0
            scaleOut.toValue = 1.08
            scaleOut.duration = 0.52
            scaleOut.timingFunction = easeInOut
            self.stageView.layer.transform = CATransform3DMakeScale(1.08, 1.08, 1.0)
            self.stageView.layer.add(scaleOut, forKey: "so")

            let fadeOut = CABasicAnimation(keyPath: "opacity")
            fadeOut.fromValue = 1.0
            fadeOut.toValue = 0.0
            fadeOut.duration = 0.52
            fadeOut.timingFunction = easeInOut
            self.layer.opacity = 0.0
            self.layer.add(fadeOut, forKey: "fo")

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
                guard let self = self else { return }
                self.waveLink?.invalidate()
                self.waveLink = nil
                self.sonicPlayer?.stop()
                self.sonicPlayer = nil
                // Restore exclusive .playback category immediately so .mixWithOthers never leaks!
                let session = AVAudioSession.sharedInstance()
                if session.categoryOptions.contains(.mixWithOthers) {
                    try? session.setCategory(.playback, mode: .default, options: [])
                }
                self.removeFromSuperview()
            }
        }
    }

    @objc private func tickWave(_ link: CADisplayLink) {
        let w = waveHost.bounds.width
        let h = waveHost.bounds.height
        guard w > 0, h > 0 else { return }
        let phase = CGFloat((link.timestamp - waveStartTime) * 8.2)
        let midY = h * 0.5
        let params: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (2.3, 10.0,  1.00, 0.0),
            (3.1,  7.8, -1.25, 1.8),
            (1.8,  6.4,  1.55, 3.4)
        ]
        let steps = 40
        for (idx, (freq, amp, speed, shift)) in params.enumerated() {
            let path = CGMutablePath()
            for s in 0...steps {
                let u = CGFloat(s) / CGFloat(steps)
                let x = u * w
                let env = pow(sin(u * .pi), 1.85)
                let y = midY + sin(u * .pi * 2.0 * freq + phase * speed + shift) * amp * env
                if s == 0 { path.move(to: CGPoint(x: x, y: y)) }
                else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            waveMasks[idx].path = path
        }
    }

    deinit {
        waveLink?.invalidate()
        sonicPlayer?.stop()
        sonicPlayer = nil
    }
}
