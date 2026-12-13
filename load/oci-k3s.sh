#!/usr/bin/env bash
# 조잘조잘 7단계: 배포한 서비스(https://yewonjune.com)에 부하를 주어 K3s HPA 가 파드를 늘리고 줄이는지 확인
#
# 부하 경로: 비로그인 시청자가 GET /api/broadcasts, /api/replays, /api/replays/{id} 를 반복 조회 (load/autoscale.js 의 browse)
#            + 로그인 사용자 한 명이 부하 전·중·후 로그인·방송 목록·댓글 유지를 1초마다 확인 (watch)
# 실행 (PC 또는 다른 서버, Docker 필요 — 설치 없이 k6 이미지 사용):
#   bash load/oci-k3s.sh
# 동시에 VM 에서:  kubectl -n chzzk get hpa -w   /   kubectl -n chzzk get pods -w
#
# 1 OCPU VM 에 맞춘 기본값: 최대 30명, 4분 유지, 부하 종료 후 7분 더 관찰(기본 축소 안정화 5분 + 여유)
set -euo pipefail
cd "$(dirname "$0")/.."

BASE_URL="${BASE_URL:-https://yewonjune.com}"
PEAK_VUS="${PEAK_VUS:-30}"
HOLD="${HOLD:-4m}"
COOLDOWN="${COOLDOWN:-7m}"

echo "부하 대상 ${BASE_URL}  최대 ${PEAK_VUS}명, 유지 ${HOLD}, 종료 후 관찰 ${COOLDOWN}"
docker run --rm -i \
  -e BASE_URL="$BASE_URL" -e PEAK_VUS="$PEAK_VUS" -e HOLD="$HOLD" -e COOLDOWN="$COOLDOWN" \
  grafana/k6:0.54.0 run - < load/autoscale.js
