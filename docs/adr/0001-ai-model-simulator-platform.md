# ADR-0001: AI 모델 시뮬레이터 플랫폼 구성 방향

## 상태

**ADR-0008로 대체됨** (2026-07-10): 시뮬레이터 제품 구상은 폐기하고 [ADR-0008](0008-mlops-platform-pivot.md)의 MLOps 라이프사이클 플랫폼으로 피봇했다.

## 날짜

2026-05-03 (2026-07-10 대체, 요약 보존)

## 초기 구상 요약

초기에는 `platform-infra` 위에 AI 모델 파일을 불러와 시뮬레이션을 실행·검증하는 별도 서비스(Simulator UI/Backend)를 구축하려 했다.

- **저장소 경계**: 공용 인프라(`platform-infra`)와 분리된 별도 AI GitOps 저장소(별도 App of Apps 단위)로 구성한다.
- **핵심 구성**: MinIO(아티팩트 스토어), MLflow(모델 레지스트리·메타데이터), Simulator UI/Backend를 1차 아키텍처로 둔다.
- **승격·오케스트레이션 원칙**: 고정 stage 대신 MLflow alias(`champion` 등)·tag 중심의 수동 승인 모델을 따르고, Kubeflow는 파이프라인 자동화 실수요가 명확해질 때까지 보류한다.

## ADR-0008 피봇 경위

이후 두 달 사이 레포 전략([ADR-0005](0005-iac-layering-and-repo-strategy.md)), 제품 테넌트 경계([ADR-0007](0007-first-product-tenant-onboarding.md)), arm64 제약([ADR-0006](0006-remove-harbor-registry-off-cluster.md)), OCI 12GB 무료 한도 확정([ADR-0004](0004-refit-platform-for-12gb-free-tier.md))과 보유 NAS 자산이 반영되며 전제가 바뀌었다.

- **승계**: MLflow 중심 레지스트리, MinIO 기반 아티팩트 저장(NAS 오프로드), alias/tag 기반 수동 승인 모델, Kubeflow 보류 기준.
- **폐기**: 시뮬레이터 전용 UI/Backend 구축 및 "AI 영역 전체를 별도 App of Apps 레포로 분리"하는 구조(공용 MLflow는 이 레포에 두고, ML 제품은 테넌트 레포로 분리).
