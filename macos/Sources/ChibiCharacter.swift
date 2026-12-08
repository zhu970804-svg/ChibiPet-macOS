import AppKit
import Carbon
import CoreGraphics
import Foundation

// MARK: - 通用 Q 版角色配置模型（与 Windows 版 character.json 100% 互通！）

struct ChibiPartConfig: Decodable {
    var file: String
    var dx: CGFloat = 0
    var dy: CGFloat = 0
    var px: CGFloat = 0.5
    var py: CGFloat = 0.5
    var scale: CGFloat = 1.0
    var parallax: CGFloat = 1.0
    var enabled: Bool = true
}

struct ChibiCharacterConfig: Decodable {
    var name: String = "乌萨奇"
    var headX: CGFloat = 184
    var headY: CGFloat = 152
    var bodyX: CGFloat = 184
    var bodyY: CGFloat = 204
    var globalScale: CGFloat = 1.0
    var yawRange: CGFloat = 12
    var pitchRange: CGFloat = 8
    var tiltDeg: CGFloat = 7.5
    var gazeRangeX: CGFloat = 2.2
    var gazeRangeY: CGFloat = 1.8
    var earSwingDeg: CGFloat = 6.0
    var armWidth: CGFloat = 10.8
    var armShoulderX: CGFloat = 16.0
    var armShoulderY: CGFloat = -5.0
    var showHeadphones: Bool = true
    var showMouseHand: Bool = true
    var deskMode: Bool = false
    var parts: [String: ChibiPartConfig] = [:]

    enum CodingKeys: String, CodingKey {
        case name, headX, headY, bodyX, bodyY, globalScale, yawRange, pitchRange, tiltDeg
        case gazeRangeX, gazeRangeY, earSwingDeg, armWidth, armShoulderX, armShoulderY
        case showHeadphones, showMouseHand, deskMode, parts
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "ChibiPet"
        headX = try c.decodeIfPresent(CGFloat.self, forKey: .headX) ?? 184
        headY = try c.decodeIfPresent(CGFloat.self, forKey: .headY) ?? 152
        bodyX = try c.decodeIfPresent(CGFloat.self, forKey: .bodyX) ?? 184
        bodyY = try c.decodeIfPresent(CGFloat.self, forKey: .bodyY) ?? 204
        globalScale = try c.decodeIfPresent(CGFloat.self, forKey: .globalScale) ?? 1.0
        yawRange = try c.decodeIfPresent(CGFloat.self, forKey: .yawRange) ?? 12
        pitchRange = try c.decodeIfPresent(CGFloat.self, forKey: .pitchRange) ?? 8
        tiltDeg = try c.decodeIfPresent(CGFloat.self, forKey: .tiltDeg) ?? 7.5
        gazeRangeX = try c.decodeIfPresent(CGFloat.self, forKey: .gazeRangeX) ?? 2.2
        gazeRangeY = try c.decodeIfPresent(CGFloat.self, forKey: .gazeRangeY) ?? 1.8
        earSwingDeg = try c.decodeIfPresent(CGFloat.self, forKey: .earSwingDeg) ?? 6.0
        armWidth = try c.decodeIfPresent(CGFloat.self, forKey: .armWidth) ?? 10.8
        armShoulderX = try c.decodeIfPresent(CGFloat.self, forKey: .armShoulderX) ?? 16.0
        armShoulderY = try c.decodeIfPresent(CGFloat.self, forKey: .armShoulderY) ?? -5.0
        showHeadphones = try c.decodeIfPresent(Bool.self, forKey: .showHeadphones) ?? true
        showMouseHand = try c.decodeIfPresent(Bool.self, forKey: .showMouseHand) ?? true
        deskMode = try c.decodeIfPresent(Bool.self, forKey: .deskMode) ?? false
        parts = try c.decodeIfPresent([String: ChibiPartConfig].self, forKey: .parts) ?? [:]
    }
}

// MARK: - 通用 3D 分层角色渲染引擎 (macOS CoreGraphics 版)

final class ChibiEngine {
    static let shared = ChibiEngine()

    private(set) var cfg = ChibiCharacterConfig()
    private(set) var images: [String: CGImage] = [:]
    private(set) var armTextures: [String: RawRGBA] = [:]
    private var loaded = false

    // 互动表情状态：0=无, 1=粉红爱心眼, 2=闪亮星星眼, 3=月牙笑眼歪头, 5=鼠标双击星星眼,
    // 6=流汗尴尬, 7=委屈哭泣, 8=三段式投喂吃西瓜, 9=全息悬浮光屏, 10=悬浮大平板
    var dblExprMode: Int = 0
    var dblExprStart: CGFloat = 0
    var dblExprUntil: CGFloat = 0
    var autoMicroExpr: Bool = true
    var wearGlasses: Bool = false
    var deskTheme: Int = 0 // 0=星紫梦幻, 1=樱花粉甜, 2=暗夜赛博
    private var lastHeadExprCycle: Int = 0

    struct RawRGBA {
        let w: Int
        let h: Int
        let bytes: [UInt8] // Premultiplied RGBA8888
    }

    var displayName: String {
        cfg.name.isEmpty ? "ChibiPet" : cfg.name
    }

    var passwordPrivacy: Bool {
        get {
            if UserDefaults.standard.object(forKey: "ChibiPet.PasswordPrivacy") == nil { return true }
            return UserDefaults.standard.bool(forKey: "ChibiPet.PasswordPrivacy")
        }
        set {
            UserDefaults.standard.set(newValue, forKey: "ChibiPet.PasswordPrivacy")
        }
    }

    var isPasswordActive: Bool {
        passwordPrivacy && IsSecureEventInputEnabled()
    }

    func hasActiveCharacter() -> Bool {
        if !loaded {
            _ = reload()
        }
        return !images.isEmpty
    }

