# Contrato: interfaz de scripts

Todos en `scripts/`, PowerShell 5.1 desde la raíz del repo. Leen versiones de `config/versions.env` y secretos de `secrets/` (ignorado). Salida: 0 = OK, ≠0 = fallo (con mensaje en español). Idempotentes cuando sea posible.

| Script | Parámetros | Efecto | Precondición | Check |
|--------|------------|--------|--------------|-------|
| `00-prereqs.ps1` | `-Proxy` (opcional) | Valida herramientas, RAM/WSL2, proxy, login a registro Oracle; clona `fmw-kubernetes` en `$env:WORKDIR` | Windows + Rancher Desktop instalado | — |
| `10-cluster.ps1` | — | Verifica/documenta K8s fijado en RD | 00 OK | cluster |
| `20-operator.ps1` | — | Namespaces, SA, Helm operador 4.2.9 | cluster PASS | operator |
| `30-database.ps1` | `-SkipRcuValidation` | Aplica `config/db/`, espera Ready, valida RCU | operator PASS; secretos creados | database |
| `40-domain.ps1` | — | Secretos K8s vía scripts oficiales, PV/PVC, `create-domain.sh`, `kubectl apply domain.yaml`, `wcs-services.yaml` | database PASS | domain |
| `50-ingress.ps1` | `-Port <n>` | Traefik + `ingress-per-domain` | domain PASS | ingress |
| `60-sites-config.md` | — | Guía manual sitesconfigsetup | ingress PASS | sites-config |
| `owcs.ps1` | `-Action start\|stop\|status` (obligatorio), `-Replicas 1\|2` (por defecto 1; `start` siempre fija el cluster a ese valor), `-WithDb`, `-TimeoutMinutes` | Arranque/parada rápidos vía `serverStartPolicy` del Domain; no borra datos. `-WithDb` (stop) para también la BD | domain PASS | `check-domain.ps1` |
| `clean.ps1` | `-Level Partial\|Total` (obligatorio), `-Force` | Partial: elimina dominio/pods/ingress, conserva BD y volúmenes. Total: elimina todo incl. volúmenes y datos | — | verifica estado residual |

Reglas:
- `clean.ps1 -Level Total` exige confirmación explícita (o `-Force`) por ser destructivo.
- Ningún script imprime ni escribe contraseñas en logs.
- Cada script informa la cita de doc oficial y marca `[PoC]` en las desviaciones aplicadas.
