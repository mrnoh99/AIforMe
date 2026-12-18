#!/bin/sh
# 커밋할 때마다 빌드 번호가 자동으로 올라가도록 pre-commit 훅을 설치한다. (clone 후 한 번 실행)
cd "$(dirname "$0")/.." || exit 1
cat > .git/hooks/pre-commit <<'H'
#!/bin/sh
sh scripts/bump_build.sh >/dev/null && git add AIforMe.xcodeproj/project.pbxproj
H
chmod +x .git/hooks/pre-commit
echo "pre-commit hook installed"
