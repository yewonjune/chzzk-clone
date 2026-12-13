#!/usr/bin/env bash
# 조잘조잘 7단계: OCI VM 한 대에 K3s 단일 노드 설치 + 백엔드 배포 (Ubuntu 22.04/24.04, aarch64 또는 x86_64)
#
# 사용 (VM 에서, 저장소 루트):
#   cp deploy/k3s/.env.example deploy/k3s/.env && nano deploy/k3s/.env   # ACME_EMAIL, DB_PASSWORD 등
#   bash deploy/k3s/install.sh
# 다시 실행해도 안전합니다 (이미 있는 것은 건너뛰거나 갱신).
set -euo pipefail

cd "$(dirname "$0")/../.."
ENV_FILE=deploy/k3s/.env
[[ -f "$ENV_FILE" ]] || { echo "먼저 $ENV_FILE 을 만드세요: cp deploy/k3s/.env.example $ENV_FILE"; exit 1; }
ACME_EMAIL="$(grep -E '^ACME_EMAIL=' "$ENV_FILE" | cut -d= -f2-)"
[[ -n "$ACME_EMAIL" && "$ACME_EMAIL" != "you@example.com" ]] || { echo "$ENV_FILE 의 ACME_EMAIL 을 채우세요"; exit 1; }
if grep -qE '^DB_PASSWORD=change-me$' "$ENV_FILE"; then echo "$ENV_FILE 의 DB_PASSWORD 를 바꾸세요"; exit 1; fi

echo "== 0) 노드 정보: $(uname -m), CPU $(nproc)개, 메모리 $(free -h | awk '/Mem:/{print $2}') =="

echo "== 1) OS 방화벽: 파드(10.42/16)·서비스(10.43/16) 대역 허용 =="
# OCI Ubuntu 이미지의 INPUT/FORWARD 마지막 REJECT 규칙이 파드 ↔ 노드 통신(Metrics Server → kubelet 등)을 막지 않도록
allow() { local chain=$1; shift; sudo iptables -C "$chain" "$@" 2>/dev/null || sudo iptables -I "$chain" 1 "$@"; }
allow INPUT -s 10.42.0.0/16 -j ACCEPT
allow INPUT -s 10.43.0.0/16 -j ACCEPT
allow FORWARD -s 10.42.0.0/16 -j ACCEPT
allow FORWARD -d 10.42.0.0/16 -j ACCEPT
if command -v netfilter-persistent >/dev/null; then sudo netfilter-persistent save; fi

echo "== 2) K3s 설치 (단일 노드: Traefik · Metrics Server · local-path 포함) =="
if ! command -v k3s >/dev/null 2>&1; then
  curl -sfL https://get.k3s.io | sh -s - --write-kubeconfig-mode 644
fi
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
mkdir -p "$HOME/.kube" && cp "$KUBECONFIG" "$HOME/.kube/config"
until kubectl get nodes 2>/dev/null | grep -q ' Ready'; do sleep 3; done
kubectl get nodes -o wide

echo "== 3) Traefik: Let's Encrypt 리졸버 =="
sed "s/ACME_EMAIL_PLACEHOLDER/${ACME_EMAIL}/" deploy/k3s/traefik/traefik-config.yaml | kubectl apply -f -

echo "== 4) namespace + Secret =="
kubectl apply -f deploy/k3s/00-namespace.yaml
kubectl -n chzzk create secret generic chzzk-env --from-env-file="$ENV_FILE" \
  --dry-run=client -o yaml | kubectl apply -f -

echo "== 5) 배포: PostgreSQL · Redis · 업로드 볼륨 · 백엔드 · Service · Ingress · HPA =="
until kubectl get crd middlewares.traefik.io >/dev/null 2>&1; do sleep 3; done   # Traefik CRD 준비 대기
kubectl apply -f deploy/k3s/
kubectl -n chzzk rollout status statefulset/postgres --timeout=5m
kubectl -n chzzk rollout status deployment/redis --timeout=5m
kubectl -n chzzk rollout status deployment/chzzk --timeout=10m

echo "== 6) 상태 =="
kubectl -n chzzk get pods,svc,ingress,hpa
cat <<'EOF'

확인:
  kubectl top pods -n chzzk                         # 1~2분 뒤 CPU·메모리 값이 나오면 지표 수집 OK
  curl -sk --resolve yewonjune.com:443:127.0.0.1 https://yewonjune.com/actuator/health
DNS A 레코드를 이 VM 공인 IP 로 바꾸면 Traefik 이 인증서를 자동으로 받습니다:
  kubectl -n kube-system logs deploy/traefik | grep -i acme
EOF
