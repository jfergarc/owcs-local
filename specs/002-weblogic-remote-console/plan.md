# Implementation Plan: WebLogic Remote Console sobre el dominio local

**Branch**: `002-weblogic-remote-console` | **Date**: 2026-12-03 | **Spec**: [spec.md](spec.md)

**Input**: `specs/002-weblogic-remote-console/spec.md`

## Summary

Publicar la **API REST de administración** del AdminServer de `wcsitesinfra` en el punto de entrada ya existente (`http://localhost:<puerto>`, Traefik de k3s reutilizado, R-07 de 001) bajo las rutas `/management`, con **filtro de origen** que solo admita loopback (y, `[PoC]`, la dirección del enlace host↔WSL2 si la medida de R-03 lo exige; nunca un rango de red), para que la **WebLogic Remote Console 3.0.7 de escritorio** (WLS 14.1.2 ya no trae consola clásica) pueda administrar el dominio. Se hace con un **manifiesto propio** (`Middleware IPAllowList` + `Ingress`) aplicado a `wcsites-ns`, **sin tocar el chart `ingress-per-domain` clonado** (no expone `/management`). Entregable: manifiesto versionado + `scripts/55-remote-console.ps1` + `scripts/verify/check-remote-console.ps1` (sondeo sin credenciales, PASS=401; filtro de origen; no regresión) + `docs/remote-console.md` (instalación/primera conexión/límites) + versión fijada en `config/versions.env`. Marcas `[PoC]`: HTTP sin cifrar y filtro de origen en el punto de entrada.

## Technical Context

**Language/Version**: PowerShell 5.1 (scripts) + YAML (manifiesto); sin código de aplicación nuevo. `curl.exe` para los checks.

**Primary Dependencies**: Traefik de k3s 2.11.x con CRD `traefik.io/v1alpha1` (middleware `IPAllowList`) `[PoC]`, chart `ingress-per-domain` ya instalado (001 R-07), WLS 14.1.2 RESTful Management Interface (`/management/weblogic/latest/...`) en el AdminServer, WebLogic Remote Console **3.0.7** (escritorio, Windows).

**Storage**: N/A (sin datos nuevos; `REMOTE_CONSOLE_VERSION`/`REMOTE_CONSOLE_TAG` se añaden a `config/versions.env`).

**Testing**: check de fase `scripts/verify/check-remote-console.ps1` (`curl` sin credenciales + comprobación del filtro de origen + no regresión de rutas públicas). Sin tests unitarios.

**Target Platform**: Windows 11 + WSL2 + Rancher Desktop (single-node); consola de escritorio en el equipo Windows.

**Project Type**: Infraestructura como código / procedimiento documentado (sin app propia).

**Performance Goals**: N/A. SC-001: de cero a dominio visible en la consola en <10 min siguiendo `docs/remote-console.md`.

**Constraints**: solo loopback (y, si la medida lo exige, la dirección del enlace host↔WSL2, nunca la red) `[PoC]`; HTTP sin cifrar `[PoC]`; cero secretos/contraseñas en repo y en salida de scripts; no modificar el clon de `fmw-kubernetes`; idempotencia (`kubectl apply`); no degradar `/console`, `/sites/sitesconfigsetup` ni el login de Sites.

**Scale/Scope**: 1 usuario, 1 nodo, 1 dominio, 1 ruta nueva (`/management`) y 1 middleware.

Ninguna incógnita bloqueante: las clarificaciones del 2026-12-03 fijan variante (escritorio), vía (REST/HTTP por el ingress), filtro (origen en el punto de entrada), semántica del check (401) y versión (`3.0.7`). Quedan dos **medidas empíricas** que se cierran en implementación con diseño ya definido: la dirección de origen que ve Traefik (R-03) y el código exacto sin credenciales (R-02). Ver [research.md](research.md).

## Constitution Check

*GATE previo a Phase 0 y re-evaluado tras Phase 1.*

| Principio | Estado | Evidencia |
|-----------|--------|-----------|
| I. Doc oficial como fuente | PASS | Citas en research.md: repo oficial de la consola (release `v3.0.7`), guía oficial de administración remota de WLS 14.1.2 (interfaz REST `/management`), doc de Traefik (`IPAllowList`) y patrón de ingress de `fmw-kubernetes` (001 R-07). Desviaciones `[PoC]`: HTTP sin cifrar y filtro de origen aplicado en el punto de entrada, no en el dominio |
| II. Versiones fijadas | PASS (con pin pendiente de escribir) | `REMOTE_CONSOLE_VERSION=3.0.7` + `REMOTE_CONSOLE_TAG=v3.0.7` en `config/versions.env` como primera tarea de implementación (nada de `latest`); Traefik de k3s ya fijado (2.11.20, 001 R-07) |
| III. IaC reproducible | PASS | Manifiesto y script versionados; la ruta se recrea con un comando documentado; credenciales solo desde `secrets/` (ignorado), ninguna en el manifiesto ni en la salida |
| IV. Restricciones Oracle | PASS | Se publica la interfaz REST **soportada** del AdminServer (JMX/T3 descartado), ingress Traefik como en la doc; no se cambia el dominio ni el modelo Domain-on-PV |
| V. Verificación por fases | PASS | Fase nueva 6 (`check-remote-console.ps1`) con check observable (401), comprobación del filtro de origen, no regresión de rutas públicas e integración en `check-all.ps1` |

Post-diseño (tras Phase 1): sin violaciones. Complexity Tracking vacío.

## Project Structure

### Documentation (this feature)

```text
specs/002-weblogic-remote-console/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/
│   ├── scripts-cli.md
│   ├── phase-checks.md
│   └── manifests.md
├── checklists/requirements.md
└── tasks.md             # /speckit-tasks (no lo crea /speckit-plan)
```

### Source Code (repository root)

```text
config/
├── versions.env                 # + REMOTE_CONSOLE_VERSION, REMOTE_CONSOLE_TAG
└── wcsites/
    └── remote-console.yaml      # [nuevo] Middleware IPAllowList + Ingress /management (tokens __TOKEN__)
scripts/
├── 50-ingress.ps1               # sin cambios (precondición de 55)
├── 55-remote-console.ps1        # [nuevo] renderiza y aplica el manifiesto; llama al check
├── clean.ps1                    # + borrar Ingress/Middleware propios (nivel Partial y Total)
├── lib/common.ps1               # reutilizado (Get-RenderedYaml, Invoke-Kubectl, Invoke-Wsl, Write-CheckResult…)
└── verify/
    ├── check-remote-console.ps1 # [nuevo]
    └── check-all.ps1            # + check 6 (y actualizar el texto 'checks 1-6')
docs/
├── remote-console.md            # [nuevo] guía: descarga (3.0.7), instalación, primera conexión, límites, operaciones válidas/no válidas
└── procedimiento.md             # + registro de compatibilidad/hallazgos de la fase (FR-013)
README.md, CLAUDE.md             # + comando y fase nuevos
```

**Structure Decision**: se mantiene el repo de IaC plano de 001: un script por fase con su check homólogo en `scripts/verify/`; la ruta nueva entra como manifiesto propio en `config/wcsites/` (los manifiestos ya viven ahí) y **no** como valores del chart clonado, que no admite rutas adicionales. La consola de escritorio no se automatiza (software de usuario en Windows): se documenta, y la fase verifica el lado servidor (ruta viva exigiendo autenticación).

## Complexity Tracking

Sin violaciones.
