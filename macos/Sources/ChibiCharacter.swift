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
    var showHeadphones: Bool = true
    var showMouseHand: Bool = true
    var parts: [String: ChibiPartConfig] = [:]
}

// MARK: - 通用 3D 分层角色渲染引擎 (macOS CoreGraphics 版)

final class ChibiEngine {
    static let shared = ChibiEngine()

    private(set) var cfg = ChibiCharacterConfig()
    private(set) var images: [String: CGImage] = [:]
    private(set) var armTextures: [String: RawRGBA] = [:]
    private var loaded = false

    // 双击互动表情状态：0=无, 1=粉红爱心眼, 2=闪亮星星眼, 3=月牙笑眼歪头, 5=鼠标双击聚焦星星眼
    var dblExprMode: Int = 0
    var dblExprUntil: CGFloat = 0
    private var lastHeadExprCycle: Int = 0

    struct RawRGBA {
        let w: Int
        let h: Int
        let bytes: [UInt8] // Premultiplied RGBA8888
    }

    var displayName: String {
        cfg.name.isEmpty ? "ChibiPet" : cfg.name
    }

    var isPasswordActive: Bool {
        IsSecureEventInputEnabled()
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

    func triggerHeadDoubleClick(nowTime: CGFloat) {
        lastHeadExprCycle = (lastHeadExprCycle % 3) + 1
        dblExprMode = lastHeadExprCycle
        dblExprUntil = nowTime + 3.2
    }

    func triggerBodyDoubleClick(nowTime: CGFloat) {
        dblExprMode = 5
        dblExprUntil = nowTime + 2.5
    }

    func hitTest(point p: CGPoint, physics: CatPhysics) -> CatHitZone {
        let hx = cfg.headX + physics.bodyShiftX.value
        let hy = cfg.headY
        let hdx = (p.x - hx) / 58.0
        let hdy = (p.y - hy) / 52.0
        if hdx * hdx + hdy * hdy <= 1.0 { return .head }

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
        let scruff = max(0, min(1, physics.scruffDrag.value))
        let scruffS = smoothstep(0, 1, scruff)
        let dragSwing = physics.scruffSwing.value * scruffS
        let sleepS = smoothstep(0.35, 0.90, physics.sleepiness)
        let dizzy = max(0, min(1, physics.dizzyIntensity.value))
        let petHead = max(0, min(1, physics.petHeadIntensity))
        let anger = max(0, min(1, physics.angerIntensity.value))
        let pwdClosed = isPasswordActive

        let activeDblExpr = (dblExprMode != 0 && t < dblExprUntil && !pwdClosed && sleepS < 0.3 && dizzy < 0.3) ? dblExprMode : 0
        let musicBob: CGFloat = (settings.autoHeadphonesOnMusic && physics.isMusicPlaying) ? sin(t * 7.5) * 3.0 : 0.0

        let bx = cfg.bodyX + physics.bodyShiftX.value + dragSwing * 14.0
        let by = cfg.bodyY + breath * 1.1 - scruffS * 20.0 + sleepS * 5.0

        let yawNorm = max(-1, min(1, physics.headYaw.value))
        let pitchNorm = max(-1, min(1, physics.headPitch.value))
        let hx = cfg.headX + physics.bodyShiftX.value + physics.bodyTilt.value * 20.0 + yawNorm * 7.5 + dragSwing * 8.0
        let hy = cfg.headY + physics.headOffsetY.value + pitchNorm * 4.5 + breath * 1.3 - scruffS * 22.0 + sleepS * 8.0 + musicBob

        let dblTiltDeg: CGFloat = (activeDblExpr == 3) ? sin(t * 7.5) * 8.5 : 0.0
        let headAngleDeg = physics.headTilt.value * 57.29578 * 0.72 + yawNorm * cfg.tiltDeg * 0.35 - dragSwing * 16.0 + dblTiltDeg
        let yawRad = yawNorm * 0.42
        let pitchRad = pitchNorm * 0.32
        let earSwing = physics.earTwitch.value * cfg.earSwingDeg + sin(t * 2.2) * 1.6 + dragSwing * 10.0

        // 1. 身体层
        ctx.saveGState()
        ctx.translateBy(x: bx, y: by)
        ctx.rotate(by: (physics.bodyTilt.value * 0.35 - dragSwing * 0.28))
        if scruffS > 0.45, images["lift_body"] != nil {
            drawPart(in: ctx, name: "lift_body", ox: 0, oy: 0, gs: gs)
        } else {
            drawPart(in: ctx, name: "body", ox: 0, oy: 0, gs: gs)
        }
        ctx.restoreGState()

        // 2. 头部 + 3D 五官 + 表情 + 耳机 + 防偷窥小锁
        ctx.saveGState()
        ctx.translateBy(x: hx, y: hy)
        ctx.rotate(by: headAngleDeg * .pi / 180.0)

        // 双耳（使用与头部同步的视差）
        drawPart(in: ctx, name: "ear_L",
                 ox: yawNorm * cfg.yawRange * (cfg.parts["ear_L"]?.parallax ?? 0.6),
                 oy: pitchNorm * cfg.pitchRange * (cfg.parts["ear_L"]?.parallax ?? 0.6),
                 gs: gs, rotDeg: -earSwing * 0.55)
        drawPart(in: ctx, name: "ear_R",
                 ox: yawNorm * cfg.yawRange * (cfg.parts["ear_R"]?.parallax ?? 0.6),
                 oy: pitchNorm * cfg.pitchRange * (cfg.parts["ear_R"]?.parallax ?? 0.6),
                 gs: gs, rotDeg: earSwing * 0.55)

        // 空白圆脸
        let headPx = cfg.parts["head"]?.parallax ?? 0.6
        drawPart(in: ctx, name: "head",
                 ox: yawNorm * cfg.yawRange * headPx,
                 oy: pitchNorm * cfg.pitchRange * headPx,
                 gs: gs)

        // 额头眉毛 / 刘海 (hair_front)
        if let hf = cfg.parts["hair_front"] {
            let p3 = projectFace3D(x: hf.dx, y: hf.dy, yaw: yawRad, pitch: pitchRad, depthScale: 1.04)
            drawPartAt(in: ctx, name: "hair_front", cx: p3.x, cy: p3.y, gs: gs, sx: p3.sx)
        }

        // 嘴巴
        if let mp = cfg.parts["mouth"] {
            let p3 = projectFace3D(x: mp.dx, y: mp.dy, yaw: yawRad, pitch: pitchRad, depthScale: 1.06)
            if (petHead > 0.45 || activeDblExpr == 3) && images["mouth_happy"] != nil {
                drawPartAt(in: ctx, name: "mouth_happy", cx: p3.x, cy: p3.y, gs: gs, sx: p3.sx)
            } else {
                drawPartAt(in: ctx, name: "mouth", cx: p3.x, cy: p3.y, gs: gs, sx: p3.sx)
            }
        }

        // 眼睛状态机
        let gaze = physics.eyeGaze.point
        let eyesClosed = pwdClosed || sleepS > 0.45 || physics.blinkProgress > 0.55
        let eyesHappy = !pwdClosed && (petHead > 0.35 || activeDblExpr == 3)

        let eL = cfg.parts["eye_L"] ?? ChibiPartConfig(file: "eye_L.png", dx: -16, dy: 0)
        let eR = cfg.parts["eye_R"] ?? ChibiPartConfig(file: "eye_R.png", dx: 16, dy: 0)
        let pL = projectFace3D(x: eL.dx, y: eL.dy, yaw: yawRad, pitch: pitchRad, depthScale: 1.0)
        let pR = projectFace3D(x: eR.dx, y: eR.dy, yaw: yawRad, pitch: pitchRad, depthScale: 1.0)

        if dizzy > 0.35 {
            drawDizzyEyes(in: ctx, lx: pL.x, ly: pL.y, rx: pR.x, ry: pR.y, phase: physics.dizzyPhase)
        } else if eyesClosed {
            drawPartAt(in: ctx, name: "eye_closed_L", cx: pL.x, cy: pL.y, gs: gs, sx: pL.sx)
            drawPartAt(in: ctx, name: "eye_closed_R", cx: pR.x, cy: pR.y, gs: gs, sx: pR.sx)
        } else if eyesHappy {
            drawPartAt(in: ctx, name: "eye_happy_L", cx: pL.x, cy: pL.y, gs: gs, sx: pL.sx)
            drawPartAt(in: ctx, name: "eye_happy_R", cx: pR.x, cy: pR.y, gs: gs, sx: pR.sx)
        } else {
            drawPartAt(in: ctx, name: "eye_L", cx: pL.x, cy: pL.y, gs: gs, sx: pL.sx)
            drawPartAt(in: ctx, name: "eye_R", cx: pR.x, cy: pR.y, gs: gs, sx: pR.sx)
            let gx = gaze.x * cfg.gazeRangeX
            let gy = gaze.y * cfg.gazeRangeY
            drawPartAt(in: ctx, name: "pupil_L", cx: pL.x + gx, cy: pL.y + gy, gs: gs, sx: pL.sx)
            drawPartAt(in: ctx, name: "pupil_R", cx: pR.x + gx, cy: pR.y + gy, gs: gs, sx: pR.sx)

            if activeDblExpr == 1 {
                // 粉红爱心眼
                drawPinkHeart(in: ctx, cx: pL.x, cy: pL.y, size: 6.2)
                drawPinkHeart(in: ctx, cx: pR.x, cy: pR.y, size: 6.2)
            } else if activeDblExpr == 2 || activeDblExpr == 5 {
                // 金色闪亮星星眼
                let pulse = 1.0 + 0.14 * sin(t * 14.0)
                drawGoldStar(in: ctx, cx: pL.x, cy: pL.y, r: 7.2 * pulse)
                drawGoldStar(in: ctx, cx: pR.x, cy: pR.y, r: 7.2 * pulse)
            }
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

        // 3. 同画风曲线弯曲手臂（牢牢连着身体 + 握鼠标 + 敲键盘）
        if scruffS < 0.45 {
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
