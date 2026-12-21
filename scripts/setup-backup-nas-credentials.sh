#!/usr/bin/env bash
# setup-backup-nas-credentials.sh
#   플랫폼 백업의 NAS(MinIO) 자격증명을 발급하고 SealedSecret까지 만듭니다.
#   런북 §14 "최초 설정"을 한 번에 수행합니다.
#
# ── 설계 원칙: 운영자 직접 실행 · 비밀 노출 최소화 ─────────────────────────
#   1. 백업 사용자 비밀번호는 이 스크립트가 생성합니다(openssl). 화면에 찍지
#      않고, 오직 600 권한 파일 하나로만 기록합니다.
#   2. MinIO 루트 비밀번호는 프롬프트로 받고(입력 중 화면에 안 보임) 변수로만
#      다룹니다. 셸 히스토리에 남지 않으며 5단계 직후 메모리에서 해제합니다.
#   3. 비밀값을 호스트 명령행 인자로 넘기지 않습니다 — 호스트 `ps` 노출을
#      막기 위해 컨테이너에는 환경변수로, kubectl에는 파일로 전달합니다.
#   4. 이 스크립트는 반드시 **운영자가 신뢰된 로컬 터미널에서 직접** 실행해야
#      합니다(루트 비밀번호 TTY 입력 및 평문 패스워드 매니저 이관 필수).
#
# ── 왜 사람이 값을 알아야 하는가 ────────────────────────────────────────────
#   이 플랫폼은 sealed-secrets 컨트롤러 키를 백업하지 않는 대신 "패스워드
#   매니저에 보관한 평문으로 재봉인(reseal)"을 기본 복구 경로로 삼습니다
#   (scripts/platform-backup.sh 주석, 런북 §6). 평문 보관자가 사람이 아니면
#   그 복구 경로가 성립하지 않습니다 — 자동화로 대체할 수 없는 부분입니다.
#
# ── 사용법 ──────────────────────────────────────────────────────────────────
#   MINIO_ENDPOINT=http://<nas-tailnet-ip>:9000 ./scripts/setup-backup-nas-credentials.sh              # 실행
#   MINIO_ENDPOINT=http://<nas-tailnet-ip>:9000 ./scripts/setup-backup-nas-credentials.sh --preflight  # 사전 점검만(변경 없음)
#   MINIO_ENDPOINT=http://<nas-tailnet-ip>:9000 ROTATE=1 ./scripts/setup-backup-nas-credentials.sh     # 기존 사용자 비밀번호 교체
#
#   반드시 **사람이 터미널에서 직접** 실행하세요(비밀번호 프롬프트에 TTY가 필요).

set -euo pipefail
umask 077

# ── 설정 (MINIO_ENDPOINT 필수, 나머지는 환경변수로 덮어쓰기 가능) ────────────
MINIO_ENDPOINT="${MINIO_ENDPOINT:-}"                             # 필수: NAS tailnet MinIO 주소 (예: http://<nas-tailnet-ip>:9000)
MINIO_ROOT_USER_DEFAULT="minioadmin"
BUCKET="${BUCKET:-platform-backups}"
RETENTION_PERIOD="${RETENTION_PERIOD:-30d}"
BK_USER="${BK_USER:-platform-backup}"
POLICY="${POLICY:-platform-backup-rw}"
NS="${NS:-platform-db}"
SECRET_NAME="${SECRET_NAME:-platform-backup-nas-secret}"
CONTROLLER_NAME="${CONTROLLER_NAME:-sealed-secrets-controller}"
CONTROLLER_NS="${CONTROLLER_NS:-platform-system}"
MC_IMAGE="${MC_IMAGE:-docker.io/bitnamilegacy/minio-client:2025.7.21-debian-12-r3}" # arm64 가드 등록 태그
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SEALED_OUT="$REPO_DIR/manifests/security/platform-backup-nas-sealed-secret.yaml"
PLAINTEXT_OUT="${PLAINTEXT_OUT:-$HOME/platform-backup-nas.secret}"
# 다른 버킷 접근이 막히는지 확인할 대상(있으면 자동으로 음성 테스트 수행)
NEGATIVE_BUCKET="${NEGATIVE_BUCKET:-mlflow-artifacts}"

PREFLIGHT_ONLY=0
[ "${1:-}" = "--preflight" ] && PREFLIGHT_ONLY=1

