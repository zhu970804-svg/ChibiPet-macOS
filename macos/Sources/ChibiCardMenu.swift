import AppKit
import CoreGraphics
import Foundation

// MARK: - 100% 对齐 Windows 版的暗色圆角卡片式控制面板 (macOS 原生 NSPanel)

struct ChibiCardState {
    var displayName: String = "乌萨奇"
    var statusText: String = "监听中"
    var totalKeys: Int = 0
    var kpm: Int = 0
    var pets: Int = 0
    var passwordPrivacy: Bool = true
    var showKeyBadges: Bool = true
    var fullClickThrough: Bool = false
    var alwaysOnTop: Bool = true
    var autoHeadphones: Bool = true
    var flipHorizontal: Bool = false
    var levelKeyboard: Bool = true
    var scale: CGFloat = 1.0
    var keyboardFacingViewer: Bool = false
    var keyboardTheme: KeyboardTheme = .retroCream
    var mouseTheme: Int = 3
    var obsCaptureMode: Int = 0
    var isVisible: Bool = true
    var deskMode: Bool = false
    var deskTheme: Int = 0
    var wearGlasses: Bool = false
    var autoMicroExpr: Bool = true
}

enum ChibiCardAction {
    case togglePasswordPrivacy
    case toggleKeyBadges
    case toggleClickThrough
    case toggleAlwaysOnTop
    case toggleHeadphones
    case toggleFlip
    case toggleLevelKeyboard
    case setScale(CGFloat)
    case setKeyboardFacingViewer(Bool)
    case setKeyboardTheme(KeyboardTheme)
    case setMouseTheme(Int)
    case setObsMode(Int)
    case setDeskTheme(Int)
    case triggerExpr(Int)
    case toggleGlasses
    case toggleAutoMicroExpr
    case reloadCharacter
    case toggleVisible
    case quitApp
}

final class ChibiCardMenuController {
    static let shared = ChibiCardMenuController()

    private var panel: NSPanel?
    private var cardView: ChibiCardMenuView?
    private var outsideMonitor: Any?
    private var localMonitor: Any?
    private var onAction: ((ChibiCardAction) -> Void)?
    private var stateProvider: (() -> ChibiCardState)?

    var isOpen: Bool {
        panel?.isVisible ?? false
    }

    func show(at screenPt: NSPoint, stateProvider: @escaping () -> ChibiCardState, onAction: @escaping (ChibiCardAction) -> Void) {
        close()
        self.stateProvider = stateProvider
        self.onAction = onAction

        let st0 = stateProvider()
        let w: CGFloat = 310
        let h: CGFloat = st0.deskMode ? 698 : 690

        // 智能贴边定位（绝不跑出屏幕外）
        let screenFrame = NSScreen.screens.first(where: { $0.frame.contains(screenPt) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        var x = screenPt.x + 10
        var y = screenPt.y - h + 24
        if x + w > screenFrame.maxX - 8 { x = screenPt.x - w - 10 }
        if x < screenFrame.minX + 8 { x = screenFrame.minX + 8 }
        if y < screenFrame.minY + 8 { y = screenFrame.minY + 8 }
        if y + h > screenFrame.maxY - 8 { y = screenFrame.maxY - h - 8 }

        let p = NSPanel(
            contentRect: CGRect(x: x, y: y, width: w, height: h),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 2)
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        p.isReleasedWhenClosed = false

        let view = ChibiCardMenuView(frame: CGRect(x: 0, y: 0, width: w, height: h))
        view.state = stateProvider()
        view.onClickAction = { [weak self] action in
            guard let self else { return }
            self.onAction?(action)
            switch action {
            case .quitApp, .toggleVisible:
                self.close()
            default:
                if let sp = self.stateProvider {
                    self.cardView?.state = sp()
                    self.cardView?.needsDisplay = true
                }
            }
        }
        view.onClose = { [weak self] in self?.close() }
        view.onAbout = { [weak self] in
            let name = self?.cardView?.state.displayName ?? "ChibiPet"
            self?.close()
            ChibiAboutPanelController.shared.show(petName: name)
        }
        p.contentView = view
        p.orderFrontRegardless()

        self.panel = p
        self.cardView = view

        // 点击卡片外部自动收起
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.close()
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] ev in
            guard let self, let panel = self.panel else { return ev }
            if ev.type == .keyDown && ev.keyCode == 53 { // ESC
                self.close()
                return nil
            }
            if ev.window !== panel {
                self.close()
            }
            return ev
        }
    }

