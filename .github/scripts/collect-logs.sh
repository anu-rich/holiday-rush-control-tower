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
for path in hrct/api/v1/health hrct/api/v1/today hrct/api/v1/tiles hrct/api/v1/kpis hrct/api/v1/weather hrct/api/v1/dataset hrct/api/v1/packing "hrct/api/v1/what-if?packs=440" hrct/api/v1/suppliers/SUP-0001 hrct/api/v1/suppliers/SUP-0002 hrct/api/v1/suppliers/SUP-0003 "api/SC/scdata/v1/issues?pageSize=1000" "api/SC/scdata/v1/productioncapacities?pageSize=1000"; do
  name=$(echo "$path" | tr '/?=&' '____')
  curl -s -m 120 -u "$user:$password" "$base/$path" > "$out/api-$name.json" 2>&1
done
# IRIS BI REST answers kept for reference: a crossjoin and a drill-through
curl -s -m 120 -u "$user:$password" -H 'Content-Type: application/json' -d '{"MDX":"SELECT {[Measures].[Delivered],[Measures].[Late]} ON 0, NON EMPTY NONEMPTYCROSSJOIN([Supplier].[H1].[Name].Members,[CallAction].[H1].[State].Members) ON 1 FROM [HRCTSupplierRisk]"}' "$base/api/deepsee/v3/SC/Data/MDXExecute" > "$out/bi-mdx-crossjoin.json" 2>&1
curl -s -m 120 -u "$user:$password" -H 'Content-Type: application/json' -d '{"MDX":"DRILLTHROUGH SELECT FROM [HRCTSupplierCapacity]","RETURN":"uid,facilityId,productId,bandwidth,leadTime,unitCost"}' "$base/api/deepsee/v3/SC/Data/MDXDrillthrough" > "$out/bi-drillthrough-capacity.json" 2>&1
curl -s -m 120 -u "$user:$password" "$base/api/SC/scdata/v1/suppliers?pageSize=1000" > "$out/api-scdata-suppliers.json" 2>&1
curl -s -m 120 -u "$user:$password" "$base/api/deepsee/v3/SC/Data/GetDashboard/Ens/Analytics/ActivityVolumeAndDuration.dashboard" > "$out/bi-dashboard-ens-analytics.json" 2>&1
curl -s -m 120 -u "$user:$password" "$base/api/deepsee/v3/SC/Info/KPIs" > "$out/bi-info-kpis.json" 2>&1
docker compose exec -T sco iris session IRIS -U SC '##class(HRCT.BI).Export("/tmp/hrct-dfi")' > "$out/dfi-export.txt" 2>&1
docker compose cp sco:/tmp/hrct-dfi "$out/dfi" > /dev/null 2>&1
docker stats --no-stream > "$out/stats.txt" 2>&1
exit 0