# ── 출력 헬퍼 ───────────────────────────────────────────────────────────────
c_step() { printf '\n\033[1;36m▶ %s\033[0m\n' "$*"; }
c_ok()   { printf '  \033[32m✓\033[0m %s\n' "$*"; }
c_info() { printf '    %s\n' "$*"; }
c_warn() { printf '  \033[33m!\033[0m %s\n' "$*"; }
die()    { printf '\n\033[31m✗ %s\033[0m\n' "$*" >&2; exit 1; }

# ── 입력 검증 (환경변수 덮어쓰기 시 인젝션·오설정 방지) ─────────────────────
RE_ENDPOINT='^https?://[A-Za-z0-9._:-]+$'
RE_BUCKET='^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$'
RE_IDENT='^[A-Za-z0-9._-]+$'
RE_RETENTION='^[1-9][0-9]*[dy]$'

[ -n "$MINIO_ENDPOINT" ] \
  || die "MINIO_ENDPOINT 환경변수가 필요합니다.
    예시: MINIO_ENDPOINT=http://<nas-tailnet-ip>:9000 ./scripts/setup-backup-nas-credentials.sh"
[[ "$MINIO_ENDPOINT" =~ $RE_ENDPOINT ]] \
  || die "유효하지 않은 MINIO_ENDPOINT 형식입니다: '$MINIO_ENDPOINT' (예: http://<nas-tailnet-ip>:9000)"
[[ "$BUCKET" =~ $RE_BUCKET ]] \
  || die "유효하지 않은 BUCKET 이름입니다: '$BUCKET' (허용: $RE_BUCKET)"
[[ "$NEGATIVE_BUCKET" =~ $RE_BUCKET ]] \
  || die "유효하지 않은 NEGATIVE_BUCKET 이름입니다: '$NEGATIVE_BUCKET' (허용: $RE_BUCKET)"
[[ "$POLICY" =~ $RE_IDENT ]] \
  || die "유효하지 않은 POLICY 이름입니다: '$POLICY' (허용: $RE_IDENT)"
[[ "$BK_USER" =~ $RE_IDENT ]] \
  || die "유효하지 않은 BK_USER 이름입니다: '$BK_USER' (허용: $RE_IDENT)"
[[ "$RETENTION_PERIOD" =~ $RE_RETENTION ]] \
  || die "유효하지 않은 RETENTION_PERIOD 값입니다: '$RETENTION_PERIOD' (예: 30d)"

WORK=""
cleanup() {
  # 임시 자격증명(mc 설정, 비밀번호 파일)을 반드시 지웁니다.
  [ -n "$WORK" ] && [ -d "$WORK" ] && rm -rf "$WORK"
  unset MC_ROOT_USER MC_ROOT_PW BK_PW 2>/dev/null || true
}
trap cleanup EXIT INT TERM

cat <<'BANNER'
╭──────────────────────────────────────────────────────────────╮
│  플랫폼 백업 — NAS(MinIO) 자격증명 설정                       │
│  런북 §14 최초 설정 1~2단계를 자동으로 수행합니다.            │
╰──────────────────────────────────────────────────────────────╯
BANNER

# ═══ 0. 사전 점검 ═══════════════════════════════════════════════════════════
c_step "0/6  사전 점검 — 필요한 도구와 접근 확인"

for cmd in docker kubectl kubeseal openssl curl; do
  command -v "$cmd" >/dev/null || die "$cmd 를 찾을 수 없습니다. 설치 후 다시 실행하세요."
done
c_ok "도구 확인: docker, kubectl, kubeseal, openssl, curl"

[ ! -L "$PLAINTEXT_OUT" ] \
  || die "평문 출력 경로가 심볼릭 링크입니다: $PLAINTEXT_OUT"
[ ! -d "$PLAINTEXT_OUT" ] \
  || die "평문 출력 경로가 디렉토리입니다: $PLAINTEXT_OUT"

docker info >/dev/null 2>&1 || die "Docker가 실행 중이 아닙니다. Docker/OrbStack을 켜고 다시 실행하세요."
c_ok "Docker 데몬 응답"

kubectl get ns "$NS" >/dev/null 2>&1 \
  || die "네임스페이스 $NS 에 접근할 수 없습니다. KUBECONFIG를 확인하세요 (예: export KUBECONFIG=~/.kube/oci-platform-tailnet.yaml)"
