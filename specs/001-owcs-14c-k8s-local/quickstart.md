# Quickstart: validar la instalación end-to-end

Guía de validación; detalle en [contracts/](contracts/) y [data-model.md](data-model.md). Comandos de implementación definitivos viven en `docs/procedimiento.md` (se crea en `/speckit-implement`).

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
./scripts/50-ingress.ps1 -Port <puerto>
```
Esperado: `http://localhost:<puerto>/console` y `/sites/sitesconfigsetup` responden. Seguir `scripts/60-sites-config.md`; login admin y contenido de prueba en <10 min (SC-004).

## Escenario 4 — Reinicio y reconstrucción (US4)

1. Reiniciar equipo/WSL2 → `scripts/verify/check-*.ps1` 1–5 PASS (SC-003).
2. `./scripts/clean.ps1 -Level Partial` → dominio y pods eliminados; BD y volúmenes conservados.
3. `./scripts/clean.ps1 -Level Total` → sin recursos residuales.
4. Repetir escenarios 1–3 desde cero → mismo resultado (SC-005); tiempo ≤4 h sin descargas (SC-001).

## Verificación final

- 6 checks PASS (SC-002).
- `git ls-files secrets/` vacío (SC-006); desviaciones marcadas `[PoC]` (SC-007).