    @discardableResult
    func reload() -> Bool {
        images.removeAll()
        armTextures.removeAll()
        loaded = true

        guard let charDir = findCharacterDir() else { return false }
        let jsonURL = charDir.appendingPathComponent("character.json")
        guard let data = try? Data(contentsOf: jsonURL),
              let parsed = try? JSONDecoder().decode(ChibiCharacterConfig.self, from: data) else {
            return false
        }
        cfg = parsed

        for (name, part) in cfg.parts where part.enabled {
            let fileURL = charDir.appendingPathComponent(part.file)
            guard let nsImg = NSImage(contentsOf: fileURL),
                  let cgImg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                continue
            }
            images[name] = cgImg
            if name == "arm_L" || name == "arm_R" {
                if let raw = extractPremulRGBA(from: cgImg) {
                    armTextures[name] = raw
                }
            }
        }
        return !images.isEmpty
    }

    func triggerExpr(_ mode: Int, nowTime: CGFloat, duration: CGFloat = 4.2) {
        dblExprMode = mode
        dblExprStart = nowTime
        dblExprUntil = nowTime + duration
    }

    func triggerHeadDoubleClick(nowTime: CGFloat) {
        if cfg.deskMode {
            let cycle = [8, 1, 2, 3, 6, 7]
            lastHeadExprCycle = (lastHeadExprCycle + 1) % cycle.count
            dblExprMode = cycle[lastHeadExprCycle]
            dblExprStart = nowTime
            dblExprUntil = nowTime + 4.2
        } else {
            lastHeadExprCycle = (lastHeadExprCycle % 3) + 1
            dblExprMode = lastHeadExprCycle
            dblExprStart = nowTime
            dblExprUntil = nowTime + 3.2
        }
    }

    func triggerBodyDoubleClick(nowTime: CGFloat) {
        dblExprMode = 5
        dblExprStart = nowTime
        dblExprUntil = nowTime + 2.5
    }

    func hitTest(point p: CGPoint, physics: CatPhysics) -> CatHitZone {
        let hx = cfg.headX + physics.bodyShiftX.value
        let hy = cfg.headY
        let hrx: CGFloat = cfg.deskMode ? 76.0 : 58.0
        let hry: CGFloat = cfg.deskMode ? 72.0 : 52.0
        let hdx = (p.x - hx) / hrx
        let hdy = (p.y - hy) / hry
        if hdx * hdx + hdy * hdy <= 1.0 { return .head }

        if cfg.deskMode && p.x >= 38 && p.x <= 322 && p.y >= 175 && p.y <= 316 {
            return .body
        }
        let bx = cfg.bodyX + physics.bodyShiftX.value
        let by = cfg.bodyY
        let bdx = (p.x - bx) / 56.0
        let bdy = (p.y - by) / 50.0
        if bdx * bdx + bdy * bdy <= 1.0 { return .body }

        if p.x >= 56 && p.x <= 296 && p.y >= 225 && p.y <= 298 { return .body }
        return .none
    }

    // MARK: - 主绘制入口

    func drawCharacter(in ctx: CGContext, physics: CatPhysics, settings: CatSettings) {
        guard hasActiveCharacter() else { return }

        let gs = cfg.globalScale
        let t = physics.time
        let breath = physics.breathingOffset
        let scruff: CGFloat = cfg.deskMode ? 0.0 : max(0, min(1, physics.scruffDrag.value))
        let scruffS = smoothstep(0, 1, scruff)
        let dragSwing = physics.scruffSwing.value * scruffS
        let sleepS = smoothstep(0.35, 0.90, physics.sleepiness) * (1.0 - scruffS)
        let dizzy = max(0, min(1, physics.dizzyIntensity.value))
        let petHead = max(0, min(1, max(physics.petHeadIntensity, physics.petBodyIntensity)))
        let anger = max(0, min(1, physics.angerIntensity.value))
        let pwdClosed = isPasswordActive

        let activeDblExpr = (dblExprMode != 0 && t < dblExprUntil && !pwdClosed && sleepS < 0.3 && dizzy < 0.3) ? dblExprMode : 0
        let musicBob: CGFloat = (settings.autoHeadphonesOnMusic && physics.isMusicPlaying) ? sin(t * 7.5) * 3.0 : 0.0
        let typingBoost: CGFloat = (physics.leftPawTyping || physics.rightPawTyping) ? 0.45 : 0.0
        let typingEnergy = max(0, min(1.4, abs(physics.kbImpactY.value) * 0.6 + typingBoost))
        let typingNod: CGFloat = cfg.deskMode ? (abs(sin(t * 14.0)) * typingEnergy * 2.6) : 0.0

        let yawNorm = max(-1, min(1, physics.headYaw.value)) * (1.0 - sleepS * 0.75)
        let pitchNorm = max(-1, min(1, physics.headPitch.value)) * (1.0 - sleepS * 0.65)

        let bx = cfg.bodyX + physics.bodyShiftX.value + (cfg.deskMode ? yawNorm * 4.4 : 0.0) + dragSwing * 14.0
        let by = cfg.bodyY + breath * 1.1 - scruffS * 20.0 + sleepS * 5.0 + musicBob * 0.65 + typingNod * 0.5

        let hx = cfg.headX + physics.bodyShiftX.value + (cfg.deskMode ? yawNorm * 5.2 : (physics.bodyTilt.value * 8.0 + yawNorm * 2.2)) + dragSwing * 8.0
        let hy = cfg.headY + (cfg.deskMode ? (pitchNorm * 3.0 + typingNod) : (physics.headOffsetY.value * 0.45 + pitchNorm * 2.0)) + breath * 1.2 - scruffS * 22.0 + sleepS * 5.0 + musicBob * 0.85

        let dblTiltDeg: CGFloat = (activeDblExpr == 3) ? sin(t * 7.5) * 8.5 : (activeDblExpr == 7 ? sin(t * 26.0) * 2.2 : (activeDblExpr == 8 ? sin(t * 6.5) * 4.5 : 0.0))
        let headAngleDeg = physics.headTilt.value * 57.29578 * 0.55 + yawNorm * cfg.tiltDeg * (cfg.deskMode ? 0.75 : 0.28) - dragSwing * 14.0 + dblTiltDeg + (sin(t * 1.45) * 2.2) * (1.0 - sleepS)
        let yawRad = yawNorm * 0.42
        let pitchRad = pitchNorm * 0.32
        let earSwing = physics.earTwitch.value * cfg.earSwingDeg + sin(t * 2.4) * 2.2 + sin(t * 11.0) * typingEnergy * 4.5 + dragSwing * 8.0

        // 1. 身体层
        ctx.saveGState()
        ctx.translateBy(x: bx, y: by)
        ctx.rotate(by: cfg.deskMode ? (headAngleDeg * 0.22 * .pi / 180.0) : (physics.bodyTilt.value * 0.30 - dragSwing * 0.25))
        if scruffS > 0.45, images["lift_body"] != nil {
            drawPart(in: ctx, name: "lift_body", ox: 0, oy: 0, gs: gs)
        } else {
            drawPart(in: ctx, name: "body", ox: 0, oy: 0, gs: gs)
        }
        ctx.restoreGState()

        // 1b. BongoCat 趴桌模式：倾斜主题桌台 + 加大版 8 态动态小屏幕 + 敲键光斑 + 桌上圆鼠标 + 短萌双臂（严格位于头部下方！）
        if cfg.deskMode {
            let deskKey = (deskTheme == 1 && images["desk_1"] != nil) ? "desk_1" : ((deskTheme == 2 && images["desk_2"] != nil) ? "desk_2" : "desk")
            let mouseKey = (deskTheme == 1 && images["desk_mouse_1"] != nil) ? "desk_mouse_1" : ((deskTheme == 2 && images["desk_mouse_2"] != nil) ? "desk_mouse_2" : "desk_mouse")

            ctx.saveGState()
            ctx.translateBy(x: 180.0, y: 244.0)
            drawPart(in: ctx, name: deskKey, ox: 0, oy: 0, gs: gs)
            drawMiniScreenDynamic(in: ctx, physics: physics, settings: settings, activeExpr: activeDblExpr, sleepS: sleepS, happy: petHead, typingEnergy: typingEnergy, t: t, gs: gs)
            ctx.restoreGState()

            // 实时敲键高亮光斑（随桌台主题自动配色）
            for (key, glow) in physics.keyGlow where glow >= 0.04 {
                let kp = KeyboardLayout.canvasPoint(for: key)
                let u = max(0, min(1, (kp.x - 105.0) / 183.0))
                let v = max(0, min(1, (kp.y - 238.0) / 48.0))
                let kx = 202.0 + u * 82.0 - v * 12.0
                let ky = 224.0 + v * 46.0 + u * 5.0
                let a = max(0, min(0.82, glow * 0.72))
                let col: NSColor = (deskTheme == 1)
                    ? NSColor(calibratedRed: 1.0, green: 0.65, blue: 0.80, alpha: a)
                    : (deskTheme == 2
                        ? NSColor(calibratedRed: 0.31, green: 0.96, blue: 1.0, alpha: a)
                        : NSColor(calibratedRed: 0.51, green: 0.82, blue: 1.0, alpha: a))
                ctx.setFillColor(col.cgColor)
                ctx.fillEllipse(in: CGRect(x: kx - 10.0, y: ky - 7.0, width: 20.0, height: 14.0))
            }

            // 桌上圆鼠标
            let mnx = max(-1.0, min(1.0, physics.mouseOffset.point.x / 22.0))
            let mny = max(-1.0, min(1.0, physics.mouseOffset.point.y / 14.0))
            let mx = 148.0 + mnx * 23.0
            let my = 234.0 + mny * 13.0
            ctx.saveGState()
            ctx.translateBy(x: mx, y: my)
            ctx.rotate(by: (-10.0 + mnx * 11.0) * .pi / 180.0)
            drawPart(in: ctx, name: mouseKey, ox: 0, oy: 0, gs: gs)
            ctx.restoreGState()

            // 左右短萌弯曲手臂（从身体两侧肩宽锚点自然长出！）
            if let texL = armTextures["arm_L"] {
                let lsx = bx - cfg.armShoulderX * gs, lsy = by + cfg.armShoulderY * gs
                drawWarpedSingleArm(in: ctx, tex: texL, sx: lsx, sy: lsy, tx: mx + 1.0, ty: my - 2.0, halfW: cfg.armWidth * 0.94 * gs, alpha: 1.0)
            }
            if let texR = armTextures["arm_R"] {
                let rp = physics.rightPaw.point
                let ru = max(0, min(1, (rp.x - 165.0) / 115.0))
                let rTap: CGFloat = physics.rightPawTyping ? 5.0 : 0.0
                let rx = 207.0 + ru * 24.0
                let ry = 221.0 + ru * 3.0 + rTap + breath * 0.8
                let rsx = bx + cfg.armShoulderX * gs, rsy = by + cfg.armShoulderY * gs
                drawWarpedSingleArm(in: ctx, tex: texR, sx: rsx, sy: rsy, tx: rx, ty: ry, halfW: cfg.armWidth * 0.92 * gs, alpha: 1.0)
            }
        }

        // 2. 头部 + 五官 + 表情 + 眼镜 + 耳机 + 防偷窥小锁（deskMode 严格压在双耳与肩臂最前方！）
        ctx.saveGState()
        ctx.translateBy(x: hx, y: hy)
        ctx.rotate(by: headAngleDeg * .pi / 180.0)

        let leftEarRot = earSwing - yawNorm * 10.0 + sleepS * 12.0 + anger * 5.0
        let rightEarRot = -earSwing - yawNorm * 10.0 - sleepS * 12.0 - anger * 5.0
        drawPart(in: ctx, name: "ear_L", ox: cfg.deskMode ? (-yawNorm * 6.0) : 0, oy: cfg.deskMode ? (-pitchNorm * 3.0) : 0, gs: gs, rotDeg: cfg.deskMode ? leftEarRot * 0.55 : -earSwing * 0.45)
        drawPart(in: ctx, name: "ear_R", ox: cfg.deskMode ? (-yawNorm * 6.0) : 0, oy: cfg.deskMode ? (-pitchNorm * 3.0) : 0, gs: gs, rotDeg: cfg.deskMode ? rightEarRot * 0.55 : earSwing * 0.45)
        drawPart(in: ctx, name: "head", ox: 0, oy: 0, gs: gs)

        // 额头眉毛 / 刘海 (hair_front)
        if let hf = cfg.parts["hair_front"] {
            let p3 = projectFace(x: hf.dx, y: hf.dy, yaw: yawRad, pitch: pitchRad, depthScale: 1.04)
            drawPartAt(in: ctx, name: "hair_front", cx: p3.x, cy: p3.y, gs: gs, sx: p3.sx)
        }

        // 眼睛 & 嘴巴全状态机
        let gaze = physics.eyeGaze.point
        let eyesClosed = pwdClosed || sleepS > 0.45 || physics.blinkProgress > 0.55
        let eyesHappy = !pwdClosed && (petHead > 0.35 || activeDblExpr == 3)

        let eL = cfg.parts["eye_L"] ?? ChibiPartConfig(file: "eye_L.png", dx: -16, dy: 0)
        let eR = cfg.parts["eye_R"] ?? ChibiPartConfig(file: "eye_R.png", dx: 16, dy: 0)
        let pL = projectFace(x: eL.dx, y: eL.dy, yaw: yawRad, pitch: pitchRad, depthScale: 1.0)
        let pR = projectFace(x: eR.dx, y: eR.dy, yaw: yawRad, pitch: pitchRad, depthScale: 1.0)

        // 自动随机微表情（deskMode 下每 ~10 秒自动做一次吃西瓜/笑眼/星星眼/流汗/爱心眼/委屈哭）
        var autoMicro = 0
        var autoElapsed: CGFloat = 0
        if cfg.deskMode && autoMicroExpr && activeDblExpr == 0 && !pwdClosed && sleepS < 0.25 && dizzy < 0.25 && t > 3.5 {
            let cyc = t.truncatingRemainder(dividingBy: 10.0)
            if cyc > 6.2 && cyc < 9.8 {
                autoMicro = (Int(t / 10.0) % 6) + 1
                autoElapsed = cyc - 6.2
            }
        }

        let drawNormalMouth = {
            if let mp = self.cfg.parts["mouth"] {
                let p3 = self.projectFace(x: mp.dx, y: mp.dy, yaw: yawRad, pitch: pitchRad, depthScale: 1.06)
                if (petHead > 0.45 || activeDblExpr == 3 || autoMicro == 2) && self.images["mouth_happy"] != nil {
                    self.drawPartAt(in: ctx, name: "mouth_happy", cx: p3.x, cy: p3.y, gs: gs, sx: p3.sx)
                } else {
                    self.drawPartAt(in: ctx, name: "mouth", cx: p3.x, cy: p3.y, gs: gs, sx: p3.sx)
                }
            }
        }

        if dizzy > 0.35 {
            drawDizzyEyes(in: ctx, lx: pL.x, ly: pL.y, rx: pR.x, ry: pR.y, phase: physics.dizzyPhase)
            drawWavyMouth(in: ctx, yawRad: yawRad, pitchRad: pitchRad, gs: gs, t: t)
        } else if pwdClosed || sleepS > 0.45 {
            drawPartAt(in: ctx, name: "eye_closed_L", cx: pL.x, cy: pL.y, gs: gs, sx: pL.sx)
            drawPartAt(in: ctx, name: "eye_closed_R", cx: pR.x, cy: pR.y, gs: gs, sx: pR.sx)
            drawNormalMouth()
        } else if activeDblExpr == 6 || autoMicro == 4 {
            drawPartAt(in: ctx, name: "eye_L", cx: pL.x, cy: pL.y, gs: gs, sx: pL.sx)
            drawPartAt(in: ctx, name: "eye_R", cx: pR.x, cy: pR.y, gs: gs, sx: pR.sx)
            drawSweatOverlay(in: ctx, yawRad: yawRad, pitchRad: pitchRad, gs: gs, t: t)
            drawWavyMouth(in: ctx, yawRad: yawRad, pitchRad: pitchRad, gs: gs, t: t)
        } else if activeDblExpr == 7 || autoMicro == 6 {
            drawCryOverlay(in: ctx, yawRad: yawRad, pitchRad: pitchRad, gs: gs, t: t)
        } else if activeDblExpr == 8 || autoMicro == 1 {
            let el = (activeDblExpr == 8) ? max(0, t - dblExprStart) : autoElapsed
            if el < 0.95 {
                drawPartAt(in: ctx, name: "eye_L", cx: pL.x, cy: pL.y, gs: gs, sx: pL.sx)
                drawPartAt(in: ctx, name: "eye_R", cx: pR.x, cy: pR.y, gs: gs, sx: pR.sx)
                drawGoldStar(in: ctx, cx: pL.x, cy: pL.y, r: 6.5 * gs)
                drawGoldStar(in: ctx, cx: pR.x, cy: pR.y, r: 6.5 * gs)
            } else {
                drawPartAt(in: ctx, name: "eye_happy_L", cx: pL.x, cy: pL.y, gs: gs, sx: pL.sx)
                drawPartAt(in: ctx, name: "eye_happy_R", cx: pR.x, cy: pR.y, gs: gs, sx: pR.sx)
            }
            drawFeedWatermelonOverlay(in: ctx, yawRad: yawRad, pitchRad: pitchRad, gs: gs, elapsed: el, t: t)
        } else if eyesHappy || autoMicro == 2 {
            drawPartAt(in: ctx, name: "eye_happy_L", cx: pL.x, cy: pL.y, gs: gs, sx: pL.sx)
            drawPartAt(in: ctx, name: "eye_happy_R", cx: pR.x, cy: pR.y, gs: gs, sx: pR.sx)
            drawNormalMouth()
        } else if eyesClosed {
            drawPartAt(in: ctx, name: "eye_closed_L", cx: pL.x, cy: pL.y, gs: gs, sx: pL.sx)
            drawPartAt(in: ctx, name: "eye_closed_R", cx: pR.x, cy: pR.y, gs: gs, sx: pR.sx)
            drawNormalMouth()
        } else {
            drawPartAt(in: ctx, name: "eye_L", cx: pL.x, cy: pL.y, gs: gs, sx: pL.sx)
            drawPartAt(in: ctx, name: "eye_R", cx: pR.x, cy: pR.y, gs: gs, sx: pR.sx)
            let gx = max(-2.2 * gs, min(2.2 * gs, gaze.x * cfg.gazeRangeX))
            let gy = max(-1.6 * gs, min(1.6 * gs, gaze.y * cfg.gazeRangeY))
            drawPartAt(in: ctx, name: "pupil_L", cx: pL.x + gx, cy: pL.y + gy, gs: gs, sx: pL.sx)
            drawPartAt(in: ctx, name: "pupil_R", cx: pR.x + gx, cy: pR.y + gy, gs: gs, sx: pR.sx)

            if activeDblExpr == 1 || autoMicro == 5 {
                drawPinkHeart(in: ctx, cx: pL.x, cy: pL.y, size: 6.2)
                drawPinkHeart(in: ctx, cx: pR.x, cy: pR.y, size: 6.2)
            } else if activeDblExpr == 2 || activeDblExpr == 5 || autoMicro == 3 || (settings.autoHeadphonesOnMusic && physics.isMusicPlaying) {
                let pulse = 1.0 + 0.14 * sin(t * 14.0)
                drawGoldStar(in: ctx, cx: pL.x, cy: pL.y, r: 7.0 * pulse)
                drawGoldStar(in: ctx, cx: pR.x, cy: pR.y, r: 7.0 * pulse)
            }
            drawNormalMouth()
        }

        // 常驻圆框眼镜
        if wearGlasses {
            drawCuteGlasses(in: ctx, yawRad: yawRad, pitchRad: pitchRad, gs: gs, t: t)
        }

        // 摸头爱心 / 生气符号 / 睡觉泡泡
        if petHead > 0.25 || activeDblExpr == 1 {
            let bob = sin(t * 6.0) * 3.0
            drawPart(in: ctx, name: "heart", ox: 0, oy: bob, gs: gs)
        }
        if anger > 0.35 {
            drawPart(in: ctx, name: "anger_mark", ox: 0, oy: 0, gs: gs)
        }
        if sleepS > 0.65 {
            let pop = 0.85 + 0.20 * sin(t * 2.4)
            drawPart(in: ctx, name: "sleep_bubble", ox: 0, oy: 0, gs: gs * pop)
        }

        // 输密码自动闭眼粉白小锁徽章
        if pwdClosed {
            drawPrivacyPadlock(in: ctx, cx: yawNorm * 5.0, cy: -52.0 * gs, gs: gs)
        }

        // 听歌自动戴粉白可爱耳机
        if cfg.showHeadphones && settings.autoHeadphonesOnMusic && physics.isMusicPlaying {
            drawCuteHeadphones(in: ctx, ox: yawNorm * 5.0, oy: pitchNorm * 3.0, gs: gs)
        }

        ctx.restoreGState()

        // 3. 悬浮道具（deskMode）或普通模式弯曲手臂
        if cfg.deskMode {
            var activeProp = 0
            var propAlpha: CGFloat = 0
            if activeDblExpr == 9 || activeDblExpr == 10 {
                activeProp = (activeDblExpr == 9) ? 1 : 2
                propAlpha = max(0, min(1, (dblExprUntil - t) / 0.45))
            } else if autoMicroExpr && activeDblExpr == 0 && sleepS < 0.25 && !pwdClosed && t > 6.0 {
                let pc = t.truncatingRemainder(dividingBy: 17.5)
                if pc > 12.2 && pc < 17.0 {
                    activeProp = (Int(t / 17.5) % 2) + 1
                    propAlpha = min(max(0, min(1, (pc - 12.2) / 0.55)), max(0, min(1, (17.0 - pc) / 0.55)))
                }
            }
            if activeProp == 1 && propAlpha > 0.02 {
                drawHoloScreens(in: ctx, t: t, gs: gs, alpha: propAlpha)
            } else if activeProp == 2 && propAlpha > 0.02 {
                drawFloatingTablet(in: ctx, t: t, gs: gs, alpha: propAlpha)
            }
        } else if scruffS < 0.45 {
            drawWarpedArms(in: ctx, physics: physics, bx: bx, by: by, gs: gs, sleepS: sleepS, alpha: 1.0 - scruffS * 2.0)
        } else {
            ctx.saveGState()
            ctx.translateBy(x: bx, y: by)
            ctx.rotate(by: -dragSwing * 0.35)
            let af = sin(t * 11.0) * 18.0
            drawPart(in: ctx, name: "hand_L", ox: -30 * gs, oy: -6 * gs, gs: gs, rotDeg: -25 + af)
            drawPart(in: ctx, name: "hand_R", ox: 30 * gs, oy: -6 * gs, gs: gs, rotDeg: 25 - af)
            ctx.restoreGState()
        }
    }

    // MARK: - 五官投影（deskMode 纯 2D 对称绝不斜眼，普通模式 3D 球面）

    private func projectFace(x: CGFloat, y: CGFloat, yaw: CGFloat, pitch: CGFloat, depthScale: CGFloat) -> (x: CGFloat, y: CGFloat, sx: CGFloat) {
        if cfg.deskMode {
            return (x + sin(yaw) * 9.0, y + sin(pitch) * 5.0, 1.0)
        }
        return projectFace3D(x: x, y: y, yaw: yaw, pitch: pitch, depthScale: depthScale)
    }

    // MARK: - 3D 球面五官投影

    private func projectFace3D(x: CGFloat, y: CGFloat, yaw: CGFloat, pitch: CGFloat, depthScale: CGFloat) -> (x: CGFloat, y: CGFloat, sx: CGFloat) {
        let rx: CGFloat = 48.0
        let ry: CGFloat = 42.0
        let rz: CGFloat = 24.0 * depthScale
        let nx = max(-0.92, min(0.92, x / rx))
        let ny = max(-0.92, min(0.92, y / ry))
        let z = sqrt(max(0.05, 1.0 - nx * nx - ny * ny)) * rz

        let cy = cos(yaw), sy = sin(yaw)
        let cp = cos(pitch), sp = sin(pitch)

        let x1 = x * cy + z * sy
        let z1 = -x * sy + z * cy
        let y2 = y * cp + z1 * sp
        let foreshorten = max(0.76, min(1.0, cos(yaw * 0.85)))
        return (x1, y2, foreshorten)
    }

    // MARK: - 部件绘制（处理 macOS isFlipped 坐标系上下翻转）

    private func drawPart(in ctx: CGContext, name: String, ox: CGFloat, oy: CGFloat, gs: CGFloat, rotDeg: CGFloat = 0) {
        guard let part = cfg.parts[name], part.enabled, let img = images[name] else { return }
        let w = CGFloat(img.width) * part.scale * gs
        let h = CGFloat(img.height) * part.scale * gs
        let cx = part.dx * gs + ox
        let cy = part.dy * gs + oy
        drawCGImage(in: ctx, img: img, x: cx, y: cy, w: w, h: h, px: part.px, py: part.py, rotDeg: rotDeg, sx: 1.0)
    }

    private func drawPartAt(in ctx: CGContext, name: String, cx: CGFloat, cy: CGFloat, gs: CGFloat, sx: CGFloat = 1.0) {
        guard let part = cfg.parts[name], part.enabled, let img = images[name] else { return }
        let w = CGFloat(img.width) * part.scale * gs
        let h = CGFloat(img.height) * part.scale * gs
        drawCGImage(in: ctx, img: img, x: cx, y: cy, w: w, h: h, px: part.px, py: part.py, rotDeg: 0, sx: sx)
    }

    private func drawCGImage(in ctx: CGContext, img: CGImage, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat,
                             px: CGFloat, py: CGFloat, rotDeg: CGFloat, sx: CGFloat) {
        ctx.saveGState()
        ctx.translateBy(x: x, y: y)
        if abs(rotDeg) > 0.01 { ctx.rotate(by: rotDeg * .pi / 180.0) }
        if abs(sx - 1.0) > 0.005 { ctx.scaleBy(x: sx, y: 1.0) }
        // 翻转 Y 轴以抵消 NSView isFlipped == true
        ctx.scaleBy(x: 1.0, y: -1.0)
        let rect = CGRect(x: -w * px, y: -(h * (1.0 - py)), width: w, height: h)
        ctx.interpolationQuality = .high
        ctx.draw(img, in: rect)
        ctx.restoreGState()
    }

    // MARK: - 贝塞尔贴图弯曲手臂（100% 复刻 Windows 版柔润小手）

    private func drawWarpedArms(in ctx: CGContext, physics: CatPhysics, bx: CGFloat, by: CGFloat,
                                gs: CGFloat, sleepS: CGFloat, alpha: CGFloat) {
        guard alpha > 0.01 else { return }
        let lp = physics.leftPaw.point
        let rp = physics.rightPaw.point

        let lsx = bx - 22.0 * gs, lsy = by - 4.0 * gs
        let rsx = bx + 22.0 * gs, rsy = by - 4.0 * gs

        var lx = max(70.0, min(236.0, lp.x))
        var ly = max(206.0, min(272.0, lp.y))
        var rx = max(128.0, min(294.0, rp.x))
        var ry = max(206.0, min(272.0, rp.y))

        if sleepS > 0.35 {
            lx = bx - 34.0 * gs; ly = by + 26.0 * gs
            rx = bx + 34.0 * gs; ry = by + 26.0 * gs
        }

        if let texL = armTextures["arm_L"] {
            drawWarpedSingleArm(in: ctx, tex: texL, sx: lsx, sy: lsy, tx: lx, ty: ly, halfW: cfg.armWidth * gs, alpha: alpha)
        }
        if let texR = armTextures["arm_R"] {
            drawWarpedSingleArm(in: ctx, tex: texR, sx: rsx, sy: rsy, tx: rx, ty: ry, halfW: cfg.armWidth * gs, alpha: alpha)
        }
    }

    private func drawWarpedSingleArm(in ctx: CGContext, tex: RawRGBA, sx: CGFloat, sy: CGFloat,
                                     tx: CGFloat, ty: CGFloat, halfW: CGFloat, alpha: CGFloat) {
        let dx = tx - sx, dy = ty - sy
        let armLen = hypot(dx, dy)
        let tipExt: CGFloat = (armLen < 60.0 && armLen > 0.001) ? 5.5 : 2.5
        let ex = tx + (armLen > 0.001 ? (dx / armLen) * tipExt : 0)
        let ey = ty + (armLen > 0.001 ? (dy / armLen) * tipExt : tipExt)

        let p0 = CGPoint(x: sx, y: sy)
        let p1 = CGPoint(x: sx + dx * 0.28, y: sy + max(10.0, dy * 0.45))
        let p2 = CGPoint(x: sx + dx * 0.72, y: ey - 6.0)
        let p3 = CGPoint(x: ex, y: ey)

        let N = 16
        var leftPts = [CGPoint]()
        var rightPts = [CGPoint]()
        leftPts.reserveCapacity(N + 1)
        rightPts.reserveCapacity(N + 1)

        var minX = CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude

        for i in 0...N {
            let u = CGFloat(i) / CGFloat(N)
            let iu = 1.0 - u
            let cx = iu*iu*iu*p0.x + 3*iu*iu*u*p1.x + 3*iu*u*u*p2.x + u*u*u*p3.x
            let cy = iu*iu*iu*p0.y + 3*iu*iu*u*p1.y + 3*iu*u*u*p2.y + u*u*u*p3.y
            let dxd = 3*iu*iu*(p1.x-p0.x) + 6*iu*u*(p2.x-p1.x) + 3*u*u*(p3.x-p2.x)
            let dyd = 3*iu*iu*(p1.y-p0.y) + 6*iu*u*(p2.y-p1.y) + 3*u*u*(p3.y-p2.y)
            let len = hypot(dxd, dyd)
            let nx = len > 1e-4 ? -dyd / len : 0
            let ny = len > 1e-4 ? dxd / len : 1
            let w = halfW * (0.94 + 0.14 * sin(u * .pi) - 0.12 * u * u)
            let lp = CGPoint(x: cx + nx * w, y: cy + ny * w)
            let rp = CGPoint(x: cx - nx * w, y: cy - ny * w)
            leftPts.append(lp)
            rightPts.append(rp)
            minX = min(minX, min(lp.x, rp.x))
            minY = min(minY, min(lp.y, rp.y))
            maxX = max(maxX, max(lp.x, rp.x))
            maxY = max(maxY, max(lp.y, rp.y))
        }

        let scale: CGFloat = 2.0
        let pad: CGFloat = 2.0
        minX = floor(minX - pad); minY = floor(minY - pad)
        maxX = ceil(maxX + pad);  maxY = ceil(maxY + pad)
        let bw = Int((maxX - minX) * scale)
        let bh = Int((maxY - minY) * scale)
        guard bw > 2, bh > 2, bw < 1024, bh < 1024 else { return }

        var buf = [UInt8](repeating: 0, count: bw * bh * 4)

        func rasterTri(_ a: CGPoint, _ ua: CGFloat, _ va: CGFloat,
                       _ b: CGPoint, _ ub: CGFloat, _ vb: CGFloat,
                       _ c: CGPoint, _ uc: CGFloat, _ vc: CGFloat) {
            let ax = (a.x - minX) * scale, ay = (a.y - minY) * scale
            let bx = (b.x - minX) * scale, by = (b.y - minY) * scale
            let cx = (c.x - minX) * scale, cy = (c.y - minY) * scale
            let area = (bx - ax) * (cy - ay) - (cx - ax) * (by - ay)
            if abs(area) < 1e-4 { return }
            let invArea = 1.0 / area

            let x0 = max(0, Int(floor(min(ax, min(bx, cx)))))
            let x1 = min(bw - 1, Int(ceil(max(ax, max(bx, cx)))))
            let y0 = max(0, Int(floor(min(ay, min(by, cy)))))
            let y1 = min(bh - 1, Int(ceil(max(ay, max(by, cy)))))

            let tw = CGFloat(tex.w - 1)
            let th = CGFloat(tex.h - 1)

            for py in y0...y1 {
                let fy = CGFloat(py) + 0.5
                for px in x0...x1 {
                    let fx = CGFloat(px) + 0.5
                    let w0 = ((bx - fx) * (cy - fy) - (cx - fx) * (by - fy)) * invArea
                    let w1 = ((cx - fx) * (ay - fy) - (ax - fx) * (cy - fy)) * invArea
                    let w2 = 1.0 - w0 - w1
                    if w0 < -1e-4 || w1 < -1e-4 || w2 < -1e-4 { continue }

                    let u = max(0, min(1, w0 * ua + w1 * ub + w2 * uc))
                    let v = max(0, min(1, w0 * va + w1 * vb + w2 * vc))
                    let sxF = u * tw
                    let syF = v * th
                    let ix = min(tex.w - 2, max(0, Int(sxF)))
                    let iy = min(tex.h - 2, max(0, Int(syF)))
                    let txF = sxF - CGFloat(ix)
                    let tyF = syF - CGFloat(iy)

                    let i00 = (iy * tex.w + ix) * 4
                    let i10 = i00 + 4
                    let i01 = i00 + tex.w * 4
                    let i11 = i01 + 4

                    let idx = (py * bw + px) * 4
                    for ch in 0..<4 {
                        let c00 = CGFloat(tex.bytes[i00 + ch])
                        let c10 = CGFloat(tex.bytes[i10 + ch])
                        let c01 = CGFloat(tex.bytes[i01 + ch])
                        let c11 = CGFloat(tex.bytes[i11 + ch])
                        let top = c00 + (c10 - c00) * txF
                        let bot = c01 + (c11 - c01) * txF
                        let val = top + (bot - top) * tyF
                        buf[idx + ch] = UInt8(max(0, min(255, Int(val))))
                    }
                }
            }
        }

        for i in 0..<N {
            let u0 = CGFloat(i) / CGFloat(N)
            let u1 = CGFloat(i + 1) / CGFloat(N)
            let l0 = leftPts[i], r0 = rightPts[i]
            let l1 = leftPts[i + 1], r1 = rightPts[i + 1]
            rasterTri(l0, u0, 0, r0, u0, 1, l1, u1, 0)
            rasterTri(r0, u0, 1, r1, u1, 1, l1, u1, 0)
        }

        let cs = CGColorSpaceCreateDeviceRGB()
        guard let provider = CGDataProvider(data: Data(buf) as CFData),
              let cg = CGImage(
                width: bw, height: bh, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: bw * 4, space: cs,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
              ) else { return }

        ctx.saveGState()
        ctx.setAlpha(alpha)
        ctx.translateBy(x: minX, y: maxY)
        ctx.scaleBy(x: 1.0, y: -1.0)
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: maxX - minX, height: maxY - minY))
        ctx.restoreGState()
    }

    // MARK: - 矢量萌系特效（爱心眼 / 星星眼 / 粉白耳机 / 隐私小锁 / 眩晕眼）

    private func drawPinkHeart(in ctx: CGContext, cx: CGFloat, cy: CGFloat, size: CGFloat) {
        ctx.saveGState()
        let path = CGMutablePath()
        for i in 0...32 {
            let a = CGFloat(i) / 32.0 * .pi * 2.0
            let hx = 16.0 * pow(sin(a), 3) * size / 16.0
            let hy = -(13.0 * cos(a) - 5.0 * cos(2 * a) - 2.0 * cos(3 * a) - cos(4 * a)) * size / 16.0
            if i == 0 { path.move(to: CGPoint(x: cx + hx, y: cy + hy)) }
            else { path.addLine(to: CGPoint(x: cx + hx, y: cy + hy)) }
        }
        path.closeSubpath()
        ctx.addPath(path)
        ctx.setFillColor(NSColor(calibratedRed: 1.0, green: 0.45, blue: 0.68, alpha: 1.0).cgColor)
        ctx.fillPath()
        ctx.addPath(path)
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(1.2)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawGoldStar(in ctx: CGContext, cx: CGFloat, cy: CGFloat, r: CGFloat) {
        ctx.saveGState()
        let path = CGMutablePath()
        for i in 0..<8 {
            let ang = CGFloat(i) * .pi / 4.0 - .pi / 2.0
            let rad = (i % 2 == 0) ? r : r * 0.36
            let pt = CGPoint(x: cx + cos(ang) * rad, y: cy + sin(ang) * rad)
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        ctx.addPath(path)
        ctx.setFillColor(NSColor(calibratedRed: 1.0, green: 0.94, blue: 0.42, alpha: 1.0).cgColor)
        ctx.fillPath()
        ctx.addPath(path)
        ctx.setStrokeColor(NSColor(calibratedRed: 0.96, green: 0.72, blue: 0.14, alpha: 1.0).cgColor)
        ctx.setLineWidth(1.2)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawDizzyEyes(in ctx: CGContext, lx: CGFloat, ly: CGFloat, rx: CGFloat, ry: CGFloat, phase: CGFloat) {
        ctx.saveGState()
        ctx.setStrokeColor(NSColor(calibratedRed: 0.25, green: 0.16, blue: 0.14, alpha: 1.0).cgColor)
        ctx.setLineWidth(2.0)
        for (cx, cy) in [(lx, ly), (rx, ry)] {
            let path = CGMutablePath()
            for i in 0..<24 {
                let u = CGFloat(i) / 23.0
                let a = u * 11.0 + phase * 6.0
                let r = 1.2 + u * 6.5
                let pt = CGPoint(x: cx + cos(a) * r, y: cy + sin(a) * r)
                if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            ctx.addPath(path)
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    private func drawPrivacyPadlock(in ctx: CGContext, cx: CGFloat, cy: CGFloat, gs: CGFloat) {
        ctx.saveGState()
        ctx.translateBy(x: cx, y: cy)
        ctx.scaleBy(x: gs, y: gs)
        // 外圈白边粉底圆徽章
        ctx.setFillColor(NSColor(calibratedRed: 1.0, green: 0.48, blue: 0.68, alpha: 0.96).cgColor)
        ctx.fillEllipse(in: CGRect(x: -11, y: -11, width: 22, height: 22))
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(2.0)
        ctx.strokeEllipse(in: CGRect(x: -11, y: -11, width: 22, height: 22))
        // 锁梁
        ctx.setStrokeColor(NSColor(calibratedRed: 0.24, green: 0.15, blue: 0.18, alpha: 1.0).cgColor)
        ctx.setLineWidth(2.0)
        ctx.addArc(center: CGPoint(x: 0, y: -2), radius: 3.6, startAngle: .pi, endAngle: 0, clockwise: false)
        ctx.strokePath()
        // 锁身
        let bodyRect = CGRect(x: -5.5, y: -1.5, width: 11, height: 8.5)
        let bp = CGPath(roundedRect: bodyRect, cornerWidth: 2.2, cornerHeight: 2.2, transform: nil)
        ctx.addPath(bp)
        ctx.setFillColor(NSColor(calibratedRed: 0.24, green: 0.15, blue: 0.18, alpha: 1.0).cgColor)
        ctx.fillPath()
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillEllipse(in: CGRect(x: -1.3, y: 1.4, width: 2.6, height: 2.6))
        ctx.restoreGState()
    }

    private func drawCuteHeadphones(in ctx: CGContext, ox: CGFloat, oy: CGFloat, gs: CGFloat) {
        ctx.saveGState()
        ctx.translateBy(x: ox, y: oy)
        ctx.scaleBy(x: gs, y: gs)
        // 粉白头梁
        ctx.setStrokeColor(NSColor(calibratedRed: 1.0, green: 0.72, blue: 0.83, alpha: 0.96).cgColor)
        ctx.setLineWidth(6.5)
        ctx.setLineCap(.round)
        ctx.addArc(center: CGPoint(x: 0, y: -10), radius: 52, startAngle: .pi * 1.12, endAngle: .pi * 1.88, clockwise: false)
        ctx.strokePath()
        // 左右粉白耳罩
        for side in [-1.0, 1.0] as [CGFloat] {
            let ex = side * 52.0
            let ey: CGFloat = -2.0
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fillEllipse(in: CGRect(x: ex - 10, y: ey - 16, width: 20, height: 32))
            ctx.setStrokeColor(NSColor(calibratedRed: 0.96, green: 0.56, blue: 0.72, alpha: 1.0).cgColor)
            ctx.setLineWidth(2.6)
            ctx.strokeEllipse(in: CGRect(x: ex - 10, y: ey - 16, width: 20, height: 32))
            ctx.setFillColor(NSColor(calibratedRed: 1.0, green: 0.68, blue: 0.80, alpha: 1.0).cgColor)
            ctx.fillEllipse(in: CGRect(x: ex - 5.5, y: ey - 10, width: 11, height: 20))
        }
        ctx.restoreGState()
    }

    // MARK: - 趴桌旗舰版全脸动效、悬浮道具与加大版 8 态动态小屏幕

    private func getFaceAnchors() -> (exL: CGFloat, exR: CGFloat, ey: CGFloat, mx: CGFloat, my: CGFloat) {
        var exL: CGFloat = -18.8, exR: CGFloat = 28.1, ey: CGFloat = 35.0, mx: CGFloat = 4.4, my: CGFloat = 52.0
        if let p = cfg.parts["eye_L"] { exL = p.dx; ey = p.dy }
        if let p = cfg.parts["eye_R"] { exR = p.dx; ey = (ey + p.dy) * 0.5 }
        if let p = cfg.parts["mouth"] { mx = p.dx; my = p.dy }
        return (exL, exR, ey, mx, my)
    }

    private func drawWavyMouth(in ctx: CGContext, yawRad: CGFloat, pitchRad: CGFloat, gs: CGFloat, t: CGFloat) {
        let a = getFaceAnchors()
        let mx = a.mx * gs + sin(yawRad) * 9.0 * gs
        let my = a.my * gs + sin(pitchRad) * 5.0 * gs
        let w = sin(t * 8.0) * 0.8 * gs
        ctx.saveGState()
        ctx.setStrokeColor(NSColor(calibratedRed: 0.22, green: 0.16, blue: 0.18, alpha: 0.96).cgColor)
        ctx.setLineWidth(2.0 * gs)
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: mx - 6.0 * gs, y: my + w))
        ctx.addLine(to: CGPoint(x: mx - 3.0 * gs, y: my - 2.0 * gs - w))
        ctx.addLine(to: CGPoint(x: mx, y: my + 1.5 * gs + w))
        ctx.addLine(to: CGPoint(x: mx + 3.0 * gs, y: my - 2.0 * gs - w))
        ctx.addLine(to: CGPoint(x: mx + 6.0 * gs, y: my + w))
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawSweatOverlay(in ctx: CGContext, yawRad: CGFloat, pitchRad: CGFloat, gs: CGFloat, t: CGFloat) {
        let a = getFaceAnchors()
        let ox = sin(yawRad) * 9.0 * gs
        let oy = sin(pitchRad) * 5.0 * gs
        ctx.saveGState()
        ctx.setStrokeColor(NSColor(calibratedRed: 0.46, green: 0.60, blue: 0.83, alpha: 0.45).cgColor)
        ctx.setLineWidth(1.6 * gs)
        for i in 0..<4 {
            let lx = (a.exL + CGFloat(i) * 5.0) * gs + ox
            ctx.move(to: CGPoint(x: lx, y: (a.ey - 25.0) * gs + oy))
            ctx.addLine(to: CGPoint(x: lx, y: (a.ey - 13.0) * gs + oy))
        }
        ctx.strokePath()
        let dropY = (t * 14.0).truncatingRemainder(dividingBy: 14.0) * gs
        let sx = (a.exR + 10.0) * gs + ox
        let sy = (a.ey - 18.0) * gs + oy + dropY
        ctx.setFillColor(NSColor(calibratedRed: 0.54, green: 0.84, blue: 1.0, alpha: 0.92).cgColor)
        ctx.fillEllipse(in: CGRect(x: sx - 5.0 * gs, y: sy - 6.0 * gs, width: 10.0 * gs, height: 13.0 * gs))
        ctx.setStrokeColor(NSColor(calibratedRed: 0.23, green: 0.38, blue: 0.62, alpha: 0.95).cgColor)
        ctx.setLineWidth(1.5 * gs)
        ctx.strokeEllipse(in: CGRect(x: sx - 5.0 * gs, y: sy - 6.0 * gs, width: 10.0 * gs, height: 13.0 * gs))
        ctx.restoreGState()
    }

    private func drawCryOverlay(in ctx: CGContext, yawRad: CGFloat, pitchRad: CGFloat, gs: CGFloat, t: CGFloat) {
        let a = getFaceAnchors()
        let ox = sin(yawRad) * 9.0 * gs
        let oy = sin(pitchRad) * 5.0 * gs
        let exL = a.exL * gs + ox, exR = a.exR * gs + ox, ey = a.ey * gs + oy
        let es = max(0.72, min(1.05, (a.exR - a.exL) / 46.9))
        ctx.saveGState()
        ctx.setStrokeColor(NSColor(calibratedRed: 0.19, green: 0.13, blue: 0.14, alpha: 0.98).cgColor)
        ctx.setLineWidth(3.0 * gs)
        ctx.setLineCap(.round); ctx.setLineJoin(.round)
        ctx.move(to: CGPoint(x: exL - 8.5 * es * gs, y: ey - 5.5 * es * gs))
        ctx.addLine(to: CGPoint(x: exL + 6.5 * es * gs, y: ey))
        ctx.addLine(to: CGPoint(x: exL - 8.5 * es * gs, y: ey + 5.5 * es * gs))
        ctx.move(to: CGPoint(x: exR + 8.5 * es * gs, y: ey - 5.5 * es * gs))
        ctx.addLine(to: CGPoint(x: exR - 6.5 * es * gs, y: ey))
        ctx.addLine(to: CGPoint(x: exR + 8.5 * es * gs, y: ey + 5.5 * es * gs))
        ctx.strokePath()
        for side in 0..<2 {
            let bx = (side == 0) ? (exL - 7.0 * es * gs) : (exR + 7.0 * es * gs)
            for k in 0..<2 {
                let phase = (t * 2.2 + CGFloat(k) * 0.5 + CGFloat(side) * 0.2).truncatingRemainder(dividingBy: 1.0)
                let ty = ey + 6.0 * gs + phase * 18.0 * gs
                let tx = bx + (side == 0 ? -1.0 : 1.0) * phase * 3.5 * gs
                let al = 0.92 * (1.0 - phase * 0.7)
                ctx.setFillColor(NSColor(calibratedRed: 0.57, green: 0.85, blue: 1.0, alpha: al).cgColor)
                ctx.fillEllipse(in: CGRect(x: tx - 3.2 * gs, y: ty - 3.8 * gs, width: 6.4 * gs, height: 7.6 * gs))
            }
        }
        ctx.setStrokeColor(NSColor(calibratedRed: 0.23, green: 0.15, blue: 0.16, alpha: 0.96).cgColor)
        ctx.setLineWidth(2.1 * gs)
        ctx.addArc(center: CGPoint(x: a.mx * gs + ox, y: (a.my + 2.5) * gs + oy), radius: 5.5 * gs, startAngle: .pi * 1.15, endAngle: .pi * 1.85, clockwise: false)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawFeedWatermelonOverlay(in ctx: CGContext, yawRad: CGFloat, pitchRad: CGFloat, gs: CGFloat, elapsed: CGFloat, t: CGFloat) {
        let a = getFaceAnchors()
        let ox = sin(yawRad) * 9.0 * gs
        let oy = sin(pitchRad) * 5.0 * gs
        let mx = a.mx * gs + ox
        let my = a.my * gs + oy

        ctx.saveGState()
        if elapsed < 0.95 {
            ctx.setFillColor(NSColor(calibratedRed: 0.97, green: 0.58, blue: 0.66, alpha: 1.0).cgColor)
            ctx.fillEllipse(in: CGRect(x: mx - 4.5 * gs, y: my - 3.2 * gs, width: 9.0 * gs, height: 7.2 * gs))
        } else if elapsed < 2.75 {
            let chew = sin(t * 11.0)
            ctx.setFillColor(NSColor(calibratedRed: 1.0, green: 0.60, blue: 0.71, alpha: 0.45).cgColor)
            ctx.fillEllipse(in: CGRect(x: (a.exL - 11.0) * gs + ox, y: (a.ey + 7.0) * gs + oy, width: 16.0 * gs, height: 10.5 * gs))
            ctx.fillEllipse(in: CGRect(x: (a.exR - 4.0) * gs + ox, y: (a.ey + 7.0) * gs + oy, width: 16.0 * gs, height: 10.5 * gs))
            let mh = (2.6 + 2.8 * max(0, chew)) * gs
            ctx.setFillColor(NSColor(calibratedRed: 0.96, green: 0.58, blue: 0.66, alpha: 1.0).cgColor)
            ctx.fillEllipse(in: CGRect(x: mx - 4.2 * gs, y: my - mh * 0.5, width: 8.4 * gs, height: mh))
        }
        ctx.restoreGState()

        if elapsed > 3.25 { return }
        var slideIn = max(0, min(1, elapsed / 0.55))
        slideIn = 1.0 - (1.0 - slideIn) * (1.0 - slideIn)
        let slideOut: CGFloat = (elapsed > 2.55) ? max(0, min(1, (elapsed - 2.55) / 0.65)) : 0.0
        let alpha = max(0, min(1, slideIn * (1.0 - slideOut)))
        if alpha <= 0.02 { return }

        let wx = mx + (1.0 - slideIn) * 38.0 * gs
        let wy = my + 12.0 * gs + (1.0 - slideIn) * 26.0 * gs + slideOut * 28.0 * gs
        let wRot = ((1.0 - slideIn) * 18.0 - 4.0 + slideOut * 14.0) * .pi / 180.0

        ctx.saveGState()
        ctx.translateBy(x: wx, y: wy)
        ctx.rotate(by: wRot)
        let rw = 24.0 * gs
        func fillSemi(_ rad: CGFloat, _ col: NSColor) {
            ctx.beginPath()
            ctx.move(to: .zero)
            ctx.addArc(center: .zero, radius: rad, startAngle: 0, endAngle: .pi, clockwise: false)
            ctx.closePath()
            ctx.setFillColor(col.cgColor)
            ctx.fillPath()
        }
        fillSemi(rw, NSColor(calibratedRed: 0.30, green: 0.72, blue: 0.40, alpha: alpha))
        fillSemi(rw * 0.88, NSColor(calibratedRed: 0.95, green: 0.99, blue: 0.91, alpha: alpha))
        fillSemi(rw * 0.79, NSColor(calibratedRed: 1.0, green: 0.36, blue: 0.42, alpha: alpha))
        ctx.beginPath()
        ctx.move(to: CGPoint(x: -rw, y: 0))
        ctx.addArc(center: .zero, radius: rw, startAngle: 0, endAngle: .pi, clockwise: false)
        ctx.closePath()
        ctx.setStrokeColor(NSColor(calibratedRed: 0.23, green: 0.16, blue: 0.18, alpha: alpha).cgColor)
        ctx.setLineWidth(2.0 * gs)
        ctx.strokePath()
        ctx.setFillColor(NSColor(calibratedRed: 0.21, green: 0.15, blue: 0.16, alpha: alpha).cgColor)
        for (sx, sy) in [(-11.0, 5.5), (-5.0, 9.5), (0.5, 6.0), (6.0, 9.2), (11.0, 5.2)] as [(CGFloat, CGFloat)] {
            ctx.fillEllipse(in: CGRect(x: sx * gs - 1.5 * gs, y: sy * gs - 2.2 * gs, width: 3.0 * gs, height: 4.4 * gs))
        }
        ctx.restoreGState()
    }

    private func drawCuteGlasses(in ctx: CGContext, yawRad: CGFloat, pitchRad: CGFloat, gs: CGFloat, t: CGFloat) {
        let a = getFaceAnchors()
        let ox = sin(yawRad) * 9.5 * gs
        let oy = sin(pitchRad) * 5.5 * gs
        let exL = a.exL * gs + ox, exR = a.exR * gs + ox, ey = a.ey * gs + oy
        let halfSpan = max(12.0, (a.exR - a.exL) * 0.5)
        let rx = min(15.5, halfSpan * 0.72) * gs
        let ry = rx * 0.90
        ctx.saveGState()
        ctx.setFillColor(NSColor(calibratedRed: 0.82, green: 0.91, blue: 1.0, alpha: 0.18).cgColor)
        ctx.fillEllipse(in: CGRect(x: exL - rx, y: ey - ry, width: rx * 2, height: ry * 2))
        ctx.fillEllipse(in: CGRect(x: exR - rx, y: ey - ry, width: rx * 2, height: ry * 2))
        ctx.setStrokeColor(NSColor(calibratedRed: 0.46, green: 0.36, blue: 0.66, alpha: 0.96).cgColor)
        ctx.setLineWidth(2.3 * gs)
        ctx.strokeEllipse(in: CGRect(x: exL - rx, y: ey - ry, width: rx * 2, height: ry * 2))
        ctx.strokeEllipse(in: CGRect(x: exR - rx, y: ey - ry, width: rx * 2, height: ry * 2))
        ctx.move(to: CGPoint(x: exL + rx, y: ey - 1.0 * gs))
        ctx.addLine(to: CGPoint(x: exR - rx, y: ey - 1.0 * gs))
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawHoloScreens(in ctx: CGContext, t: CGFloat, gs: CGFloat, alpha: CGFloat) {
        let panels: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (72, 102, 56, 40, -10),
            (292, 118, 58, 42, 9),
            (62, 178, 46, 32, -6),
        ]
        for (i, (cx, cy, w, h, deg)) in panels.enumerated() {
            ctx.saveGState()
            let bob = sin(t * 2.6 + CGFloat(i) * 1.9) * 3.8 * gs
            ctx.translateBy(x: cx, y: cy + bob)
            ctx.rotate(by: deg * .pi / 180.0)
            let r = CGRect(x: -w * 0.5, y: -h * 0.5, width: w, height: h)
            ctx.setFillColor(NSColor(calibratedRed: 0.61, green: 0.81, blue: 1.0, alpha: 0.36 * alpha).cgColor)
            ctx.fill(r)
            ctx.setStrokeColor(NSColor(calibratedRed: 0.85, green: 0.94, blue: 1.0, alpha: 0.82 * alpha).cgColor)
            ctx.setLineWidth(1.5 * gs)
            ctx.stroke(r)
            ctx.restoreGState()
        }
    }

    private func drawFloatingTablet(in ctx: CGContext, t: CGFloat, gs: CGFloat, alpha: CGFloat) {
        ctx.saveGState()
        let bob = sin(t * 2.4) * 3.5 * gs
        ctx.translateBy(x: 68.0, y: 158.0 + bob)
        ctx.rotate(by: -12.0 * .pi / 180.0)
        let r = CGRect(x: -36 * gs, y: -48 * gs, width: 72 * gs, height: 96 * gs)
        let p = CGPath(roundedRect: r, cornerWidth: 8 * gs, cornerHeight: 8 * gs, transform: nil)
        ctx.addPath(p)
        ctx.setFillColor(NSColor(calibratedRed: 0.24, green: 0.28, blue: 0.45, alpha: 0.88 * alpha).cgColor)
        ctx.fillPath()
        ctx.addPath(p)
        ctx.setStrokeColor(NSColor(calibratedRed: 0.78, green: 0.88, blue: 1.0, alpha: 0.95 * alpha).cgColor)
        ctx.setLineWidth(2.0 * gs)
        ctx.strokePath()
        ctx.restoreGState()
    }

    // 左下角加大版狐耳小屏幕实时动态联动（8 大状态！）
    private func drawMiniScreenDynamic(in ctx: CGContext, physics: CatPhysics, settings: CatSettings,
                                       activeExpr: Int, sleepS: CGFloat, happy: CGFloat, typingEnergy: CGFloat,
                                       t: CGFloat, gs: CGFloat) {
        let sx = -95.0 * gs, sy = 25.0 * gs, sw = 39.0 * gs, sh = 20.5 * gs
        ctx.saveGState()
        ctx.translateBy(x: sx, y: sy)

        let drawScreenText = { (text: String, col: NSColor, fontSz: CGFloat) in
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.boldSystemFont(ofSize: fontSz * gs),
                .foregroundColor: col
            ]
            let sz = (text as NSString).size(withAttributes: attrs)
            (text as NSString).draw(at: NSPoint(x: -sz.width * 0.5, y: -sz.height * 0.5), withAttributes: attrs)
            NSGraphicsContext.restoreGraphicsState()
        }

        if isPasswordActive {
            drawScreenText("LOCK", NSColor(calibratedRed: 1.0, green: 0.62, blue: 0.72, alpha: 1.0), 9.0)
        } else if sleepS > 0.55 {
            drawScreenText("Zzz", NSColor(calibratedRed: 0.65, green: 0.86, blue: 1.0, alpha: 1.0), 9.5)
        } else if settings.autoHeadphonesOnMusic && physics.isMusicPlaying {
            let cols: [NSColor] = [
                NSColor(calibratedRed: 1.0, green: 0.55, blue: 0.78, alpha: 1.0),
                NSColor(calibratedRed: 0.78, green: 0.62, blue: 1.0, alpha: 1.0),
                NSColor(calibratedRed: 0.55, green: 0.85, blue: 1.0, alpha: 1.0),
                NSColor(calibratedRed: 0.78, green: 0.62, blue: 1.0, alpha: 1.0),
                NSColor(calibratedRed: 1.0, green: 0.55, blue: 0.78, alpha: 1.0),
            ]
            for i in 0..<5 {
                let h = (4.5 + 8.5 * abs(sin(t * 9.5 + CGFloat(i) * 1.15))) * gs
                let bx = (-13.5 + CGFloat(i) * 6.0) * gs
                ctx.setFillColor(cols[i].cgColor)
                ctx.fill(CGRect(x: bx, y: sh * 0.38 - h, width: 4.0 * gs, height: h))
            }
        } else if activeExpr == 8 {
            drawScreenText("好甜♥", NSColor(calibratedRed: 1.0, green: 0.58, blue: 0.72, alpha: 1.0), 9.0)
        } else if activeExpr == 7 {
            drawScreenText("T_T", NSColor(calibratedRed: 0.60, green: 0.86, blue: 1.0, alpha: 1.0), 9.5)
        } else if activeExpr == 6 {
            drawScreenText("QAQ", NSColor(calibratedRed: 0.68, green: 0.86, blue: 1.0, alpha: 1.0), 9.2)
        } else if activeExpr == 1 || happy > 0.35 {
            drawScreenText("♥ ♥", NSColor(calibratedRed: 1.0, green: 0.56, blue: 0.76, alpha: 1.0), 9.5)
        } else if activeExpr == 2 {
            drawScreenText("★ ★", NSColor(calibratedRed: 1.0, green: 0.90, blue: 0.45, alpha: 1.0), 9.5)
        } else if typingEnergy > 0.18 {
            ctx.setStrokeColor(NSColor(calibratedRed: 0.52, green: 0.90, blue: 1.0, alpha: 1.0).cgColor)
            ctx.setLineWidth(1.8 * gs)
            ctx.setLineCap(.round)
            for i in 0...14 {
                let u = CGFloat(i) / 14.0
                let wx = -sw * 0.42 + u * sw * 0.84
                let wy = sin(u * 8.5 + t * 18.0) * 5.2 * gs
                if i == 0 { ctx.move(to: CGPoint(x: wx, y: wy)) } else { ctx.addLine(to: CGPoint(x: wx, y: wy)) }
            }
            ctx.strokePath()
        } else {
            let txt = (Int(t * 0.5) % 2 == 0) ? ">ω<" : "^ω^"
            drawScreenText(txt, NSColor(calibratedRed: 0.82, green: 0.92, blue: 1.0, alpha: 1.0), 9.5)
        }
        ctx.restoreGState()
    }

    // MARK: - 工具函数

    private func smoothstep(_ e0: CGFloat, _ e1: CGFloat, _ x: CGFloat) -> CGFloat {
        let t = max(0, min(1, (x - e0) / (e1 - e0)))
        return t * t * (3 - 2 * t)
    }

    private func findCharacterDir() -> URL? {
        if let res = Bundle.main.resourceURL {
            let bundled = res.appendingPathComponent("character")
            if FileManager.default.fileExists(atPath: bundled.appendingPathComponent("character.json").path) {
                return bundled
            }
        }
        let exeDir = Bundle.main.bundleURL.deletingLastPathComponent()
        let sibling = exeDir.appendingPathComponent("character")
        if FileManager.default.fileExists(atPath: sibling.appendingPathComponent("character.json").path) {
            return sibling
        }
        return nil
    }

    private func extractPremulRGBA(from cgImg: CGImage) -> RawRGBA? {
        let w = cgImg.width
        let h = cgImg.height
        guard w > 0, h > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let c = CGContext(
            data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        c.draw(cgImg, in: CGRect(x: 0, y: 0, width: w, height: h))
        return RawRGBA(w: w, h: h, bytes: bytes)
    }
}