c_ok "클러스터 접근 OK — 네임스페이스 $NS"

kubectl get deploy "$CONTROLLER_NAME" -n "$CONTROLLER_NS" >/dev/null 2>&1 \
  || die "sealed-secrets 컨트롤러($CONTROLLER_NS/$CONTROLLER_NAME)를 찾을 수 없습니다."
c_ok "sealed-secrets 컨트롤러 확인"

# NAS 도달성 — MinIO는 인증 없이도 health 엔드포인트를 열어둡니다(-f로 비정상 HTTP 차단).
if curl -fs -o /dev/null -m 8 "$MINIO_ENDPOINT/minio/health/live"; then
  c_ok "MinIO 도달 가능 — $MINIO_ENDPOINT"
else
  die "MinIO($MINIO_ENDPOINT)에 닿지 않습니다. NAS 전원과 Tailscale 연결을 확인하세요."
fi

if [ "$PREFLIGHT_ONLY" = "1" ]; then
  printf '\n\033[32m사전 점검만 수행했습니다. 변경된 것은 없습니다.\033[0m\n'
  exit 0
fi

# ═══ 1. MinIO 루트 자격증명 입력 ════════════════════════════════════════════
c_step "1/6  MinIO 루트 자격증명 (버킷·사용자를 만들 때만 씁니다)"
c_info "입력한 값은 화면에 표시되지 않고 셸 히스토리에도 남지 않습니다."

[ -t 0 ] || die "운영자가 터미널에서 직접 실행해야 합니다 — 비밀번호 입력에 TTY가 필요합니다."

printf '    MinIO 루트 계정명 [%s]: ' "$MINIO_ROOT_USER_DEFAULT"
read -r MC_ROOT_USER
MC_ROOT_USER="${MC_ROOT_USER:-$MINIO_ROOT_USER_DEFAULT}"

printf '    MinIO 루트 비밀번호: '
read -rs MC_ROOT_PW; echo
[ -n "$MC_ROOT_PW" ] || die "비밀번호가 비어 있습니다."
export MC_ROOT_USER MC_ROOT_PW MINIO_ENDPOINT

WORK="$(mktemp -d)"; chmod 700 "$WORK"

# mc를 컨테이너로 실행합니다 — Apple Silicon 네이티브 바이너리 크래시 이력
# (docs/tailnet-minio-runbook.md). 비밀값은 -e 로만 전달하고, 명령 인자는
# 문자열 접합 없이 위치 매개변수(_ "$@")로 넘겨 셸 인젝션을 차단합니다.
# 설정 디렉토리는 일회용 컨테이너 내부 /tmp/mc(umask 077)에만 두어 호스트
# 디스크 잔류와 비루트(UID 1001) 마운트 권한 충돌을 함께 방지합니다.
mc_root() {
  docker run --rm -i \
    -e MINIO_ENDPOINT -e MC_ROOT_USER -e MC_ROOT_PW \
    --entrypoint sh "$MC_IMAGE" -c '
      set -eu
      umask 077
      export HOME=/tmp
      mc --config-dir /tmp/mc alias set r "$MINIO_ENDPOINT" "$MC_ROOT_USER" "$MC_ROOT_PW" </dev/null >/dev/null 2>&1 || exit 91
      exec mc --config-dir /tmp/mc "$@"
    ' _ "$@"
}

mc_root_policy_create() {
  docker run --rm -i \
    -e MINIO_ENDPOINT -e MC_ROOT_USER -e MC_ROOT_PW \
    --entrypoint sh "$MC_IMAGE" -c '
      set -eu
      umask 077
      export HOME=/tmp
      cat > /tmp/policy.json
      mc --config-dir /tmp/mc alias set r "$MINIO_ENDPOINT" "$MC_ROOT_USER" "$MC_ROOT_PW" </dev/null >/dev/null 2>&1 || exit 91
      exec mc --config-dir /tmp/mc admin policy create r "$1" /tmp/policy.json
    ' _ "$POLICY" < "$WORK/policy.json"
}

mc_root_add_user() {
  docker run --rm -i \
    -e MINIO_ENDPOINT -e MC_ROOT_USER -e MC_ROOT_PW -e BK_USER -e BK_PW \
    --entrypoint sh "$MC_IMAGE" -c '
      set -eu
      umask 077
      export HOME=/tmp
      mc --config-dir /tmp/mc alias set r "$MINIO_ENDPOINT" "$MC_ROOT_USER" "$MC_ROOT_PW" </dev/null >/dev/null 2>&1 || exit 91
      exec mc --config-dir /tmp/mc admin user add r "$BK_USER" "$BK_PW"
    '
}

