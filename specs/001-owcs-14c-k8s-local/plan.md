# Implementation Plan: WebCenter Sites 14c sobre Kubernetes local con Oracle DB 26

**Branch**: `001-owcs-14c-k8s-local` | **Date**: 2026-12-01 | **Spec**: [spec.md](spec.md)

**Input**: `specs/001-owcs-14c-k8s-local/spec.md`

## Summary

Instalar Oracle WebCenter Sites 14.1.2.0.0 en Rancher Desktop (k3s/WSL2, Windows, 32 GB) con operador WebLogic 4.2.9, Oracle DB 26 Free en el clúster y acceso por Traefik en `localhost:<puerto>`. Enfoque: seguir la doc oficial (Domain on PV, RCU dentro del job de creación de dominio, ingress-per-domain de `fmw-kubernetes`) adaptando solo lo necesario `[PoC]` (k3s, DB 26, PV local-path, dimensionado reducido). Entregable = scripts PowerShell/bash + inputs versionados + docs en español, con check por fase y limpieza parcial/total.

## Technical Context

**Language/Version**: PowerShell 5.1 (orquestación Windows) + sh/bash (scripts oficiales de `fmw-kubernetes`, ejecutados en WSL2); YAML.

**Primary Dependencies**: Rancher Desktop (k3s, K8s 1.29.x ≥1.29.1), Helm ≥3.10.2, kubectl, WebLogic Kubernetes Operator 4.2.9, repo `oracle/fmw-kubernetes` (`OracleWebCenterSites/kubernetes`), Traefik (incluido en k3s o chart oficial), imagen `container-registry.oracle.com/middleware/webcentersites:14.1.2.0.0`.

**Storage**: Oracle DB 26 Free en pod con PVC local-path `[PoC]`; PV/PVC de dominio con local-path/hostPath `[PoC]` (doc Oracle: NFS).

**Testing**: Scripts de verificación por fase (`kubectl`, `curl`); sin tests unitarios. Ver `quickstart.md` y `contracts/phase-checks.md`.

**Target Platform**: Windows 11 + WSL2 + Rancher Desktop, single-node.

**Project Type**: Infraestructura como código / procedimiento documentado (sin app).

**Performance Goals**: N/A (PoC). Instalación completa ≤ 4 h sin descarga de imágenes (SC-001).

**Constraints**: 32 GB RAM compartidos; Admin 4 GB + 1 Managed con heap reducido `[PoC]`; proxy corporativo; login a container-registry.oracle.com; cero secretos en git.

**Scale/Scope**: 1 usuario, 1 nodo, 1 dominio (`wcsitesinfra`), 1 Managed Server.

Unknowns residuales (versiones concretas, imagen DB 26, puertos) resueltos o diferidos con criterio en [research.md](research.md); ninguno queda como `NEEDS CLARIFICATION` bloqueante para el diseño.

## Constitution Check

*Gate previo a Phase 0 y re-evaluado tras Phase 1.*

| Principio | Estado | Evidencia |
|-----------|--------|-----------|
| I. Doc oficial como fuente | PASS | Cada decisión en research.md cita sección oficial; desviaciones `[PoC]` |
| II. Versiones fijadas | PASS (con pendientes de pin) | WCS 14.1.2.0.0, operador 4.2.9, K8s 1.29.x, Helm ≥3.10.2. Pin exacto de k3s y tag DB 26: R-02, R-03 (fijar en fase 1 de tareas, no `latest`) |
| III. IaC reproducible | PASS | Inputs/scripts en git; secretos por `create-*-credentials.sh`/`secrets/` ignorado |
| IV. Restricciones Oracle | PASS | Domain on PV, cluster configurado, Linux, Traefik+NodePort |
| V. Verificación por fases | PASS | 6 checks en `contracts/phase-checks.md` |

Post-diseño: sin violaciones. Complexity Tracking vacío.

## Project Structure

### Documentation (this feature)

```text
specs/001-owcs-14c-k8s-local/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/
│   ├── phase-checks.md
│   └── scripts-cli.md
├── checklists/requirements.md
└── tasks.md             # /speckit-tasks
```

### Source Code (repository root)

```text
config/
├── versions.env                 # versiones fijadas (única fuente)
├── rancher-desktop.md           # ajustes RD: K8s, CPU/RAM WSL2, proxy
├── db/                          # manifiestos Oracle DB 26 Free (ns, PVC, StatefulSet, Service)
├── wcsites/
│   ├── create-domain-inputs.yaml
│   ├── create-wcsites-pv-pvc-inputs.yaml
│   └── ingress-values.yaml
└── secrets.example/             # plantillas sin valores reales
secrets/                         # ignorado por git (.gitignore)
scripts/
├── 00-prereqs.ps1
├── 10-cluster.ps1
├── 20-operator.ps1
├── 30-database.ps1
├── 40-domain.ps1
├── 50-ingress.ps1
├── 60-sites-config.md           # pasos manuales guiados + check
├── verify/                      # check-<fase>.ps1
└── clean.ps1                    # -Level Partial|Total
docs/
└── procedimiento.md             # español, con citas oficiales y marcas [PoC]
```

**Structure Decision**: repo de IaC plano en raíz de `owcs-local`; un script por fase con su check homólogo; `fmw-kubernetes` se clona fuera del repo (no vendorizado) en ruta indicada por `WORKDIR`, solo se versionan los inputs propios.

## Complexity Tracking

Sin violaciones.
