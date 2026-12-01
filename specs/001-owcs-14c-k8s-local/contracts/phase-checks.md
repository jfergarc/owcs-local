# Contrato: checks por fase

Cada `scripts/verify/check-<fase>.ps1` sale con código 0 = PASS, ≠0 = FAIL, y escribe una línea `PASS|FAIL <fase>: <detalle>`. Cada script de despliegue invoca su check al final y no continúa si falla (FR-012).

| # | Fase | Check observable | PASS cuando |
|---|------|------------------|-------------|
| 1 | cluster | `kubectl get nodes`; `kubectl version` | Nodo `Ready`; server version ∈ 1.25–1.29 y = `K3S_VERSION`; `helm version` ≥ 3.10.2 |
| 2 | operator | `kubectl -n operator-ns get deploy,pods`; `helm list -n operator-ns` | Release chart 4.2.9; pod `Running/Ready`; imagen tag 4.2.9; ns `wcsites-ns` con label `weblogic-operator=enabled` |
| 3 | database | pod DB Ready; conexión SQL (`sqlplus`/`sql`) al servicio; validación RCU previa | Conexión OK; imagen con tag fijado; PVC `Bound`; RCU de validación crea (y borra) esquemas sin error — si falla: FAIL con error registrado y referencia al fallback (FR-005) |
| 4 | domain | `kubectl -n wcsites-ns get domain,cluster,pods` | Admin + 1 managed `Running` y `1/1 Ready`; `Domain` con condición `Available`; esquemas con prefijo presentes en BD |
| 5 | ingress | `curl -s -o NUL -w "%{http_code}" http://localhost:<puerto>/console` y `/sites/sitesconfigsetup` | Respuesta HTTP de la aplicación (200/302; no 404 de Traefik ni conexión rechazada) |
| 6 | sites-config | `sitesconfigsetup` completado, login admin, contenido de prueba | Manual guiado: confirmación + `curl` a `/sites/` OK tras reinicio de managed; contenido de prueba visible |

## Check transversal tras reinicio (SC-003)

Tras reiniciar equipo/WSL2: checks 1–5 vuelven a PASS sin reinstalar; 100% pods dominio Ready.

## Check de higiene (SC-006/SC-007)

- `git ls-files secrets/` vacío; búsqueda de patrones de contraseña en tracked files = 0.
- Todo fichero de config con desviación contiene `[PoC]`.