if ! mc_root ls r >/dev/null; then
  die "루트 자격증명으로 로그인하지 못했습니다. 계정명/비밀번호를 확인하세요."
fi
c_ok "루트 인증 성공"

# ═══ 2. 버킷 · Object Lock / 버저닝 ═════════════════════════════════════════
c_step "2/6  백업 버킷 준비 + 변조·삭제 방어 — $BUCKET"
mc_root mb --with-lock --ignore-existing "r/$BUCKET" >/dev/null || die "버킷 생성 실패"
c_ok "버킷 준비됨 (신규 생성 시 Object Lock 활성화)"

if mc_root retention set --default governance "$RETENTION_PERIOD" "r/$BUCKET" >/dev/null 2>&1; then
  c_ok "Object Lock 기본 보존 정책 설정됨 (governance $RETENTION_PERIOD)"
else
  c_warn "Object Lock 기본 보존 정책을 적용하지 못했습니다(기존 버킷이 Object Lock 없이 생성됐을 수 있음) — 버저닝을 강제 활성화합니다."
  mc_root version enable "r/$BUCKET" >/dev/null || die "버킷 버저닝 활성화 실패"
fi

VERSION_STATUS="$(mc_root version info "r/$BUCKET" 2>/dev/null || true)"
printf '%s\n' "$VERSION_STATUS" | grep -qi 'enabled' \
  || die "버킷 '$BUCKET'의 버저닝 활성화 확인에 실패했습니다 (상태: ${VERSION_STATUS:-알 수 없음})."
c_ok "버킷 버저닝 활성화 확인됨"

# ═══ 3. 정책 ════════════════════════════════════════════════════════════════
c_step "3/6  최소권한 정책 — $POLICY"
c_info "이 버킷에만 읽기·쓰기를 허용합니다."
c_info "삭제(s3:DeleteObject)는 주지 않습니다 — 백업 주체가 백업을 지울 수 없어야 합니다."

cat > "$WORK/policy.json" <<JSON
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": ["s3:ListBucket", "s3:GetBucketLocation"],
      "Resource": ["arn:aws:s3:::$BUCKET"]
    },
    {
      "Effect": "Allow",
      "Action": ["s3:PutObject", "s3:GetObject"],
      "Resource": ["arn:aws:s3:::$BUCKET/*"]
    }
  ]
}
JSON

mc_root_policy_create >/dev/null \
  || die "정책 생성/갱신에 실패했습니다."
mc_root admin policy info r "$POLICY" >/dev/null \
  || die "정책 등록 확인에 실패했습니다."
c_ok "정책 등록·검증 완료"

# ═══ 4. 전용 사용자 (사전 kubeseal 공개키 확보 후 발급) ═════════════════════
c_step "4/6  백업 전용 사용자 — $BK_USER"

# ROTATE=1 시 MinIO 비밀번호를 바꾼 뒤 kubeseal 실패로 기존 자격증명이 유실되지
# 않도록 컨트롤러 공개키 수신을 사용자 생성·교체보다 먼저 검증합니다.
kubeseal --fetch-cert \
  --controller-name="$CONTROLLER_NAME" \
  --controller-namespace="$CONTROLLER_NS" > "$WORK/pub-cert.pem" 2>/dev/null \
  || die "컨트롤러 공개키를 받지 못했습니다 (MinIO 변경 전 중단)."
[ -s "$WORK/pub-cert.pem" ] \
  || die "컨트롤러 공개키 파일이 비어 있습니다 (MinIO 변경 전 중단)."
c_ok "sealed-secrets 컨트롤러 공개키 사전 수신 완료"

USER_EXISTS=0
mc_root admin user info r "$BK_USER" >/dev/null 2>&1 && USER_EXISTS=1 || true

if [ "$USER_EXISTS" = "1" ] && [ "${ROTATE:-0}" != "1" ]; then
  die "사용자 '$BK_USER' 가 이미 있습니다.
    비밀번호를 새로 발급하려면(기존 백업 잡은 새 SealedSecret 적용 전까지 실패합니다):
      ROTATE=1 $0"
