# Quickstart: validar la instalación end-to-end

Guía de validación; detalle en [contracts/](contracts/) y [data-model.md](data-model.md). Comandos de implementación definitivos en [`docs/procedimiento.md`](../../docs/procedimiento.md).

Estado a 2026-12-01: escenarios 1, 2 y 3 ejecutados (checks 1–5 en PASS); escenario 4 solo en parte (reinicio de pod y persistencia sí; limpieza total + reinstalación completa pendiente de T043) y la configuración de Sites (T036/T037) requiere pasos manuales.

## Prerrequisitos

- Windows 11, 32 GB RAM, WSL2 con ≥16–20 GB asignados (`.wslconfig`).
- Rancher Desktop con K8s 1.29.x (≥1.29.1) y proxy configurado si aplica.
- Helm ≥3.10.2, kubectl, git.
- Cuenta Oracle con licencia aceptada y login en `container-registry.oracle.com`.
- Secretos creados en `secrets/` (plantillas en `config/secrets.example/`).

## Escenario 1 — Plataforma base (US1)

```powershell
./scripts/00-prereqs.ps1
./scripts/10-cluster.ps1
./scripts/20-operator.ps1
./scripts/30-database.ps1
```
Esperado: checks `cluster`, `operator`, `database` en PASS. Si RCU de validación falla → registrar error, `[PoC]`, activar fallback previa enmienda.

## Escenario 2 — Dominio (US2)

```powershell
./scripts/40-domain.ps1
```
Esperado: Admin + managed `1/1 Running`; check `domain` PASS. Reiniciar un pod → vuelve Ready con datos.

## Escenario 3 — Acceso y Sites (US3)

```powershell
./scripts/50-ingress.ps1 -Port 80 -UseK3sTraefik
```
Esperado: `http://localhost:80/console` y `/sites/sitesconfigsetup` responden (`/console` responde 307 hacia `/console/welcome`). Se reutiliza el Traefik de k3s (T035); sin `-UseK3sTraefik` el script se detiene para no duplicar Traefik/CRDs.

Sites (T036/T037, manual): seguir `scripts/60-sites-config.md` (`sitesconfigsetup`, reinicio del managed, `cookieserver.validnames`, login admin y contenido de prueba) y validar con `./scripts/verify/check-sites-config.ps1 -Port 80`. Objetivo SC-004: <10 min.

## Escenario 4 — Reinicio y reconstrucción (US4)

1. Reiniciar equipo/WSL2 → `scripts/verify/check-*.ps1` 1–5 PASS (SC-003).
2. `./scripts/clean.ps1 -Level Partial` → dominio y pods eliminados; BD y volúmenes conservados.
3. `./scripts/clean.ps1 -Level Total` → sin recursos residuales.
4. Repetir escenarios 1–3 desde cero → mismo resultado (SC-005); tiempo ≤4 h sin descargas (SC-001).

## Verificación final

- 6 checks PASS (SC-002).
- `git ls-files secrets/` vacío (SC-006); desviaciones marcadas `[PoC]` (SC-007).
