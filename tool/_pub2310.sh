#!/usr/bin/env bash
cd /d/readflow || exit 1
APK=build/app/outputs/flutter-apk/app-release.apk
AAPT="/c/Users/xi283/AppData/Local/Android/Sdk/build-tools/36.0.0/aapt.exe"
"$AAPT" dump badging "$APK" 2>/dev/null | head -1
sha256sum "$APK" | tee /tmp/sha2310.txt
mkdir -p tool/symbols/2.31.0 && cp -f build/app/outputs/mapping/release/mapping.txt tool/symbols/2.31.0/mapping.txt && cp -f /tmp/sha2310.txt tool/symbols/2.31.0/sha256.txt
cp -f "$APK" "C:/Users/xi283/Desktop/ReadFlow-v2.31.0.apk"
git add -A
git -c user.name="lead" -c user.email="lead@local" commit -q -m "feat(v2.31.0): 12月反馈第一批——全局深色修复/复习页去chrome+模糊再练/错误档案详情/词汇本真docx导出+范围复习/名片横条与编辑器精简/输入拍照三合一/DESIGN.md+de-slop批1/定稿白底Logo+开屏+launcher"
git log --oneline -1
git tag -f v2.31.0 >/dev/null 2>&1
OK=0; for i in 1 2 3 4 5; do if git -c http.version=HTTP/1.1 push origin master; then OK=1; break; fi; sleep 8; done; echo "master=$OK"
OK2=0; for i in 1 2 3 4 5; do if git -c http.version=HTTP/1.1 push -f origin v2.31.0; then OK2=1; break; fi; sleep 8; done; echo "tag=$OK2"
OK3=0; if gh release view v2.31.0 >/dev/null 2>&1; then gh release upload v2.31.0 "$APK" --clobber && OK3=1; else for i in 1 2 3 4 5; do if gh release create v2.31.0 "$APK" --title "ReadFlow v2.31.0 · 12月反馈第一批 + 全局深色 + 定稿Logo" --notes-file docs/release-notes-v2.31.0.md; then OK3=1; break; fi; sleep 15; done; fi; echo "release=$OK3"
gh release view v2.31.0 --json url,isPrerelease,assets --jq '.url,"pre=\(.isPrerelease)",(.assets[]|"\(.name) \(.size) \(.digest)")' 2>/dev/null | head -5