fi

# URL·환경변수·JSON 어디에 들어가도 깨지지 않도록 영숫자만 사용합니다(40자).
# `head -c`가 아니라 `cut`을 쓰는 이유: head는 원하는 만큼 읽고 파이프를 닫아
# 앞 단계에 SIGPIPE를 보내는데, set -o pipefail 아래에서는 그게 스크립트 중단으로
# 이어집니다. cut은 입력을 끝까지 읽습니다.
BK_PW="$(openssl rand -base64 90 | LC_ALL=C tr -dc 'A-Za-z0-9' | cut -c1-40)"
[ "${#BK_PW}" -eq 40 ] || die "비밀번호 생성에 실패했습니다."
export BK_USER BK_PW

if [ "$USER_EXISTS" = "1" ]; then
  c_warn "기존 사용자의 비밀번호를 교체합니다 (ROTATE=1)"
fi
mc_root_add_user >/dev/null || die "사용자 생성/교체 실패"
if ! ATTACH_ERR="$(mc_root admin policy attach r "$POLICY" --user "$BK_USER" 2>&1)"; then
  mc_root admin user info r "$BK_USER" 2>/dev/null | grep -Fq "$POLICY" \
    || die "정책 연결 실패: $ATTACH_ERR"
fi
c_ok "사용자 준비 + 정책 연결 완료 (비밀번호는 화면에 표시하지 않습니다)"

# ═══ 5. 권한 검증 (음성 테스트 포함, fail-closed) ═══════════════════════════
c_step "5/6  실제로 의도한 권한만 있는지 검증"

mc_bk() {
  docker run --rm -i \
    -e MINIO_ENDPOINT -e BK_USER -e BK_PW \
    --entrypoint sh "$MC_IMAGE" -c '
      set -eu
      umask 077
      export HOME=/tmp
      mc --config-dir /tmp/mc alias set b "$MINIO_ENDPOINT" "$BK_USER" "$BK_PW" </dev/null >/dev/null 2>&1 || exit 91
      exec mc --config-dir /tmp/mc "$@"
    ' _ "$@"
}

cleanup_setup_check() {
  # Object Lock(governance) + 버저닝 환경에서도 테스트 오브젝트를 깨끗이 제거합니다.
  mc_root rm --versions --bypass "r/$BUCKET/.setup-check" >/dev/null 2>&1 \
    || mc_root rm --versions "r/$BUCKET/.setup-check" >/dev/null 2>&1 \
    || mc_root rm "r/$BUCKET/.setup-check" >/dev/null 2>&1 \
    || true
}

mc_bk ls "b/$BUCKET" >/dev/null || die "백업 사용자가 버킷을 조회하지 못합니다."
c_ok "조회(ListBucket) 가능"

printf 'setup-check\n' | mc_bk pipe "b/$BUCKET/.setup-check" >/dev/null \
  || die "쓰기(PutObject) 실패"
c_ok "쓰기(PutObject) 가능"

if ! mc_bk cat "b/$BUCKET/.setup-check" >/dev/null; then
  cleanup_setup_check
  die "읽기(GetObject) 실패 — 반출 후 재검증이 불가능합니다."
fi
c_ok "읽기(GetObject) 가능 — 반출 후 checksum 재검증에 필요"

if mc_bk rm "b/$BUCKET/.setup-check" >/dev/null 2>&1; then
  cleanup_setup_check
  die "삭제(DeleteObject)가 허용되어 있습니다 — 최소권한 정책 위반으로 중단합니다."
fi
c_ok "삭제(DeleteObject) 차단됨 — 의도대로"

if mc_root ls "r/$NEGATIVE_BUCKET" >/dev/null 2>&1; then
  if mc_bk ls "b/$NEGATIVE_BUCKET" >/dev/null 2>&1; then
    cleanup_setup_check
    die "다른 버킷($NEGATIVE_BUCKET)에 접근이 허용되어 있습니다 — 최소권한 정책 위반으로 중단합니다."
  fi
  c_ok "다른 버킷($NEGATIVE_BUCKET) 접근 차단됨 — 최소권한 확인"
else
  c_info "($NEGATIVE_BUCKET 버킷이 없어 음성 테스트는 건너뜁니다)"
fi

cleanup_setup_check
c_ok "테스트 오브젝트 정리 완료"

