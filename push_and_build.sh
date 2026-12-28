#!/bin/bash
# 把合并好的 Sileo 源码推到你的 GitHub 仓库，并触发 Actions 出 arm64e RootHide deb。
# 用法：./push_and_build.sh <PAT> [owner] [repo]
#   PAT   : GitHub Personal Access Token（classic，勾 repo + workflow 权限）
#   owner : 默认取 token 对应的账号
#   repo  : 默认 Sileo-roothide
set -euo pipefail
cd "$(dirname "$0")"

PAT="${1:?用法: ./push_and_build.sh <PAT> [owner] [repo]}"
API="https://api.github.com"
AUTH=(-H "Authorization: token ${PAT}" -H "Accept: application/vnd.github+json")

me=$(curl -sf "${AUTH[@]}" "$API/user") || { echo "PAT 无效（401）"; exit 1; }
login=$(printf '%s' "$me" | python3 -c 'import json,sys;print(json.load(sys.stdin)["login"])')
OWNER="${2:-$login}"
REPO="${3:-Sileo-roothide}"
echo "账号: $login   目标仓库: $OWNER/$REPO"

if curl -sf "${AUTH[@]}" "$API/repos/$OWNER/$REPO" >/dev/null 2>&1; then
    echo "仓库已存在，直接推送"
else
    echo "创建仓库（public，公开仓库的 macOS runner 免费）"
    curl -sf "${AUTH[@]}" -X POST "$API/user/repos" \
        -d "{\"name\":\"$REPO\",\"private\":false,\"description\":\"Sileo 2.5.1 RootHide build with zh-Hans fixes, log filter, dpkg field fix, arch indicator\"}" \
        >/dev/null
fi

echo "推送源码（HEAD -> main）"
git push -f "https://x-access-token:${PAT}@github.com/${OWNER}/${REPO}.git" HEAD:main
SHA=$(git rev-parse HEAD)
echo "已推送 commit $SHA"

sleep 5
RUN=$(curl -sf "${AUTH[@]}" "$API/repos/$OWNER/$REPO/actions/runs?per_page=5" \
      | python3 -c "import json,sys;d=json.load(sys.stdin)['workflow_runs'];r=[x for x in d if x['head_sha']=='$SHA'];print(r[0]['id'] if r else '')")
if [ -z "$RUN" ]; then
    echo "没抓到自动触发，手动 dispatch 一次"
    curl -sf "${AUTH[@]}" -X POST "$API/repos/$OWNER/$REPO/actions/workflows/roothide-arm64e.yml/dispatches" \
        -d "{\"ref\":\"main\"}" >/dev/null
    sleep 8
    RUN=$(curl -sf "${AUTH[@]}" "$API/repos/$OWNER/$REPO/actions/runs?per_page=5" \
          | python3 -c "import json,sys;d=json.load(sys.stdin)['workflow_runs'];print(d[0]['id'])")
fi

echo "RUN_ID=$RUN"
echo "监控: curl -s -H 'Authorization: token <PAT>' $API/repos/$OWNER/$REPO/actions/runs/$RUN"
echo "$OWNER $REPO $RUN" > .last_run
