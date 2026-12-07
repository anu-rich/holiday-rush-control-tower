#!/usr/bin/env bash
# Collects container state, logs and the application's main answers into $1 (CI artifact).
set -uo pipefail
out=${1:?output folder}
mkdir -p "$out"
cd "$(cat "${RUNNER_TEMP:-/tmp}/readme-run/cwd" 2>/dev/null || echo .)" || exit 0
docker compose ps -a > "$out/compose-ps.txt" 2>&1
docker compose logs --no-color --timestamps > "$out/compose-logs.txt" 2>&1
docker compose exec -T sco cat /tmp/hrct-after-start.log > "$out/after-start.log" 2>&1
docker compose exec -T sco sh -c 'tail -n 300 /usr/irissys/mgr/messages.log' > "$out/messages.log" 2>&1
docker image ls > "$out/images.txt" 2>&1
user="${IRIS_USER:-superuser}"; password="${IRIS_PASSWORD:-SYS}"; base="${BASE_URL:-http://localhost:52773}"
for path in hrct/api/v1/health hrct/api/v1/today hrct/api/v1/tiles hrct/api/v1/kpis hrct/api/v1/weather "api/SC/scdata/v1/issues?pageSize=1000"; do
  name=$(echo "$path" | tr '/?=&' '____')
  curl -s -m 120 -u "$user:$password" "$base/$path" > "$out/api-$name.json" 2>&1
done
docker compose exec -T sco iris session IRIS -U SC '##class(HRCT.BI).Export("/tmp/hrct-dfi")' > "$out/dfi-export.txt" 2>&1
docker compose cp sco:/tmp/hrct-dfi "$out/dfi" > /dev/null 2>&1
docker stats --no-stream > "$out/stats.txt" 2>&1
exit 0
