#!/usr/bin/env bash
set -euo pipefail

# 用法:
#   ./build_mac_dmg.sh usagi
#   ./build_mac_dmg.sh kkyuping
#   ./build_mac_dmg.sh "发布包_吉伊"
TARGET="${1:-usagi}"

MACOS_ROOT="$(cd "$(dirname "$0")" && pwd)"
CHIBI_ROOT="$(cd "$MACOS_ROOT/.." && pwd)"
DIST_DIR="$CHIBI_ROOT/dist_macos"
mkdir -p "$DIST_DIR"

ICON_BG="255,250,238"
if [ "$TARGET" = "kkyuping" ]; then
    CHAR_SRC="$CHIBI_ROOT/发布包_KKYUPING/character"
    EXEC_NAME="KKYUPING"
    BUNDLE_ID="com.chibipet.kkyuping"
    ICON_BG="255,240,246"
elif [ "$TARGET" = "usagi" ]; then
    CHAR_SRC="$CHIBI_ROOT/发布包_乌萨奇/character"
    EXEC_NAME="UsagiPet"
    BUNDLE_ID="com.chibipet.usagi"
    ICON_BG="255,250,234"
else
    # 通用模式：支持任意 发布包_XXX 或 character 目录路径
    if [ -f "$CHIBI_ROOT/$TARGET/character/character.json" ]; then
        CHAR_SRC="$CHIBI_ROOT/$TARGET/character"
    elif [ -f "$CHIBI_ROOT/$TARGET/character.json" ]; then
        CHAR_SRC="$CHIBI_ROOT/$TARGET"
    elif [ -f "$TARGET/character/character.json" ]; then
        CHAR_SRC="$TARGET/character"
    else
        CHAR_SRC="$TARGET"
    fi
    # 为任意新角色生成安全纯 ASCII 可执行名与唯一 Bundle ID
    SAFE_ID="$(python3 -c 'import hashlib,sys; print(hashlib.md5(sys.argv[1].encode()).hexdigest()[:8])' "$TARGET")"
    EXEC_NAME="ChibiPet_${SAFE_ID}"
    BUNDLE_ID="com.chibipet.pet${SAFE_ID}"
fi

if [ ! -f "$CHAR_SRC/character.json" ]; then
    echo "[ERROR] Character directory not found: $CHAR_SRC"
    exit 1
fi

APP_DISPLAY="$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1], encoding="utf-8")); print(d.get("name","ChibiPet").strip() or "ChibiPet")' "$CHAR_SRC/character.json")"
DMG_NAME="${APP_DISPLAY}-macOS.dmg"

APP_BUNDLE="$DIST_DIR/${APP_DISPLAY}.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RES_DIR="$CONTENTS/Resources"

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RES_DIR"

echo "==> Packaging ${APP_DISPLAY}.app (source: $CHAR_SRC)..."

# 1. 写入定制 Info.plist（彻底去 KuroCat 品牌化）
cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_DISPLAY}</string>
    <key>CFBundleExecutable</key>
    <string>${EXEC_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_DISPLAY}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>2.0.0</string>
    <key>CFBundleVersion</key>
    <string>200</string>
    <key>LSMinimumSystemVersion</key>
    <string>11.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSInputMonitoringUsageDescription</key>
    <string>${APP_DISPLAY} 需要「输入监控」权限以在打字和玩游戏时实时同步键盘与鼠标动画，所有输入仅用于本地驱动桌宠，绝不记录或上传任何内容。</string>
</dict>
</plist>
PLIST

# 2. 内置完整角色素材包到 .app/Contents/Resources/character/（单 App 绿色独立运行！）
cp -R "$CHAR_SRC" "$RES_DIR/character"

# 3. 用 Python + iconutil 自动合成高清角色专属 AppIcon.icns
python3 - <<'PYEOF' "$CHAR_SRC" "$RES_DIR" "$ICON_BG"
import json, os, shutil, subprocess, sys
from PIL import Image, ImageDraw

char_dir, res_dir, bg_str = sys.argv[1], sys.argv[2], sys.argv[3]
bg_rgb = tuple(int(x) for x in bg_str.split(","))
cfg = json.load(open(os.path.join(char_dir, "character.json"), encoding="utf-8"))

iconset = os.path.join(res_dir, "AppIcon.iconset")
os.makedirs(iconset, exist_ok=True)

base = Image.new("RGBA", (512, 512), (0, 0, 0, 0))
d = ImageDraw.Draw(base)
d.rounded_rectangle([28, 28, 484, 484], radius=112, fill=bg_rgb + (255,))

cx, cy = 256.0, 292.0
scale_mul = 2.65
order = ["ear_L", "ear_R", "head", "hair_front", "eye_L", "eye_R", "mouth"]
for key in order:
    p = cfg.get("parts", {}).get(key)
    if not p or not p.get("enabled", True):
        continue
    fp = os.path.join(char_dir, p["file"])
    if not os.path.exists(fp):
        continue
    im = Image.open(fp).convert("RGBA")
    w = max(1, int(im.width * p.get("scale", 1.0) * scale_mul))
    h = max(1, int(im.height * p.get("scale", 1.0) * scale_mul))
    im_r = im.resize((w, h), Image.LANCZOS)
    px = p.get("px", 0.5)
    py = p.get("py", 0.5)
    x = int(cx + p.get("dx", 0.0) * scale_mul - w * px)
    y = int(cy + p.get("dy", 0.0) * scale_mul - h * py)
    base.alpha_composite(im_r, (x, y))

