set -euo pipefail
version=6.4.0
app=stage/KongDo.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" AppIcon.iconset
if [[ ${1:-all} == all || $1 == icon ]]; then
swift icon.swift
for n in 16 32 128 256 512; do
  file="AppIcon.iconset/icon_$n"x"$n"
  sips -z "$n" "$n" icon.png --out "$file.png"
  sips -z "$((n*2))" "$((n*2))" icon.png --out "$file@2x.png"
done
iconutil -c icns AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
iconutil -c iconset "$app/Contents/Resources/AppIcon.icns" -o checked.iconset
for n in 16 32 128 256 512; do
  test -s "checked.iconset/icon_${n}x${n}.png"
  test -s "checked.iconset/icon_${n}x${n}@2x.png"
done
echo "Verified ten AppIcon sizes"
fi
for cpu in arm64 x86_64; do
  [[ ${1:-all} == all || $1 == "$cpu" ]] || continue
  echo "::notice::Compiling $cpu"
  swift build -c release --arch "$cpu" --product KongDo
  swift build -c release --arch "$cpu" --product KongDoUpdater
  cp "$(swift build -c release --arch "$cpu" --show-bin-path)/KongDoUpdater" "helper-$cpu"
  cp "$(swift build -c release --arch "$cpu" --show-bin-path)/KongDo" "$cpu"
done
[[ ${1:-all} == all || $1 == package ]] || exit 0
mkdir -p "$app/Contents/Helpers"
for art in Celadon Oxford Ginkgo; do
  cp "Artwork/$art.jpg" "$app/Contents/Resources/$art.jpg"
  cmp "Artwork/$art.jpg" "$app/Contents/Resources/$art.jpg"
done
helper="$app/Contents/Helpers/KongDoUpdater"
lipo -create helper-arm64 helper-x86_64 -output "$helper"
lipo "$helper" -verify_arch arm64 x86_64
chmod +x "$helper"
codesign --force -s - "$helper"
bin="$app/Contents/MacOS/KongDo"
lipo -create arm64 x86_64 -output "$bin"
lipo "$bin" -verify_arch arm64 x86_64
chmod +x "$bin"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.kongoffice.KongDo</string>
<key>CFBundleName</key><string>KongDo</string>
<key>CFBundleExecutable</key><string>KongDo</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>640</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSCalendarsFullAccessUsageDescription</key><string>读取所选日期范围的日程供您预览并导入 KongDo。</string>
<key>NSRemindersFullAccessUsageDescription</key><string>读取未完成的提醒事项供您预览并导入 KongDo。</string>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>com.kongoffice.KongDo.add</string><key>CFBundleURLSchemes</key><array><string>kongdo</string></array></dict></array>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force -s - "$app"
codesign --verify --deep --strict --verbose "$app"
echo "Running packaged application smoke on $(uname -m)"
echo "::notice::Testing application"
"$bin" --smoke-test
"$bin" --panel-check
# Exercise the actual Window scene without artwork on GPU-less Intel hosts.
"$bin" --window-check | tee normal-window.log
grep -q "Home window passed" normal-window.log
grep -q "Status item passed" normal-window.log
"$bin" --window-check --recovery | tee recovery-window.log
grep -q "Home window passed" recovery-window.log
grep -q "Recovery launch passed" recovery-window.log
"$bin" --desk-render
"$bin" --desk-render --night
python3 - <<'CHECK'
import zipfile,xml.etree.ElementTree as ET
with zipfile.ZipFile("note-test.docx") as z:
    for name in z.namelist():
        if name.endswith((".xml",".rels")): ET.fromstring(z.read(name))
    doc=z.read("word/document.xml").decode()
    assert all(s in doc for s in ["<w:tbl>","<w:drawing","<w:b/>","史料","示例"])
    assert any(name.endswith(".png") and z.read(name).startswith(bytes([137])+b"PNG") for name in z.namelist())
print("Notebook DOCX image, table and bold runs verified")
for ext,part in [("docx","word/document.xml"),("xlsx","xl/worksheets/sheet1.xml")]:
    with zipfile.ZipFile("portfolio-test."+ext) as z:
        for name in z.namelist():
            if not name.endswith("/"):ET.fromstring(z.read(name))
        content="".join(ET.fromstring(z.read(part)).itertext())
        assert "版本 <甲> & 校勘" in content and "新著" in content
        assert "内部意见" not in content and "待认定" not in content
