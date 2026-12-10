#!/usr/bin/env bash
# رفع الموقع على Hostinger عبر SSH.
# يحتاج اختصار "naqul-riyadh" في ~/.ssh/config (المفتاح والسيرفر على جهاز المطور فقط).
#
#   bash scripts/deploy.sh          # يرفع آخر commit (HEAD)
#   bash scripts/deploy.sh --dry    # يعرض اللي هيترفع بدون رفع
#
# الخطوات: نسخة احتياطية من public_html على السيرفر -> رفع ملفات الـ commit -> تقرير بالملفات
# الزيادة على السيرفر (لا يحذفها تلقائيًا، عشان ممكن تكون ملفات تحقق جوجل أو ملفات مرفوعة يدويًا).
set -euo pipefail

HOST="naqul-riyadh"
WEBROOT="domains/naqul-riyadh.com/public_html"
BACKUPS="backups/naqul-riyadh"
KEEP=10
EXCLUDES=(':(exclude).github' ':(exclude)scripts' ':(exclude).gitattributes')

cd "$(git rev-parse --show-toplevel)"
REV=$(git rev-parse --short HEAD)

if [ -n "$(git status --porcelain)" ]; then
  echo "⚠  فيه تعديلات مش متسجلة في commit. اللي هيترفع هو آخر commit ($REV) بس."
fi

FILES=$(git -c core.quotepath=off ls-files -- . "${EXCLUDES[@]}" | wc -l)
echo "→ commit $REV ($FILES ملف) -> $HOST:$WEBROOT"
if [ "${1:-}" = "--dry" ]; then exit 0; fi

# 1) backup
STAMP=$(date +%Y%m%d-%H%M%S)
ssh "$HOST" "mkdir -p ~/$BACKUPS && tar -czf ~/$BACKUPS/$STAMP.tar.gz -C ~/$WEBROOT . \
  && ls -1t ~/$BACKUPS/*.tar.gz | tail -n +$((KEEP + 1)) | xargs -r rm -f \
  && echo \"✓ نسخة احتياطية: ~/$BACKUPS/$STAMP.tar.gz (\$(du -h ~/$BACKUPS/$STAMP.tar.gz | cut -f1))\""

# 2) upload the committed files
git archive --format=tar HEAD -- . "${EXCLUDES[@]}" | ssh "$HOST" "tar -xf - -C ~/$WEBROOT && echo $REV > ~/$BACKUPS/DEPLOYED"
echo "✓ اترفع commit $REV"

# 3) report files that exist on the server but not in the repo
git -c core.quotepath=off ls-files -- . "${EXCLUDES[@]}" | LC_ALL=C sort > /tmp/naqul_repo_files.$$
ssh "$HOST" "cd ~/$WEBROOT && find . -type f -printf '%P\n' | LC_ALL=C sort" > /tmp/naqul_server_files.$$
EXTRA=$(LC_ALL=C comm -23 /tmp/naqul_server_files.$$ /tmp/naqul_repo_files.$$ || true)
rm -f /tmp/naqul_repo_files.$$ /tmp/naqul_server_files.$$
if [ -n "$EXTRA" ]; then
  echo "ℹ  ملفات على السيرفر مش موجودة في الريبو (ماتمسحتش):"
  echo "$EXTRA" | sed 's/^/   /'
fi

# 4) smoke test
CODE=$(curl -s -o /dev/null -w "%{http_code}" -m 20 "https://naqul-riyadh.com/?deploy=$REV")
echo "✓ الصفحة الرئيسية: HTTP $CODE"