for sz in [16, 32, 128, 256, 512]:
    base.resize((sz, sz), Image.LANCZOS).save(os.path.join(iconset, f"icon_{sz}x{sz}.png"))
    base.resize((sz * 2, sz * 2), Image.LANCZOS).save(os.path.join(iconset, f"icon_{sz}x{sz}@2x.png"))

subprocess.run(["iconutil", "-c", "icns", iconset, "-o", os.path.join(res_dir, "AppIcon.icns")], check=True)
shutil.rmtree(iconset)
PYEOF

# 4. 编译 Universal Binary (Apple Silicon arm64 + Intel x86_64)
SWIFT_SOURCES=(
    "$MACOS_ROOT/Sources/KeyMap.swift"
    "$MACOS_ROOT/Sources/InputEngine.swift"
    "$MACOS_ROOT/Sources/CatPhysics.swift"
    "$MACOS_ROOT/Sources/BeagleAtlas.swift"
    "$MACOS_ROOT/Sources/ChibiCharacter.swift"
    "$MACOS_ROOT/Sources/ChibiCardMenu.swift"
    "$MACOS_ROOT/Sources/CatRenderer.swift"
    "$MACOS_ROOT/Sources/CoatPatterns.swift"
    "$MACOS_ROOT/Sources/OverlayWindow.swift"
    "$MACOS_ROOT/Sources/AppDelegate.swift"
    "$MACOS_ROOT/Sources/main.swift"
)

COMMON_FLAGS=(
    -swift-version 5
    -Osize
    -framework AppKit
    -framework CoreGraphics
    -framework QuartzCore
    -framework IOKit
    -framework CoreAudio
    -framework GameController
    -framework ApplicationServices
    -framework Carbon
)

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "==> Compiling arm64 (Apple Silicon M1-M4)..."
swiftc "${COMMON_FLAGS[@]}" -target arm64-apple-macos11.0 "${SWIFT_SOURCES[@]}" -o "$TMP_DIR/${EXEC_NAME}_arm64"

echo "==> Compiling x86_64 (Intel Mac)..."
swiftc "${COMMON_FLAGS[@]}" -target x86_64-apple-macos11.0 "${SWIFT_SOURCES[@]}" -o "$TMP_DIR/${EXEC_NAME}_x86_64"

echo "==> Merging Universal Binary..."
lipo -create "$TMP_DIR/${EXEC_NAME}_arm64" "$TMP_DIR/${EXEC_NAME}_x86_64" -output "$MACOS_DIR/$EXEC_NAME"
strip -x "$MACOS_DIR/$EXEC_NAME"
lipo -info "$MACOS_DIR/$EXEC_NAME"

# 5. Ad-hoc 签名
codesign --force --deep --sign - --identifier "$BUNDLE_ID" "$APP_BUNDLE"

# 6. 制作精美 .dmg 安装包（含 Applications 快捷方式 + 首次打开说明）
DMG_STAGE="$TMP_DIR/dmg_stage"
mkdir -p "$DMG_STAGE"
cp -R "$APP_BUNDLE" "$DMG_STAGE/"
ln -s /Applications "$DMG_STAGE/Applications"

cat > "$DMG_STAGE/Mac首次打开必看.txt" <<TXT
【${APP_DISPLAY} 桌面键盘宠物 · Mac 安装与首次打开指南】
（适配 macOS 11.0 及以上，Apple Silicon M1~M4 与 Intel 芯片全原生支持）

1. 安装方法：
   直接把「${APP_DISPLAY}.app」拖进旁边的「Applications（应用程序）」文件夹即可。

2. 首次打开如果提示“无法验证开发者 / 已损坏”：
   方法一：打开「系统设置 -> 隐私与安全性」，拉到最下方点击「仍要打开」。
   方法二：打开「终端（Terminal）」，复制下面这行命令按回车即可解锁：
   xattr -cr /Applications/${APP_DISPLAY}.app

3. 开启全局打字同步（必做 1 次）：
   首次启动后，按提示在「系统设置 -> 隐私与安全性 -> 输入监控」里勾选「${APP_DISPLAY}」并重启软件，即可全键同步敲击！

4. 常用玩法：
   - 摸头：月牙笑眼 + 冒爱心
   - 双击脑袋：循环切换 爱心眼 / 星星眼 / 歪头笑眼
   - 输密码框：自动闭眼 + 头顶防偷窥粉白小锁
   - 电脑放歌：自动戴上粉白头戴耳机跟着点头
   - 右键桌宠：打开暗色控制面板（4套键盘 + 4套鼠标自由混搭、键盘方向翻转、OBS直播透明/绿幕）
TXT

DMG_OUT="$DIST_DIR/$DMG_NAME"
rm -f "$DMG_OUT"
echo "==> Creating $DMG_OUT..."
hdiutil create -volname "${APP_DISPLAY} 桌面宠物" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_OUT"

echo "==> Done! Output: $DMG_OUT"
ls -lh "$DMG_OUT"
