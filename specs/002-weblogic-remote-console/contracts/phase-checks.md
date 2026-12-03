# Contrato: check de la fase remote-console

`scripts/verify/check-remote-console.ps1 -Port <n> [-SkipOriginFilter]` → exit 0 = PASS, ≠0 = FAIL, y **una** línea `PASS|FAIL remote-console: <detalle>`. No usa credenciales y su detalle no contiene secretos (FR-006/SC-005). El detalle MUST incluir el punto de entrada comprobado y el código HTTP obtenido.

## Bloque 1 — Ruta de administración viva (FR-007)

Sonda: `curl.exe -s -o NUL -w '%{http_code}' --max-time 30 http://localhost:<Port>/management/weblogic/latest/domainRuntime`

| Código | Significado | Resultado |
|--------|-------------|-----------|
| 401 | Ruta viva, exige autenticación | PASS |
| 404 | Ingress/Traefik sin ruta (no publicado) | FAIL |
| 000 | Conexión rechazada (Traefik/Rancher Desktop caídos) | FAIL |
| 502/503/504 | Admin sin endpoints: **dominio detenido** o no preparado | FAIL, con el detalle «dominio detenido o admin no disponible» |
| 403 | Denegado por el filtro de origen en la ruta con origen local → el filtro bloquea al propio usuario | FAIL, con el detalle «el filtro de origen rechaza al usuario local» |
| 2xx/3xx, otros | La ruta responde sin exigir autenticación, o inesperado | FAIL («respuesta inesperada») |

Cierre `TODO(RC401)`: si la medida en la fase muestra un código estable distinto (p. ej. 403 o 302 al login) para una petición **anónima** desde `localhost`, el check se ajusta a ese código documentándolo en `docs/procedimiento.md`; nunca se relaja a aceptar 404/000/5xx.

## Bloque 2 — Filtro de origen (FR-004, SC-003 esc. 4)

Sonda: desde la distro WSL2, al **IP del nodo** (origen no loopback), mismo path:
`wsl bash -lc "curl -s -o /dev/null -w '%{http_code}' --max-time 30 http://<ip-del-nodo>:<Port>/management/weblogic/latest/domainRuntime"`
(`<ip-del-nodo>` = `kubectl get node -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}'`)

Origen de prueba: MUST ser distinto de **todas** las direcciones admitidas en el `IPAllowList`. Si la medida de R-03 (T051) mostró que el anfitrión aparece con la IP del nodo, medir desde otra interfaz (p. ej. la IP de la LAN de Windows hacia el nodo) y documentarlo. Si no hay ningún origen no admitido alcanzable, el bloque da FAIL «no comprobable» (nunca PASS).

| Código | Significado | Resultado |
|--------|-------------|-----------|
| 403 | Denegado por el `IPAllowList` | PASS |
| 401/2xx/3xx | El filtro **no surte efecto** (la ruta es administrable desde la red) | FAIL — «fallo de la fase», no limitación documentada (edge case de spec) |
| 404 | La ruta no llega a ese punto de entrada o el nodo no la sirve | FAIL (no comprobable) |
| 000 | No se pudo alcanzar el nodo desde la distro | FAIL con el detalle y propuesta de comprobación manual |

`-SkipOriginFilter` omite este bloque (solo diagnóstico), con aviso `[PoC]` y detalle que indique que la exposición no se comprobó.

## Bloque 3 — No regresión de rutas públicas (FR-008, SC-003)

`/console`, `/sites/sitesconfigsetup` y el **login de Sites** (`/sites/`, sin `ERR_TOO_MANY_REDIRECTS`) en `http://localhost:<Port>` MUST seguir devolviendo 2xx/3xx (mismo criterio que `check-ingress.ps1`, que se mantiene sin cambios). Si alguna cae a 404/4xx/5xx → FAIL con la ruta afectada.

## Cadena y reinicio

- `check-all.ps1 -Port <n>` ejecuta los checks 1-6 en orden; solo reporta `PASS all: checks 1-6 en PASS` si los seis pasan (SC-003).
- Dominio detenido (`owcs.ps1 -Action stop`): el bloque 1 MUST dar FAIL (502/503/504) en el 100 % de las ejecuciones; el bloque 3 MUST seguir en PASS (Traefik y el chart siguen vivos) — si el bloque 3 también falla, es un fallo del entorno, no del dominio detenido (FR-012).
- Tras reiniciar equipo/WSL2 y recuperar el dominio (`owcs.ps1 -Action start`), los checks 1-6 vuelven a PASS sin reaplicar nada (SC-006, 001 R-12).

## Higiene

`check-hygiene.ps1` (existente) sigue siendo el que verifica `git ls-files secrets/` vacío y cero patrones de contraseña en ficheros versionados; esta fase MUST NOT añadir excepciones (SC-005).
