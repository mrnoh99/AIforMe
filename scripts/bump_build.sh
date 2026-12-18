#!/bin/sh
# 프로젝트 파일의 빌드 번호(CURRENT_PROJECT_VERSION)를 '다음 커밋의 커밋 수'로 맞춘다.
cd "$(dirname "$0")/.." || exit 1
N=$(( $(git rev-list --count HEAD 2>/dev/null || echo 0) + 1 ))
F=AIforMe.xcodeproj/project.pbxproj
sed -i.bak -E "s/CURRENT_PROJECT_VERSION = [0-9]+;/CURRENT_PROJECT_VERSION = $N;/" "$F" && rm -f "$F.bak"
echo "build number -> $N"