    func close() {
        if let m = outsideMonitor { NSEvent.removeMonitor(m); outsideMonitor = nil }
        if let m = localMonitor { NSEvent.removeMonitor(m); localMonitor = nil }
        panel?.orderOut(nil)
        panel = nil
        cardView = nil
    }
}

private final class ChibiCardMenuView: NSView {
    override var isFlipped: Bool { true }

    var state = ChibiCardState()
    var onClickAction: ((ChibiCardAction) -> Void)?
    var onClose: (() -> Void)?
    var onAbout: (() -> Void)?

    private struct HitZone {
        let rect: CGRect
        let action: ChibiCardAction?
        let isClose: Bool
        let isAbout: Bool
    }
    private var zones: [HitZone] = []
    private var hoverIdx: Int = -1
    private var trackingAreaRef: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingAreaRef { removeTrackingArea(ta) }
        let ta = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(ta)
        trackingAreaRef = ta
    }

    override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let idx = zones.firstIndex(where: { $0.rect.contains(pt) }) ?? -1
        if idx != hoverIdx {
            hoverIdx = idx
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        if hoverIdx != -1 {
            hoverIdx = -1
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        for z in zones where z.rect.contains(pt) {
            if z.isClose {
                onClose?()
            } else if z.isAbout {
                onAbout?()
            } else if let act = z.action {
                onClickAction?(act)
            }
            return
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        zones.removeAll()

        let w = bounds.width
        let h = bounds.height

        // 1. 暗色圆角主背景 + 细边框
        let bgPath = CGPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), cornerWidth: 18, cornerHeight: 18, transform: nil)
        ctx.addPath(bgPath)
        ctx.setFillColor(NSColor(calibratedRed: 0.11, green: 0.12, blue: 0.16, alpha: 0.96).cgColor)
        ctx.fillPath()
        ctx.addPath(bgPath)
        ctx.setStrokeColor(NSColor(calibratedRed: 0.28, green: 0.30, blue: 0.38, alpha: 0.85).cgColor)
        ctx.setLineWidth(1.2)
        ctx.strokePath()

        let pad: CGFloat = 16
        let innerW = w - pad * 2

        // 2. 顶部粉色角色徽章 + 右上角关闭按钮
        let badgeRect = CGRect(x: pad, y: 14, width: 136, height: 30)
        drawPill(ctx, rect: badgeRect, radius: 12,
                 fill: NSColor(calibratedRed: 1.0, green: 0.62, blue: 0.77, alpha: 1.0),
                 stroke: nil)
        drawCenteredText("♥ \(state.displayName)", in: badgeRect, size: 14, bold: true,
                         color: NSColor(calibratedRed: 0.18, green: 0.08, blue: 0.13, alpha: 1.0))

        // 右上角「关于」小按钮（与关闭按钮并排，点击弹出粉白版权弹窗！）
        let aboutRect = CGRect(x: w - pad - 26 - 48, y: 16, width: 42, height: 26)
        let aboutIdx = zones.count
        zones.append(HitZone(rect: aboutRect, action: nil, isClose: false, isAbout: true))
        drawPill(ctx, rect: aboutRect, radius: 9,
                 fill: NSColor(calibratedRed: 1.0, green: 0.56, blue: 0.74, alpha: hoverIdx == aboutIdx ? 0.34 : 0.20),
                 stroke: NSColor(calibratedRed: 1.0, green: 0.68, blue: 0.82, alpha: 0.78))
        drawCenteredText("关于", in: aboutRect, size: 11.5, bold: true,
                         color: NSColor(calibratedRed: 1.0, green: 0.84, blue: 0.91, alpha: 1.0))

        let closeRect = CGRect(x: w - pad - 26, y: 16, width: 26, height: 26)
        let closeIdx = zones.count
        zones.append(HitZone(rect: closeRect, action: nil, isClose: true, isAbout: false))
        if hoverIdx == closeIdx {
            drawPill(ctx, rect: closeRect, radius: 8, fill: NSColor(white: 1.0, alpha: 0.12), stroke: nil)
        }
        drawCenteredText("×", in: closeRect, size: 16, bold: false, color: NSColor(white: 0.72, alpha: 1.0))

        // 实时状态行
        let statStr = "● \(state.statusText) · 击键 \(state.totalKeys) · KPM \(state.kpm) · 摸头 \(state.pets)"
        drawLeftText(statStr, x: pad + 2, y: 51, size: 11, bold: false,
                     color: NSColor(calibratedRed: 0.68, green: 0.71, blue: 0.82, alpha: 1.0))

        // 分割线
        ctx.setFillColor(NSColor(white: 1.0, alpha: 0.09).cgColor)
        ctx.fill(CGRect(x: pad, y: 72, width: innerW, height: 1))

        // 3. 7 项开关列表
        let toggles: [(String, Bool, ChibiCardAction)] = [
            ("输密码自动闭眼防偷窥", state.passwordPrivacy, .togglePasswordPrivacy),
            ("悬浮按键气泡", state.showKeyBadges, .toggleKeyBadges),
            ("锁定鼠标穿透 (Option 解锁)", state.fullClickThrough, .toggleClickThrough),
            ("始终置顶显示", state.alwaysOnTop, .toggleAlwaysOnTop),
            ("听歌自动戴耳机", state.autoHeadphones, .toggleHeadphones),
            ("水平镜像翻转", state.flipHorizontal, .toggleFlip),
            ("键盘水平摆放", state.levelKeyboard, .toggleLevelKeyboard),
        ]
        var y: CGFloat = 80
        for (title, on, act) in toggles {
            let rowRect = CGRect(x: pad - 4, y: y, width: innerW + 8, height: 30)
            let zIdx = zones.count
            zones.append(HitZone(rect: rowRect, action: act, isClose: false, isAbout: false))
            if hoverIdx == zIdx {
                drawPill(ctx, rect: rowRect, radius: 8, fill: NSColor(white: 1.0, alpha: 0.08), stroke: nil)
            }
            drawLeftText(title, x: pad + 4, y: y + 7, size: 13, bold: false, color: NSColor(white: 0.93, alpha: 1.0))
            if on {
                drawGreenCheck(ctx, cx: w - pad - 12, cy: y + 15)
            }
            y += 31
        }

        // 4. 桌宠大小 (3 档)
        y += 4
        drawLeftText("桌宠大小", x: pad + 2, y: y, size: 11.5, bold: false,
                     color: NSColor(calibratedRed: 0.66, green: 0.70, blue: 0.80, alpha: 1.0))
        y += 19
        let sizes: [(String, CGFloat)] = [("小 75%", 0.75), ("标准 100%", 1.0), ("大 130%", 1.30)]
        let sw = (innerW - 12) / 3.0
        for (i, (lbl, sc)) in sizes.enumerated() {
            let r = CGRect(x: pad + CGFloat(i) * (sw + 6), y: y, width: sw, height: 27)
            let active = abs(state.scale - sc) < 0.08
            drawOptionPill(ctx, rect: r, title: lbl, active: active, action: .setScale(sc))
        }
        y += 35

        let hw = (innerW - 8) / 2.0
        if state.deskMode {
            // 5. 主题桌台换肤 (3 套一键切换)
            drawLeftText("主题桌台换肤", x: pad + 2, y: y, size: 11.5, bold: false,
                         color: NSColor(calibratedRed: 0.66, green: 0.70, blue: 0.80, alpha: 1.0))
            y += 19
            let deskThemes: [(String, Int)] = [("星紫梦幻", 0), ("樱花粉甜", 1), ("暗夜赛博", 2)]
            for (i, (lbl, idx)) in deskThemes.enumerated() {
                let r = CGRect(x: pad + CGFloat(i) * (sw + 6), y: y, width: sw, height: 27)
                drawOptionPill(ctx, rect: r, title: lbl, active: state.deskTheme == idx, action: .setDeskTheme(idx))
            }
            y += 36

            // 6. 趣味互动表情 & 道具 (4x2)
            drawLeftText("趣味互动 & 道具", x: pad + 2, y: y, size: 11.5, bold: false,
                         color: NSColor(calibratedRed: 0.66, green: 0.70, blue: 0.80, alpha: 1.0))
            y += 19
            let qw = (innerW - 15) / 4.0
            let exprs: [(String, ChibiCardAction, Bool)] = [
                ("吃西瓜",   .triggerExpr(8), false),
                ("爱心眼",   .triggerExpr(1), false),
                ("星星眼",   .triggerExpr(2), false),
                ("委屈哭",   .triggerExpr(7), false),
                ("流汗",     .triggerExpr(6), false),
                ("圆框眼镜", .toggleGlasses,  state.wearGlasses),
                ("全息屏",   .triggerExpr(9), false),
                ("大平板",   .triggerExpr(10), false),
            ]
            for (i, (lbl, act, active)) in exprs.enumerated() {
                let col = i % 4
                let row = i / 4
                let r = CGRect(x: pad + CGFloat(col) * (qw + 5), y: y + CGFloat(row) * 33, width: qw, height: 27)
                drawOptionPill(ctx, rect: r, title: lbl, active: active, action: act)
            }
            y += 72

            // 7. 自动随机微表情开关
            drawOptionPill(ctx, rect: CGRect(x: pad, y: y, width: innerW, height: 27),
                           title: state.autoMicroExpr ? "✓ 自动随机全脸微表情（已开启）" : "自动随机全脸微表情（已关闭）",
                           active: state.autoMicroExpr, action: .toggleAutoMicroExpr)
            y += 37
        } else {
            // 5. 键盘方向 (面向角色 / 面向观众)
            drawLeftText("键盘方向", x: pad + 2, y: y, size: 11.5, bold: false,
                         color: NSColor(calibratedRed: 0.66, green: 0.70, blue: 0.80, alpha: 1.0))
            y += 19
            drawOptionPill(ctx, rect: CGRect(x: pad, y: y, width: hw, height: 27),
                           title: "面向角色", active: !state.keyboardFacingViewer, action: .setKeyboardFacingViewer(false))
            drawOptionPill(ctx, rect: CGRect(x: pad + hw + 8, y: y, width: hw, height: 27),
                           title: "面向观众", active: state.keyboardFacingViewer, action: .setKeyboardFacingViewer(true))
            y += 35

            // 6. 键盘配色 (4 套配色 2x2)
            drawLeftText("键盘配色", x: pad + 2, y: y, size: 11.5, bold: false,
                         color: NSColor(calibratedRed: 0.66, green: 0.70, blue: 0.80, alpha: 1.0))
            y += 19
            let kbs: [(String, KeyboardTheme)] = [
                ("● 樱花奶昔", .sakuraMilk),
                ("● 经典奶白", .classicMilk),
                ("● 暗夜极客", .midnightHacker),
                ("● 复古奶油", .retroCream),
            ]
            for (i, (lbl, th)) in kbs.enumerated() {
                let col = i % 2
                let row = i / 2
                let r = CGRect(x: pad + CGFloat(col) * (hw + 8), y: y + CGFloat(row) * 33, width: hw, height: 27)
                drawOptionPill(ctx, rect: r, title: lbl, active: state.keyboardTheme == th, action: .setKeyboardTheme(th))
            }
            y += 70

            // 7. 鼠标配色 (4 套独立配色 2x2)
            drawLeftText("鼠标配色", x: pad + 2, y: y, size: 11.5, bold: false,
                         color: NSColor(calibratedRed: 0.66, green: 0.70, blue: 0.80, alpha: 1.0))
            y += 19
            let mice: [(String, Int)] = [
                ("● 樱花粉白", 0),
                ("● 经典纯白", 1),
                ("● 暗夜石墨", 2),
                ("● 复古奶油", 3),
            ]
            for (i, (lbl, idx)) in mice.enumerated() {
                let col = i % 2
                let row = i / 2
                let r = CGRect(x: pad + CGFloat(col) * (hw + 8), y: y + CGFloat(row) * 33, width: hw, height: 27)
                drawOptionPill(ctx, rect: r, title: lbl, active: state.mouseTheme == idx, action: .setMouseTheme(idx))
            }
            y += 70
        }

        // 8. 直播捕获 (3 档)
        drawLeftText("直播捕获", x: pad + 2, y: y, size: 11.5, bold: false,
                     color: NSColor(calibratedRed: 0.66, green: 0.70, blue: 0.80, alpha: 1.0))
        y += 19
        let obsModes: [(String, Int)] = [("正常悬浮", 0), ("OBS 透明", 1), ("绿幕直播", 2)]
        for (i, (lbl, mode)) in obsModes.enumerated() {
            let r = CGRect(x: pad + CGFloat(i) * (sw + 6), y: y, width: sw, height: 27)
            drawOptionPill(ctx, rect: r, title: lbl, active: state.obsCaptureMode == mode, action: .setObsMode(mode))
        }
        y += 37

        // 9. 底部操作栏：刷新素材 / 隐藏桌宠 / 退出
        let r1 = CGRect(x: pad, y: y, width: sw, height: 30)
        let r2 = CGRect(x: pad + sw + 6, y: y, width: sw, height: 30)
        let r3 = CGRect(x: pad + (sw + 6) * 2, y: y, width: sw, height: 30)
        drawOptionPill(ctx, rect: r1, title: "刷新素材", active: false, action: .reloadCharacter)
        drawOptionPill(ctx, rect: r2, title: state.isVisible ? "隐藏桌宠" : "显示桌宠", active: false, action: .toggleVisible)
        drawDangerPill(ctx, rect: r3, title: "退出", action: .quitApp)
    }

    private func drawOptionPill(_ ctx: CGContext, rect: CGRect, title: String, active: Bool, action: ChibiCardAction) {
        let zIdx = zones.count
        zones.append(HitZone(rect: rect, action: action, isClose: false, isAbout: false))
        let isHover = (hoverIdx == zIdx)
        let fill: NSColor
        let stroke: NSColor
        let fg: NSColor
        if active {
            fill = NSColor(calibratedRed: 1.0, green: 0.56, blue: 0.74, alpha: 1.0)
            stroke = NSColor(calibratedRed: 1.0, green: 0.76, blue: 0.86, alpha: 1.0)
            fg = NSColor(calibratedRed: 0.18, green: 0.07, blue: 0.12, alpha: 1.0)
        } else {
            fill = NSColor(calibratedRed: 0.17, green: 0.19, blue: 0.25, alpha: isHover ? 1.0 : 0.92)
            stroke = NSColor(calibratedRed: 0.30, green: 0.33, blue: 0.42, alpha: isHover ? 0.95 : 0.65)
            fg = NSColor(white: 0.90, alpha: 1.0)
        }
        drawPill(ctx, rect: rect, radius: 9, fill: fill, stroke: stroke)
        drawCenteredText(title, in: rect, size: 12, bold: active, color: fg)
    }

    private func drawDangerPill(_ ctx: CGContext, rect: CGRect, title: String, action: ChibiCardAction) {
        let zIdx = zones.count
        zones.append(HitZone(rect: rect, action: action, isClose: false, isAbout: false))
        let isHover = (hoverIdx == zIdx)
        let fill = NSColor(calibratedRed: isHover ? 0.52 : 0.38, green: 0.14, blue: 0.20, alpha: 0.95)
        let stroke = NSColor(calibratedRed: 0.70, green: 0.24, blue: 0.32, alpha: 0.85)
        drawPill(ctx, rect: rect, radius: 9, fill: fill, stroke: stroke)
        drawCenteredText(title, in: rect, size: 12, bold: true, color: NSColor(white: 0.96, alpha: 1.0))
    }

    private func drawPill(_ ctx: CGContext, rect: CGRect, radius: CGFloat, fill: NSColor, stroke: NSColor?) {
        let p = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.addPath(p)
        ctx.setFillColor(fill.cgColor)
        ctx.fillPath()
        if let st = stroke {
            ctx.addPath(p)
            ctx.setStrokeColor(st.cgColor)
            ctx.setLineWidth(1.0)
            ctx.strokePath()
        }
    }

    private func drawGreenCheck(_ ctx: CGContext, cx: CGFloat, cy: CGFloat) {
        ctx.saveGState()
        ctx.setStrokeColor(NSColor(calibratedRed: 0.68, green: 0.92, blue: 0.38, alpha: 1.0).cgColor)
        ctx.setLineWidth(2.0)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.move(to: CGPoint(x: cx - 5, y: cy + 0.5))
        ctx.addLine(to: CGPoint(x: cx - 1.5, y: cy + 4))
        ctx.addLine(to: CGPoint(x: cx + 5.5, y: cy - 4))
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawLeftText(_ s: String, x: CGFloat, y: CGFloat, size: CGFloat, bold: Bool, color: NSColor) {
        let font = bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: attrs)
    }

    private func drawCenteredText(_ s: String, in rect: CGRect, size: CGFloat, bold: Bool, color: NSColor) {
        let font = bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let sz = (s as NSString).size(withAttributes: attrs)
        let pt = NSPoint(x: rect.midX - sz.width * 0.5, y: rect.midY - sz.height * 0.5)
        (s as NSString).draw(at: pt, withAttributes: attrs)
    }
}