# 루트 자격증명은 더 이상 불필요하므로 즉시 해제합니다.
unset MC_ROOT_USER MC_ROOT_PW

# ═══ 6. SealedSecret ════════════════════════════════════════════════════════
c_step "6/6  SealedSecret 생성"

# 비밀값을 --from-literal 로 넘기면 호스트 ps에 노출됩니다 → 파일로 전달합니다.
printf '%s' "$BK_USER" > "$WORK/ACCESS_KEY"
printf '%s' "$BK_PW"   > "$WORK/SECRET_KEY"
chmod 600 "$WORK/ACCESS_KEY" "$WORK/SECRET_KEY"

{
  cat <<HEADER
# =============================================================================
# 플랫폼 백업 NAS(MinIO) 자격증명 SealedSecret
# =============================================================================
# 생성·회전: ./scripts/setup-backup-nas-credentials.sh (교체 시 ROTATE=1)
# 상세 절차: docs/platform-backup-restore-runbook.md §14
# =============================================================================
HEADER
  kubectl create secret generic "$SECRET_NAME" \
    --namespace="$NS" \
    --from-file=ACCESS_KEY="$WORK/ACCESS_KEY" \
    --from-file=SECRET_KEY="$WORK/SECRET_KEY" \
    --dry-run=client -o yaml \
    | kubeseal --cert "$WORK/pub-cert.pem" --scope strict --format yaml
} > "$WORK/sealed.yaml" \
  || die "SealedSecret 생성에 실패했습니다."

grep -q "encryptedData" "$WORK/sealed.yaml" \
  || die "생성된 파일에 암호문이 없습니다 — 기존 파일을 덮어쓰지 않고 중단합니다."
mv "$WORK/sealed.yaml" "$SEALED_OUT"
c_ok "생성됨: ${SEALED_OUT#"$REPO_DIR"/}"
c_info "이 파일은 암호문이라 git에 커밋해도 안전합니다."

# ── 평문 보관용 파일 (사람이 패스워드 매니저로 옮기고 삭제) ─────────────────
[ ! -L "$PLAINTEXT_OUT" ] \
  || die "평문 출력 경로가 심볼릭 링크입니다: $PLAINTEXT_OUT"
cat > "$PLAINTEXT_OUT" <<TXT
# 플랫폼 백업 NAS(MinIO) 자격증명 — $(date -Iseconds)
#
# 이 값을 패스워드 매니저에 옮긴 뒤 **이 파일을 삭제**하세요:
#     rm -f "$PLAINTEXT_OUT"
#
# 왜 사람이 보관해야 하는가: 이 플랫폼은 sealed-secrets 컨트롤러 키를 백업하지
# 않는 대신 "패스워드 매니저의 평문으로 재봉인(reseal)"을 기본 복구 경로로
# 삼습니다(런북 §6). 클러스터를 재구축하면 이 값으로 SealedSecret을 다시
# 만들어야 합니다.

MinIO endpoint : $MINIO_ENDPOINT
Bucket         : $BUCKET
Access key     : $BK_USER
Secret key     : $BK_PW
Policy         : $POLICY (해당 버킷 읽기·쓰기, 삭제 불가)
Kubernetes     : secret/$SECRET_NAME @ namespace $NS
TXT
chmod 600 "$PLAINTEXT_OUT"

# ── 마무리 안내 ─────────────────────────────────────────────────────────────
cat <<DONE

╭──────────────────────────────────────────────────────────────╮
│  완료                                                         │
╰──────────────────────────────────────────────────────────────╯

  평문 자격증명이 아래 파일에만 기록되었습니다 (권한 600):
      $PLAINTEXT_OUT

  다음 순서로 마무리하세요.

    1) 위 파일을 열어 Access/Secret key를 패스워드 매니저에 저장
         cat "$PLAINTEXT_OUT"

    2) 저장을 확인했다면 파일 삭제
         rm -f "$PLAINTEXT_OUT"

    3) SealedSecret 커밋 (암호문이라 안전합니다)
         git add ${SEALED_OUT#"$REPO_DIR"/}
         git commit -m "feat: 백업 NAS 자격증명 SealedSecret"
         git push

  머지되면 ArgoCD가 Secret과 백업 CronJob을 배포합니다. 스케줄(02:00 KST)을
  기다리지 말고 수동으로 첫 실행을 검증하세요 — 절차는 런북 §14의 4단계에
  있습니다.

DONE