print("Portfolio DOCX and XLSX XML verified")
with zipfile.ZipFile("project-close.docx") as z:
    content="".join(ET.fromstring(z.read("word/document.xml")).itertext())
    assert all(s in content for s in ["项目完成报告","核对","关联论文","初稿","未完成事项"])
    assert not any(s in content for s in ["不公开","修改后","example.org"])
print("Project archived Word report verified")
with zipfile.ZipFile("course-test.xlsx") as z:
    for name in z.namelist():
        if not name.endswith("/"):ET.fromstring(z.read(name))
    content="".join(ET.fromstring(z.read("xl/worksheets/sheet1.xml")).itertext())
    assert all(s in content for s in ["中华文明史","宋代理学","松江","201","2026-09-02"])
    assert not any(s in content for s in ["内部反思","实际内容","内部备注","example.org"])
print("Course schedule workbook verified")
with zipfile.ZipFile("faculty-test.docx") as z:
    content="".join(ET.fromstring(z.read("word/document.xml")).itertext())
    assert all(s in content for s in ["经学史","已授课 1 次","已排课 2 次","思想史专题","社会服务","教学工作量"])
    assert "私人备注" not in content and "内部地点" not in content
print("Faculty Word report verified")
with zipfile.ZipFile("journal-test.docx") as z:
    for name in z.namelist():
        if not name.endswith("/"):ET.fromstring(z.read(name))
    content="".join(ET.fromstring(z.read("word/document.xml")).itertext())
    assert "查证 <版本> & 史料" in content and "私人文字" not in content
print("DOCX package and journal XML verified")
with zipfile.ZipFile('exchange-test.xlsx') as z:
    for name in z.namelist():
        if not name.endswith('/'):ET.fromstring(z.read(name))
    assert '备课,周五' in z.read('xl/worksheets/sheet1.xml').decode()
print('XLSX package and worksheet XML verified')
CHECK
ln -s /Applications stage/Applications
dmg="KongDo-$version.dmg"
hdiutil create -volname KongDo -srcfolder stage -format UDZO "$dmg"
hdiutil verify "$dmg"
echo "::notice::Testing update"
qa="$PWD/qa"
mkdir "$qa"
cp "$dmg" "$qa/test.dmg"
curl -fsSL --retry 3 https://github.com/kongxiangruihello/KongDo/releases/download/v6.3.0/KongDo-6.3.0.dmg -o "$qa/previous.dmg"
echo "2e6a6909ac8c707e842c4b2eeab5bc1a5eaf79d7389f3019aadddb3c3aecf5d7  $qa/previous.dmg" | shasum -a 256 -c -
mkdir "$qa/mount"
hdiutil attach -readonly -nobrowse -mountpoint "$qa/mount" "$qa/previous.dmg"
ditto "$qa/mount/KongDo.app" "$qa/KongDo.app"
hdiutil detach "$qa/mount"
swiftc -parse-as-library Sources/KongDoUpdateKit/UpdateInstallCore.swift Sources/KongDo/AppUpdate.swift Sources/KongDo/AppUpdateInstaller.swift UpgradeCheck.swift -o "$qa/check"
# The virtual Intel host cannot accelerate the home Canvas. Launch into the
# real data center. Only change preferences on disposable hosted CI machines.
if [[ ${GITHUB_ACTIONS:-} == true && ${RUNNER_ENVIRONMENT:-} == github-hosted ]]; then
  defaults write com.kongoffice.KongDo landing -string "数据"
  defaults read com.kongoffice.KongDo landing
fi
"$qa/check" "$qa" "$version"
result="$qa/Updates/last-install.json"
for i in {1..100}; do
  if [[ -s "$result" ]]; then break; fi
  sleep 1
done
cat "$result"
if grep -q rolledBack "$result"; then
  find "$HOME/Library/Logs/DiagnosticReports" -name 'KongDo*.ips' -exec head -c 12000 {} \; || true
fi
python3 - "$result" "$version" <<'PY'
import sys,json
from pathlib import Path
from urllib.parse import urlsplit,unquote
r=json.load(open(sys.argv[1]))
assert r['status']=='installed' and r['version']==sys.argv[2] and r['previousVersion']=='6.3.0'
assert Path(unquote(urlsplit(r['backup']).path)).is_dir()
print('Isolated DMG upgrade, helper relaunch and retained backup verified')
PY
shasum -a 256 "$dmg" > SHA256SUMS