// MARK: - 右上角「关于」高颜值粉白圆角版权弹窗（100% 同步 Windows 版！）

final class ChibiAboutPanelController {
    static let shared = ChibiAboutPanelController()

    private var panel: NSPanel?
    private var localMonitor: Any?

    func show(petName: String) {
        close()
        let w: CGFloat = 310
        let h: CGFloat = 250
        let screenFrame = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let x = screenFrame.midX - w * 0.5
        let y = screenFrame.midY - h * 0.5

        let p = NSPanel(
            contentRect: CGRect(x: x, y: y, width: w, height: h),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 3)
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        p.isReleasedWhenClosed = false

        let view = ChibiAboutView(frame: CGRect(x: 0, y: 0, width: w, height: h))
        view.petName = petName
        view.onClose = { [weak self] in self?.close() }
        p.contentView = view
        p.orderFrontRegardless()
        self.panel = p

        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] ev in
            if ev.keyCode == 53 {
                self?.close()
                return nil
            }
            return ev
        }
    }

    func close() {
        if let m = localMonitor { NSEvent.removeMonitor(m); localMonitor = nil }
        panel?.orderOut(nil)
        panel = nil
    }
}

private final class ChibiAboutView: NSView {
    override var isFlipped: Bool { true }
    var petName: String = "ChibiPet"
    var onClose: (() -> Void)?
    private var okRect = CGRect.zero

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if okRect.contains(pt) || pt.x > bounds.width - 44 && pt.y < 44 {
            onClose?()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let w = bounds.width
        let h = bounds.height

        // 粉白奶油圆角底卡
        let bg = CGPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), cornerWidth: 20, cornerHeight: 20, transform: nil)
        ctx.addPath(bg)
        ctx.setFillColor(NSColor(calibratedRed: 1.0, green: 0.965, blue: 0.98, alpha: 0.98).cgColor)
        ctx.fillPath()
        ctx.addPath(bg)
        ctx.setStrokeColor(NSColor(calibratedRed: 0.98, green: 0.64, blue: 0.78, alpha: 0.95).cgColor)
        ctx.setLineWidth(2.0)
        ctx.strokePath()

        // 顶部粉色圆角标题带
        let hdr = CGPath(roundedRect: CGRect(x: 16, y: 14, width: w - 32, height: 34), cornerWidth: 14, cornerHeight: 14, transform: nil)
        ctx.addPath(hdr)
        ctx.setFillColor(NSColor(calibratedRed: 1.0, green: 0.58, blue: 0.75, alpha: 1.0).cgColor)
        ctx.fillPath()

        drawCenter("♥ 关于 \(petName) 桌宠", rect: CGRect(x: 16, y: 14, width: w - 32, height: 34), size: 14, bold: true, color: .white)

        let infoLines: [(String, String)] = [
            ("设计人员", "招财贝贝"),
            ("小红书号", "pppzZZa"),
            ("联系邮箱", "zhu970804@gmail.com"),
        ]
        var y: CGFloat = 66
        for (k, v) in infoLines {
            let box = CGPath(roundedRect: CGRect(x: 18, y: y, width: w - 36, height: 28), cornerWidth: 9, cornerHeight: 9, transform: nil)
            ctx.addPath(box)
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fillPath()
            drawLeft("\(k)：", x: 28, y: y + 6, size: 12.5, bold: true, color: NSColor(calibratedRed: 0.78, green: 0.34, blue: 0.54, alpha: 1.0))
            drawLeft(v, x: 96, y: y + 6, size: 12.5, bold: false, color: NSColor(calibratedRed: 0.22, green: 0.16, blue: 0.24, alpha: 1.0))
            y += 34
        }

        drawCenter("原图版权归属对应原作者 · 仅供交流学习与个人桌面娱乐",
                   rect: CGRect(x: 14, y: 174, width: w - 28, height: 20), size: 10.5, bold: false,
                   color: NSColor(calibratedRed: 0.58, green: 0.48, blue: 0.56, alpha: 1.0))

        okRect = CGRect(x: (w - 110) * 0.5, y: h - 46, width: 110, height: 32)
        let okPath = CGPath(roundedRect: okRect, cornerWidth: 16, cornerHeight: 16, transform: nil)
        ctx.addPath(okPath)
        ctx.setFillColor(NSColor(calibratedRed: 1.0, green: 0.54, blue: 0.73, alpha: 1.0).cgColor)
        ctx.fillPath()
        drawCenter("知道啦 ♥", rect: okRect, size: 13, bold: true, color: .white)
    }

    private func drawLeft(_ s: String, x: CGFloat, y: CGFloat, size: CGFloat, bold: Bool, color: NSColor) {
        let font = bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size)
        (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [.font: font, .foregroundColor: color])
    }

    private func drawCenter(_ s: String, rect: CGRect, size: CGFloat, bold: Bool, color: NSColor) {
        let font = bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let sz = (s as NSString).size(withAttributes: attrs)
        (s as NSString).draw(at: NSPoint(x: rect.midX - sz.width * 0.5, y: rect.midY - sz.height * 0.5), withAttributes: attrs)
    }
}
