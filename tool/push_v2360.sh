#!/usr/bin/env bash
cd /d/readflow || exit 1
git add -A && git commit -m "chore(v2.36.0): 归档 R8 映射" >/dev/null 2>&1
git tag v2.36.0 2>/dev/null
for i in 1 2 3 4; do
  echo "-- push try $i --"
  if git push origin master --tags 2>&1 | tail -4; then echo PUSH_OK; exit 0; fi
  sleep 10
done
echo PUSH_FAILED
exit 1
