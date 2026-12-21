# gitops-infra

[![validate](https://github.com/yhsk9200/gitops-infra/actions/workflows/validate.yaml/badge.svg)](https://github.com/yhsk9200/gitops-infra/actions/workflows/validate.yaml)

OCI Always Free 단일 노드(Ampere A1, 2 OCPU / 12GB) k3s 위에 플랫폼 공용 인프라 — IAM(Keycloak), 관측성(Prometheus/Grafana/Alertmanager, 로그 Loki/Alloy는 on-demand), 데이터베이스(PostgreSQL), MLOps(MLflow), 시크릿(Sealed Secrets) — 를 **ArgoCD App of Apps 패턴**으로 선언적으로 배포·운영하는 개인 GitOps 레포입니다.

목표는 "많은 컴포넌트를 띄우는 것"이 아니라, **제약(무료 티어, 단일 노드, 단독 운영) 아래에서 무엇을 채택하고 무엇을 버렸는지**를 코드와 문서로 남기는 것입니다.

> **🔴 라이브 데모 — [pulse.aporiax.duckdns.org](https://pulse.aporiax.duckdns.org)**
> 이 플랫폼 위에 온보딩된 첫 제품 테넌트([aporiax-pulse](https://github.com/yhsk9200/aporiax-pulse)). 클러스터의 실시간 상태(토폴로지 · ArgoCD 앱 인벤토리 · 노드 메트릭 · TLS 인증서 만료 · 최근 배포 피드 · active alerts)를 노출하는 대시보드입니다. 온보딩 판단과 격리 경계는 [ADR-0007](docs/adr/0007-first-product-tenant-onboarding.md).

### `aporiax` 생태계 지도

| 레포 | 구분 / 실행 위치 | 역할 | `gitops-infra`와의 관계 |
| --- | --- | --- | --- |
| **`gitops-infra`** *(이 레포)* | 프로덕션 플랫폼 (OCI k3s) | 공용 인프라(ArgoCD · PostgreSQL · Keycloak · Prometheus/Grafana/Alertmanager · MLflow) 및 테넌트 경계·알림 룰 소유 | 루트 App-of-Apps 컨트롤 플레인 |
| **[aporiax-pulse](https://github.com/yhsk9200/aporiax-pulse)** | 제품 테넌트 (`product-pulse`, 공개 TLS) | 클러스터 실시간 상태·배포 피드·인증서·알림 대시보드 (Next.js) | 전용 AppProject 평면 리프로 온보딩 + 플랫폼 소유 ArgoCD read RBAC ([ADR-0007](docs/adr/0007-first-product-tenant-onboarding.md)) |
| **[aporiax-forecast](https://github.com/yhsk9200/aporiax-forecast)** | MLOps 제품 테넌트 (`product-forecast`, 내부 서빙) | 클러스터 텔레메트리 예측 학습 CronJob · 이미지 베이킹 승격 PR · FastAPI 서빙 | MLflow/Prometheus 소비, 드리프트 룰·대시보드는 `gitops-infra` 소유 ([ADR-0010](docs/adr/0010-telemetry-forecaster-tenant-and-promotion.md)) |
| **[aporiax-lab](https://github.com/yhsk9200/aporiax-lab)** | 격리 실험 플레인 (Mac OrbStack k3s) | LLM/ML 실험 클러스터(Ollama · LiteLLM · Open WebUI · eval Job) | 컨트롤 플레인 완전 분리, tailnet 단방향 2경로만 연결(OCI Grafana←Lab Prometheus, Lab→OCI MLflow) ([ADR-0009](docs/adr/0009-isolated-ml-experiment-cluster.md)) |
| **`aporiax-triage`** *(예정)* | 운영 자동화 테넌트 *(계획)* | Alertmanager 알림·메트릭 기반 인시던트 1차 트리아지 및 원인 분석 보조 | 프로덕션 알림·관측 파이프라인과 연동 예정(격리 테넌트 경계 계승) |

## 1. 이 레포가 보여주는 것

- **App of Apps + sync wave 의존성 설계** — 시크릿 컨트롤러 → 시크릿 → 스토리지/TLS → DB → IAM → 관측성/MLOps → 알림·대시보드·제품 테넌트 순서를 wave로 강제
- **시크릿까지 GitOps** — 평문 시크릿 없이 `SealedSecret`만 커밋, 클러스터 교체 시 reseal 절차 문서화
- **트레이드오프 의사결정 기록(ADR)** — 단일 노드 토폴로지, 12GB 리핏, Harbor 제거, MLOps 피봇, 실험 플레인 분리 등 설계 근거를 [ADR-0001~0010](docs/adr/)으로 기록
- **CI 검증 게이트 (3종)** — PR/push마다 `kubeconform`, `helm template` 렌더링, 핀 고정 이미지의 `linux/arm64` manifest 가드를 실행
- **제품 테넌트 온보딩(멀티테넌시 경계)** — 별도 레포 제품(`aporiax-pulse`, `aporiax-forecast`, `family-routine-reward-app`)을 격리된 AppProject·네임스페이스·명시적 리소스 화이트리스트로 온보딩 ([ADR-0005](docs/adr/0005-iac-layering-and-repo-strategy.md) · [ADR-0007](docs/adr/0007-first-product-tenant-onboarding.md) · [ADR-0010](docs/adr/0010-telemetry-forecaster-tenant-and-promotion.md))
- **MLOps 라이프사이클 & 격리 실험 플레인** — 공용 MLflow(아티팩트는 tailnet 경유 MinIO@NAS) + 이미지 베이킹 승격 PR 루프(`aporiax-forecast`) + 프로덕션과 분리된 Mac 실험 클러스터(`aporiax-lab`)의 단방향 연결 계약 ([ADR-0008](docs/adr/0008-mlops-platform-pivot.md) · [ADR-0009](docs/adr/0009-isolated-ml-experiment-cluster.md) · [ADR-0010](docs/adr/0010-telemetry-forecaster-tenant-and-promotion.md))
- **운영 런북 & 백업 검증** — 클러스터 재구축, kubeconfig(tailnet/SSH 폴백), 백업/복구(`scripts/platform-backup.sh` 오프노드 실행 + 임시 DB 비파괴 복구 리허설 검증)

## 2. 핵심 의사결정 (ADR)

| 결정 | 트레이드오프 요약 | 문서 |
| --- | --- | --- |
| **단일 노드 토폴로지** | 2노드는 etcd 쿼럼이 없어 HA가 아니고, local-path PV는 노드에 고정되어 stateful 복원력이 0 — 분절된 노드보다 통합된 단일 노드가 낫다 | [ADR-0002](docs/adr/0002-single-node-cluster-topology.md) |
| **12GB 리핏 (free-tier 반감 대응)** | Always Free가 4 OCPU/24GB→2 OCPU/12GB로 축소(2026-06-15 정책 확정) — capability를 영구 삭제하지 않고 lean 상시(메트릭)+on-demand(로그)로 right-sizing | [ADR-0004](docs/adr/0004-refit-platform-for-12gb-free-tier.md) |
| **공용 Redis 제거** | 유일한 후보 소비자(Harbor)가 chart의 `lookup` 기반 `existingSecret` 제약으로 ArgoCD 렌더링과 비호환 — 빈 공용 컴포넌트를 유지하는 대신 제거 | [ADR-0003](docs/adr/0003-remove-shared-redis.md) |
| **Harbor 제거 — 레지스트리 오프클러스터화** | 공식 이미지가 amd64 전용이라 Ampere(arm64) 노드에서 기동 불가 + 실수요(GHCR로 충분) 대비 최중량 컴포넌트 — 유지 대신 제거, self-hosted 필요 시 arm64 네이티브(zot) on-demand 재검토 | [ADR-0006](docs/adr/0006-remove-harbor-registry-off-cluster.md) |
| **IaC 레이어링 + 레포 전략** | 프로비저닝→설정→배포 3레이어를 한 모노레포의 형제 디렉토리로, 단 **제품 경계는 별도 레포**로 분리 — 단독·단일 클러스터에서 멀티레포 인지비용은 정당화되지 않지만 제품은 수명주기가 다름 | [ADR-0005](docs/adr/0005-iac-layering-and-repo-strategy.md) |
| **첫 제품 테넌트 온보딩(권한 경계)** | 제품 레포에 **중첩 App-of-Apps를 두지 않음** — AppProject의 빈 `namespaceResourceWhitelist`는 프로젝트 전역 허용이라 테넌트가 `Application`을 생성해 경계를 이탈할 수 있음. 플랫폼 App-of-Apps의 평면 리프로 유지 | [ADR-0007](docs/adr/0007-first-product-tenant-onboarding.md) |
| **MLOps 플랫폼 피봇 (시뮬레이터 대체)** | 모델 승격을 **이미지 베이킹 PR**로 — 모델 배포가 코드 배포와 동일한 감사·롤백 경로를 갖고, 서빙이 아티팩트 스토어에서 런타임 디커플링됨. 아티팩트는 보유 NAS(MinIO, tailnet 전용)에 보관하고 MLflow `--serve-artifacts`로 프록시 | [ADR-0008](docs/adr/0008-mlops-platform-pivot.md) (0001 대체) |
| **격리 ML/LLMOps 실험 클러스터** | Mac(OrbStack arm64 VM)에 독립 k3s 클러스터(`aporiax-lab`)를 두어 프로덕션 blast radius 0 유지. 연결은 tailnet 기반 **단방향 3지점**(전송로 · OCI Grafana←Mac Prometheus · Mac 워크로드→OCI MLflow)만 허용하고, 원격 ArgoCD 관리·가용성 알림·교차 스케줄링은 금지 | [ADR-0009](docs/adr/0009-isolated-ml-experiment-cluster.md) |
| **첫 MLOps 제품 테넌트 + 이미지 베이킹 승격** | `aporiax-forecast`를 전용 AppProject(CronJob·Job·ConfigMap·ServiceMonitor 명시 추가, Ingress 불허)로 온보딩. GitHub Actions 러너의 tailnet 접근은 `tailscale/github-action` ephemeral 편입으로 해소, 드리프트 룰·대시보드는 플랫폼(`gitops-infra`) 소유 | [ADR-0010](docs/adr/0010-telemetry-forecaster-tenant-and-promotion.md) |

ADR 외에 values·매니페스트 주석으로 남긴 결정들:

- **Prometheus 경량화(retention 5d / limit 1Gi)** — 12GB 리핏의 메모리 우선순위화 (`helm-values/monitoring/kube-prometheus-stack-values.yaml`, [ADR-0004](docs/adr/0004-refit-platform-for-12gb-free-tier.md))
- **Alloy를 DaemonSet이 아닌 단일 Deployment**로 운영 — hostPath/privileged 회피의 대가로 복원력 일부 양보 (`helm-values/monitoring/alloy-values.yaml`)
- **Loki single-binary + 캐시/카나리 제거** — 단일 노드 자원에 맞춘 최소 구성. 로그 스택은 on-demand(`apps-ondemand/`) (`helm-values/monitoring/loki-values.yaml`)
- **컨트롤 플레인 UI 비노출 · tailnet 전용 NodePort** — Grafana·Keycloak·제품 웹은 Let's Encrypt TLS 공개(Traefik HTTP→HTTPS 전역 301), MLflow(`30500`)·Prometheus(`30900`)는 OCI 방화벽 뒤 tailnet 전용, ArgoCD·Alertmanager는 port-forward 전용
- **백업은 절차 검증 우선** — 자동화 전에 수동 스크립트(`scripts/platform-backup.sh`)와 비파괴 복구 리허설을 먼저 실측 검증 (`docs/platform-backup-restore-runbook.md` §12·§13; tailnet 경유 NAS 자동 반출은 후속 자동화 대상)
- **Bitnami 카탈로그 개편 대응 + CI arm64 가드** — 차트는 Docker Hub OCI 레지스트리, 이미지는 `bitnamilegacy/*` 고정 태그로 핀하고 `.github/workflows/validate.yaml`에서 모든 핀 고정 이미지의 `linux/arm64` manifest를 검증

## 3. 아키텍처

```mermaid
flowchart LR
  subgraph repo["GitHub · gitops-infra"]
    direction TB
    BOOT["bootstrap/<br/>platform-root-infra"]
    APPS["apps/<br/>Application · AppProject"]
    CONF["helm-values/ · manifests/"]
  end

  subgraph oci["OCI 단일 노드 k3s · Ampere A1 2 OCPU / 12GB"]
    direction TB
    ARGO["ArgoCD (App of Apps)"]

    subgraph base["wave -10~1 · 기반"]
      direction LR
      SS["Sealed Secrets"] --> SEC["Secret 복호화"]
      STO["local-path PVC"]
      CM["cert-manager · Traefik 301"]
    end

    subgraph data["wave 1~2 · 데이터/IAM"]
      direction LR
      PG[("PostgreSQL<br/>keycloak_db · mlflow_db")]
      KC["Keycloak (OIDC)"]
    end

    subgraph obs["wave 3~5 · 관측성 · MLOps"]
      direction LR
      PROM["Prometheus · Grafana<br/>Alertmanager → Telegram"]
      RULES["Rules · Dashboards"]
      MLF["MLflow<br/>(NodePort 30500)"]
    end

    subgraph tenants["wave 5 · 제품 테넌트 (AppProject 격리)"]
      direction LR
      PULSE["product-pulse<br/>(aporiax-pulse)"]
      FCST["product-forecast<br/>(aporiax-forecast)"]
      ROUT["product-routine<br/>(family-routine)"]
    end

    subgraph ond["apps-ondemand · 로그 (on-demand)"]
      direction LR
      LOKI["Loki"]
      ALLOY["Alloy"]
    end
  end

  subgraph nas["NAS (Synology DS920+) · Tailscale tailnet"]
    MINIO[("MinIO<br/>mlflow-artifacts")]
  end

  subgraph lab["Mac 격리 실험 클러스터 · aporiax-lab (ADR-0009)"]
    direction TB
    LABPROM["Lab Prometheus<br/>(NodePort 30090)"]
    LABLLM["Open WebUI · LiteLLM · Eval Job<br/>→ Host Ollama (Metal GPU)"]
  end

  BOOT -. "kubectl apply (1회)" .-> ARGO
  ARGO -- "sync (wave 순서)" --> base --> data --> obs --> tenants
  ARGO -. "kubectl apply (필요 시)" .-> ond
  KC -- "keycloak_db" --> PG
  MLF -- "mlflow_db" --> PG
  MLF -- "proxied artifacts (tailnet)" --> MINIO
  FCST -- "학습 CronJob → 모델 등록" --> MLF
  FCST -- "/metrics → 예측·드리프트" --> PROM
  ALLOY -. "pod 로그/이벤트" .-> LOKI
  PROM -. "Loki datasource" .-> LOKI
  PROM -- "단방향 읽기 (계약 ②)" --> LABPROM
  LABLLM -- "단방향 기록 (계약 ③)" --> MLF
```

## 4. 배포 구조

최초 부트스트랩은 `bootstrap/platform-root-infra.yaml`을 수동 적용합니다. 이후 Root Application이 `apps/` 디렉토리의 자식 리소스 **21개(AppProject 4 + Application 17)**를 sync wave 순서대로 자동 동기화합니다.

```text
platform-root-infra
└── apps/                                    ← root가 자동 동기화 (상시)
    ├── appproject-platform-infra            ← 플랫폼 공용 AppProject
    ├── platform-infra-namespaces            ← platform-* 및 product-* 네임스페이스
    ├── platform-system-sealed-secrets
    ├── platform-infra-secrets
    ├── platform-infra-storage
    ├── platform-system-cert-manager
    ├── platform-system-traefik              ← HTTP(80) → HTTPS(443) 전역 301
    ├── platform-system-cert-manager-issuer  ← Let's Encrypt ClusterIssuer
    ├── platform-system-tenant-rbac          ← product-pulse용 ArgoCD 앱 read Role
    ├── platform-db-postgres                 ← keycloak_db + mlflow_db
    ├── platform-iam-keycloak
    ├── platform-monitoring-prometheus       ← Prometheus + Grafana + Alertmanager
    ├── platform-mlops-mlflow                ← MLflow tracking/registry (ADR-0008)
    ├── platform-monitoring-rules            ← platform-rules + forecast-rules
    ├── platform-monitoring-dashboards       ← forecast-dashboard (Grafana sidecar)
    │
    │   # 제품 테넌트 온보딩 (ADR-0007 / ADR-0010) — 격리 AppProject 하의 평면 리프
    ├── appproject-product-pulse             ← aporiax-pulse AppProject
    ├── product-pulse-web                    ← aporiax-pulse 리프 Application
    ├── appproject-product-forecast          ← aporiax-forecast AppProject
    ├── product-forecast-serving             ← aporiax-forecast 리프 Application
    ├── appproject-product-routine           ← family-routine-reward-app AppProject
    └── product-routine-web                  ← family-routine-reward-app 리프 Application

apps-ondemand/                               ← root 스캔 제외, 필요 시 kubectl apply (ADR-0004)
    ├── platform-monitoring-loki
    └── platform-monitoring-alloy
```

### Sync Wave

| Wave | 리소스 / Application | 역할 |
| --- | --- | --- |
| `-10` | `appproject-platform-infra`, `appproject-product-{pulse,forecast,routine}` | 플랫폼·제품 테넌트 ArgoCD AppProject |
| `-3` | `platform-infra-namespaces` | 공용·테넌트 네임스페이스 생성 |
| `-2` | `platform-system-sealed-secrets` | Sealed Secrets controller |
| `-1` | `platform-infra-secrets` | `manifests/security/` SealedSecret 리소스 |
| `0` | `platform-infra-storage`, `platform-system-cert-manager`, `platform-system-traefik` | 기본 스토리지, cert-manager, Traefik HTTPS 리다이렉트 |
| `1` | `platform-db-postgres`, `platform-system-cert-manager-issuer`, `platform-system-tenant-rbac` | PostgreSQL, Let's Encrypt ClusterIssuer, 테넌트 경계 RBAC |
| `2` | `platform-iam-keycloak` | 인증/인가 (OIDC) |
| `3` | `platform-monitoring-prometheus`, `platform-mlops-mlflow` | Prometheus/Grafana/Alertmanager, MLflow |
| `5` | `platform-monitoring-rules`, `platform-monitoring-dashboards`, `product-{pulse-web,forecast-serving,routine-web}` | 알림 룰, 대시보드, 제품 테넌트 워크로드 |

> 로그 스택(`platform-monitoring-loki`, `platform-monitoring-alloy`)은 `apps-ondemand/`로 분리된 **on-demand** 컴포넌트입니다. root가 자동 배포하지 않으며, 필요할 때 `kubectl apply -f apps-ondemand/`로 띄웁니다 ([ADR-0004](docs/adr/0004-refit-platform-for-12gb-free-tier.md)).
>
> **제품 테넌트** 3종(`product-pulse`, `product-forecast`, `product-routine`)은 같은 `apps/` 아래 평면 리프로 등록되지만 각자 전용 AppProject로 권한이 격리됩니다 — `clusterResourceWhitelist: []`와 필요한 namespaced kind만 명시한 화이트리스트를 유지하며 자기 네임스페이스에만 배포합니다 ([ADR-0007](docs/adr/0007-first-product-tenant-onboarding.md) · [ADR-0010](docs/adr/0010-telemetry-forecaster-tenant-and-promotion.md)).

### 네임스페이스

| Namespace | 용도 |
| --- | --- |
| `platform-system` | Sealed Secrets |
| `platform-db` | PostgreSQL |
| `platform-iam` | Keycloak |
| `platform-monitoring` | Prometheus, Grafana, Alertmanager (Loki/Alloy는 on-demand) |
| `platform-mlops` | MLflow tracking server & model registry ([ADR-0008](docs/adr/0008-mlops-platform-pivot.md)) |
| `cert-manager` | cert-manager controller |
| `product-pulse` | 제품 테넌트 [aporiax-pulse](https://github.com/yhsk9200/aporiax-pulse) (클러스터 상태 대시보드, ADR-0007) |
| `product-forecast` | 제품 테넌트 [aporiax-forecast](https://github.com/yhsk9200/aporiax-forecast) (텔레메트리 예측 MLOps, ADR-0010) |
| `product-routine` | 제품 테넌트 `family-routine-reward-app` (private 레포, 자체 PVC/백업 CronJob) |

## 5. 디렉토리 구조

```text
gitops-infra/
├── .github/workflows/
│   └── validate.yaml          ← CI 3종: kubeconform + helm template + arm64 manifest 가드
├── bootstrap/
│   └── platform-root-infra.yaml
├── apps/                      ← ArgoCD Application/AppProject 정의 (root 자동 동기화, 상시)
├── apps-ondemand/             ← on-demand Application (Loki/Alloy, ADR-0004)
├── images/
│   └── mlflow/                ← MLflow 커스텀 이미지 (psycopg2/boto3 포함, arm64 멀티아치)
├── manifests/
│   ├── argocd/                ← 테넌트 경계 관통 RBAC (플랫폼 소유)
│   ├── cert-manager/          ← Let's Encrypt ClusterIssuer
│   ├── mlops/                 ← MLflow Deployment + tailnet NodePort Service
│   ├── monitoring/
│   │   ├── dashboards/        ← Grafana 프로비저닝 대시보드 (forecast-dashboard)
│   │   └── rules/             ← PrometheusRule (platform-rules, forecast-rules)
│   ├── namespaces/            ← platform-* 및 product-* 네임스페이스
│   ├── security/              ← SealedSecret (reseal 명령 주석 포함)
│   ├── storage/               ← 공용 Storage/PVC 매니페스트
│   └── traefik/               ← k3s 번들 Traefik HelmChartConfig (HTTPS 301)
├── helm-values/
│   ├── database/
│   ├── iam/
│   ├── monitoring/
│   └── system/
├── scripts/
│   └── platform-backup.sh     ← 오프노드 루틴 백업 스크립트 (read-only)
└── docs/
    ├── adr/                   ← 의사결정 기록 (0001~0010)
    ├── cluster-access-kubeconfig.md
    ├── cluster-rebuild-runbook.md
    ├── platform-backup-restore-runbook.md
    ├── platform-mlops-setup.md
    ├── product-tenant-onboarding-guide.md
    ├── tailnet-minio-runbook.md
    ├── telemetry-forecaster-plan.md
    └── ...
```

## 6. 최초 부트스트랩

클러스터에 SealedSecret을 재암호화한 뒤 Root Application을 적용합니다. 전체 절차는 [docs/cluster-rebuild-runbook.md](docs/cluster-rebuild-runbook.md)를 따릅니다.

```bash
kubectl apply -f bootstrap/platform-root-infra.yaml
```

ArgoCD는 이후 `apps/` 아래 Application을 sync wave 순서대로 배포합니다.

## 7. SealedSecret 재암호화

이 저장소의 SealedSecret은 대상 클러스터의 Sealed Secrets 공개키로 다시 암호화해야 합니다.

```bash
kubeseal --fetch-cert \
  --controller-name=sealed-secrets-controller \
  --controller-namespace=platform-system \
  > pub-cert.pem
```

관리 중인 Secret (`manifests/security/`):

| Secret | Namespace | 주요 key | 비고 |
| --- | --- | --- | --- |
| `postgres-db-secret` | `platform-db` | `postgres-password`, `keycloak-password` | PostgreSQL superuser와 앱 DB 계정 (구 `harbor-password` 키는 다음 reseal 시 제거 예정) |
| `keycloak-admin-secret` | `platform-iam` | `admin-password` | Keycloak 관리자 |
| `keycloak-db-secret` | `platform-iam` | `keycloak-password` | `postgres-db-secret`의 `keycloak-password`와 동일 값 |
| `grafana-admin-secret` | `platform-monitoring` | `admin-user`, `admin-password` | Grafana 관리자 |
| `grafana-oidc-secret` | `platform-monitoring` | `GF_AUTH_GENERIC_OAUTH_CLIENT_SECRET` | Keycloak `platform` realm `grafana` client secret |
| `alertmanager-telegram-token` | `platform-monitoring` | `token` | Alertmanager Telegram 봇 토큰 |
| `mlflow-secret` | `platform-mlops` | `MLFLOW_BACKEND_STORE_URI`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` | `mlflow_db` 접속 URI + MinIO@NAS `mlflow` 전용 키 (`docs/platform-mlops-setup.md`) |
| `repo-family-routine-reward-app` | `argocd` | `type`, `url`, `username`, `password` | ArgoCD private 테넌트 레포 접근 자격증명 |

## 8. 컴포넌트

| 컴포넌트 | Chart / Image | Version | 비고 |
| --- | --- | --- | --- |
| PostgreSQL | `bitnamicharts/postgresql` (OCI) | `18.5.19` (img `17.6.0-debian-12-r4`) | `keycloak_db`, `mlflow_db` 공용 DB |
| Keycloak | `bitnamicharts/keycloak` (OCI) | `25.2.0` (img `26.3.3-debian-12-r0`) | `platform` realm, Grafana OIDC SSO |
| Sealed Secrets | `bitnami/sealed-secrets` | `2.18.4` | 시크릿 GitOps 복호화 |
| cert-manager | `jetstack/cert-manager` | `v1.17.0` | Let's Encrypt TLS 자동 발급 |
| Prometheus Stack | `prometheus-community/kube-prometheus-stack` | `83.6.0` | Prometheus, Grafana, Alertmanager, node-exporter, kube-state-metrics |
| MLflow | `ghcr.io/yhsk9200/mlflow` (`images/mlflow/`) | `v3.6.0-pg1` | 공식 `v3.6.0` + `psycopg2`/`boto3` 커스텀 멀티아치 빌드 |
| Loki *(on-demand)* | `grafana/loki` | `6.46.0` | `apps-ondemand/` |
| Alloy *(on-demand)* | `grafana/alloy` | `1.7.0` | `apps-ondemand/` |

> Bitnami 차트(PostgreSQL/Keycloak)는 2025-08 카탈로그 개편으로 `charts.bitnami.com`이 폐쇄되어 Docker Hub OCI 레지스트리(`registry-1.docker.io/bitnamicharts`)에서 받습니다 — Application `repoURL`은 스킴 없는 형식을 사용합니다(`oci://` 스킴은 ArgoCD 3.x에서 401 유발, `docs/cluster-rebuild-runbook.md` 3.2 참조). 핀 고정한 모든 이미지는 `.github/workflows/validate.yaml`의 `arm64-manifest` 잡이 `linux/arm64` 지원을 자동 검증합니다.

## 9. 운영 메모

### Keycloak (IAM / SSO)

Keycloak은 `helm-values/iam/keycloak-values-prod.yaml`을 사용하여 [aporiax-auth.duckdns.org](https://aporiax-auth.duckdns.org)(Let's Encrypt TLS)로 운영 중입니다. `platform` realm OIDC(PKCE)가 Grafana SSO와 연동되어 있으며, realm role(`platform-admin` / `platform-operator`)이 Grafana `Admin` / `Editor` / `Viewer` 역할로 자동 매핑됩니다.

- [docs/keycloak-operations.md](docs/keycloak-operations.md)
- [docs/keycloak-rbac-plan.md](docs/keycloak-rbac-plan.md)
- [docs/keycloak-manual-rbac-checklist.md](docs/keycloak-manual-rbac-checklist.md)

### 컨테이너 레지스트리

클러스터 내 레지스트리(Harbor)는 운영하지 않습니다 — 공식 이미지가 amd64 전용이라 Ampere(arm64) 노드에서 기동 불가했고, 실수요 대비 최중량 컴포넌트였습니다. 이미지 저장은 **GHCR**을 사용하며, 플랫폼과 제품 레포 CI 모두 `linux/arm64` manifest를 검증합니다. 근거와 경위는 [ADR-0006](docs/adr/0006-remove-harbor-registry-off-cluster.md).

### Observability / Alerting

- **메트릭 상시 · 로그 on-demand**: Prometheus/Grafana/Alertmanager는 lean 설정(retention 5d, 1Gi limit)으로 상시 가동하고, Loki/Alloy는 `apps-ondemand/`에서 필요 시 기동합니다 ([ADR-0004](docs/adr/0004-refit-platform-for-12gb-free-tier.md)).
- **Telegram 알림 파이프라인**: Alertmanager가 `telegram-platform` receiver로 알림을 전송합니다(봇 토큰은 `alertmanager-telegram-token` SealedSecret 격리). 메타 알림(`Watchdog`, `InfoInhibitor`)은 `null`로 라우팅해 노이즈를 차단했고, Prometheus `externalUrl`을 tailnet NodePort(`http://<oci-tailnet-ip>:30900`)로 지정해 텔레그램 알림의 Source 링크를 바로 열 수 있습니다.
- **커스텀 룰 & 대시보드**:
  - `manifests/monitoring/rules/platform-rules.yaml` — `platform-*` 네임스페이스 제네릭 가용성·용량·스크레이프 룰
  - `manifests/monitoring/rules/forecast-rules.yaml` — `aporiax-forecast` 예측 오차 recording rule + persistence 베이스라인 대비 드리프트(`ForecastModelDrift`)·staleness 룰
  - `manifests/monitoring/dashboards/forecast-dashboard.yaml` — Grafana sidecar 자동 프로비저닝 대시보드(예측 vs 실측)
- **실험 플레인 관측 연결 (ADR-0009 계약 ②)**: OCI Grafana에 `aporiax-lab-prometheus`(`http://<lab-tailnet-ip>:30090`, tailnet)가 읽기 단방향 datasource로 연결되어 있습니다. Mac 미가동 시 해당 패널만 no data로 표시되며 가용성 알림은 걸지 않습니다.

- [docs/platform-observability-checklist.md](docs/platform-observability-checklist.md) · [docs/platform-alerting-todo.md](docs/platform-alerting-todo.md)

### MLOps (MLflow + MinIO@NAS)

`platform-mlops` 네임스페이스에 MLflow tracking server & model registry가 가동 중입니다([ADR-0008](docs/adr/0008-mlops-platform-pivot.md)). backend store는 공용 PostgreSQL의 `mlflow_db`, 아티팩트 스토어는 tailnet 경유 NAS(Synology DS920+)의 MinIO `mlflow-artifacts` 버킷입니다. `--serve-artifacts` 프록시 모드를 사용해 S3 자격증명을 MLflow 서버 하나로 격리하고, UI/API는 공인 노출 없이 클러스터 내부(ClusterIP) 및 tailnet NodePort(`30500`)로만 접근합니다.

- [docs/platform-mlops-setup.md](docs/platform-mlops-setup.md) · [docs/tailnet-minio-runbook.md](docs/tailnet-minio-runbook.md)

### Backup / Restore

단일 노드 = 단일 장애점이므로 백업이 유일한 복원 수단입니다. 재구성 불가능한 stateful 자산은 **`keycloak_db`와 `mlflow_db`** 두 개로 좁혀집니다(GitOps·SealedSecret은 GitHub, 평문은 패스워드 매니저에서 reseal, MLflow 아티팩트는 MinIO@NAS 소재, `product-pulse`·`product-forecast`는 무상태, `product-routine`은 자체 백업).

- **오프노드 루틴 백업 (검증 완료)**: `scripts/platform-backup.sh` — 클러스터 read-only로 두 DB를 `pg_dump -Fc` + `pg_restore --list` + GitOps commit + `manifest.yaml` + `checksums.sha256` 세트로 생성합니다. 2026-07-26 tailnet kubeconfig 기반 오프노드 첫 실행 및 임시 DB 비파괴 복구 리허설(`pg_restore` rc=0, error 0)을 완료했습니다.
- **NAS 자동 반출(후속 작업)**: tailnet 도입 이후 클러스터→MinIO@NAS 경로가 이미 열려 있어, 전용 버킷·최소권한 자격증명 기반의 자동 반출을 후속 작업으로 진행 중입니다(런북 §13).
- **컨트롤러 키**: 최고 민감 자산이므로 루틴 백업에서 제외하고, reseal 대신 키 복원을 원할 때만 수동·암호화 보관합니다(런북 §6).

- [scripts/platform-backup.sh](scripts/platform-backup.sh) · [docs/platform-backup-restore-runbook.md](docs/platform-backup-restore-runbook.md)

## 10. 연계 프로젝트 (제품 테넌트 & 실험 플레인)

이 레포는 플랫폼 공용 인프라와 온보딩 경계(AppProject · 네임스페이스 · RBAC · 리프 Application)만 소유하며, 제품 코드와 격리 실험 클러스터는 별도 레포로 분리합니다 ([ADR-0005](docs/adr/0005-iac-layering-and-repo-strategy.md) · [ADR-0009](docs/adr/0009-isolated-ml-experiment-cluster.md)).

| 프로젝트 | 역할 / 배치 | 경계 및 연동 요약 |
| --- | --- | --- |
| **[aporiax-pulse](https://github.com/yhsk9200/aporiax-pulse)** | 제품 테넌트 (`product-pulse`, 공개 [pulse.aporiax.duckdns.org](https://pulse.aporiax.duckdns.org)) | TypeScript/Next.js 기반 클러스터 실시간 상태 대시보드(v2: 토폴로지 그래프 · ArgoCD 앱 인벤토리 · 노드 메트릭 · TLS 인증서 만료 · 최근 배포 피드 · active alerts 칩). `product-pulse` AppProject로 격리되며, ArgoCD 앱 목록 read 권한만 플랫폼 소유 Role(`platform-system-tenant-rbac`)로 부여 ([ADR-0007](docs/adr/0007-first-product-tenant-onboarding.md)) |
| **[aporiax-forecast](https://github.com/yhsk9200/aporiax-forecast)** | MLOps 제품 테넌트 (`product-forecast`, 클러스터 내부 서빙) | 클러스터 자기 텔레메트리(노드 메모리 30분 후) 예측 파이프라인. in-cluster 학습 CronJob(차분 특징 + Ridge, walk-forward 검증) → MLflow 등록 → 사람 `champion` 지정 → Tailscale-in-CI 이미지 베이킹 PR → GHCR → ArgoCD 서빙(FastAPI, 런타임 MLflow/NAS 미접근, `feature_set` fail-closed 검증). 관측은 `forecast-dashboard` + `ForecastModelDrift` Telegram 알림 ([ADR-0010](docs/adr/0010-telemetry-forecaster-tenant-and-promotion.md) · [실행 기록](docs/telemetry-forecaster-plan.md)) |
| **[aporiax-lab](https://github.com/yhsk9200/aporiax-lab)** | 격리 실험 플레인 (Mac OrbStack arm64 VM `mlx-1`, k3s `v1.32.13`) | 프로덕션과 컨트롤 플레인이 완전 분리된 독립 ML/LLMOps 실험 클러스터(plain manifests + `kubectl apply -k`). 호스트 네이티브 Ollama(Metal GPU) + 클러스터 Open WebUI / LiteLLM 게이트웨이 / eval Job 구성(S1~S3 완료). OCI와의 연결은 tailnet 단방향 계약(OCI Grafana ← Mac Prometheus `30090`, Mac eval → OCI MLflow `30500`)으로만 제한 ([ADR-0009](docs/adr/0009-isolated-ml-experiment-cluster.md)) |
| `family-routine-reward-app` *(private)* | 제품 테넌트 (`product-routine`) | 웹 앱 테넌트. `appproject-product-routine`으로 격리하며 private 레포 자격증명(`repo-family-routine-reward-app`), `SealedSecret`, 자체 SQLite 영속화 PVC 및 백업 `CronJob`까지 화이트리스트에 명시 허용 |

새 제품 테넌트 온보딩 계약과 템플릿은 [docs/product-tenant-onboarding-guide.md](docs/product-tenant-onboarding-guide.md)에 정리되어 있습니다.

## 11. 현재 상태와 서비스 접속

**현재 상태**: OCI 단일 노드(`<oci-node-ip>` / tailnet `aporiax-instance` `<oci-tailnet-ip>`, k3s `v1.32.13`, arm64)에서 플랫폼 공용 인프라(PostgreSQL · Keycloak · Prometheus/Grafana/Alertmanager · MLflow)와 제품 테넌트 3종(`aporiax-pulse`, `aporiax-forecast`, `family-routine-reward-app`)이 ArgoCD로 운영 중입니다. 클러스터 `kubectl` 접근은 Tailscale 기반 방식 C(`~/.kube/oci-platform-tailnet.yaml`, `aporiax-instance:6443`)로 전환되었고 SSH 터널(방식 B)을 폴백으로 유지합니다 ([접근 가이드](docs/cluster-access-kubeconfig.md)).

### 서비스 접속

| 서비스 | 경로 / URL | 접근 방식 |
| --- | --- | --- |
| aporiax-pulse (상태 대시보드) | [pulse.aporiax.duckdns.org](https://pulse.aporiax.duckdns.org) | 공개 (Let's Encrypt TLS) |
| Grafana | [aporiax.duckdns.org](https://aporiax.duckdns.org) | 공개 (Keycloak `platform` realm SSO) |
| Keycloak | [aporiax-auth.duckdns.org](https://aporiax-auth.duckdns.org) | 공개 (`platform` realm) |
| Prometheus | `http://<oci-tailnet-ip>:30900` | **tailnet 전용 NodePort** (공인 차단, 알림 Source 링크용) |
| MLflow | `http://<oci-tailnet-ip>:30500` | **tailnet 전용 NodePort** (공인 차단, `aporiax-lab` 기록 · 베이킹 CI용) |
| ArgoCD / Alertmanager | `kubectl port-forward` | **의도적 비공개** — 컨트롤 플레인성 UI ([접근 가이드](docs/cluster-access-kubeconfig.md)) |
| aporiax-forecast (`/predict`, `/metrics`) | 클러스터 내부 ClusterIP | **의도적 비공개** — Prometheus 스크레이프·내부 소비 전용 (Ingress 불허) |

![ArgoCD 앱 트리 — root-infra 자식 fan-out 스냅샷 (2026-07-14 촬영, 이후 platform-mlops·product-forecast 추가)](docs/images/argocd-app-tree.png)

### 진행 현황 및 남은 작업

완료된 주요 마일스톤:
- [x] 단일 노드 재구축 및 12GB 리핏 + Harbor 제거(GHCR 전환) + CI 3종 게이트(kubeconform · helm template · arm64 가드)
- [x] Keycloak prod 노출 + Grafana OIDC SSO(PKCE, realm role 매핑)
- [x] Alertmanager → Telegram 알림 파이프라인 + `InfoInhibitor` 노이즈 튜닝 + Prometheus `externalUrl`
- [x] 제품 테넌트 온보딩: `aporiax-pulse`(v2 라이브), `family-routine-reward-app`, `aporiax-forecast`(C1~D2 전 구간 + 첫 실운영 드리프트 대응 완료)
- [x] MLOps 공용 서비스: Tailscale + MinIO@NAS + `platform-mlops-mlflow` 활성화
- [x] 격리 실험 클러스터 `aporiax-lab` 부트스트랩 + 단방향 연결 계약(관측 ② · 기록 ③) + LLM 스택 S1~S3
- [x] 백업·복구 첫 실측 실행 및 임시 DB 비파괴 복구 리허설 완료 (`docs/platform-backup-restore-runbook.md` §12·§13)

남은 운영 작업:
- [ ] 플랫폼 백업 자동화 — in-cluster CronJob → MinIO@NAS 자동 반출·검증 및 실패 알림 도입 (`feat/platform-backup-automation`)
- [ ] Harbor 잔재 정리 — PostgreSQL의 빈 `harbor_registry` DB / `harbor_admin` role 삭제 및 `postgres-db-secret` 2키 reseal(파괴적 작업, 별도 점검 시 수행)
- [ ] Alertmanager 장기 노이즈 튜닝 및 분기별 복구 리허설
