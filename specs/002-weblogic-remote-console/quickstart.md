# Quickstart: WebLogic Remote Console sobre el dominio local

Guía de validación de la feature 002. Complementa [plan.md](plan.md), [contracts/phase-checks.md](contracts/phase-checks.md) y la guía de usuario `docs/remote-console.md` (creada en implementación).

## Prerrequisitos

- Entorno de 001 desplegado y en ejecución hasta la fase 5: `scripts\verify\check-all.ps1 -Port <n>` con checks 1-5 en PASS (dominio `wcsitesinfra` con `adminserver` + servidor gestionado `Running/Ready`).
- Punto de entrada publicado: `50-ingress.ps1 -Port <n>` ya ejecutado (Traefik de k3s reutilizado, acceso en `http://localhost:<n>`).
- `config/versions.env` con `REMOTE_CONSOLE_VERSION=3.0.7` y `REMOTE_CONSOLE_TAG=v3.0.7`.
- Credenciales del administrador en `secrets\weblogic-credentials` (ignorado por git).
- Equipo Windows con permiso para instalar software; acceso al release oficial del repo `oracle/weblogic-remote-console` (o vía alternativa si hay proxy, ver `docs/remote-console.md`).

## 1. Publicar la ruta de administración

```powershell
scripts\55-remote-console.ps1 -Port <n>
```

Esperado: mensajes en español con la marca `[PoC]` del filtro de origen aplicado, la lista de orígenes admitidos y la dirección observada (fruto de la medida de R-03), y como última línea `PASS remote-console: …401…`.

Comprueba la publicación y la idempotencia:

```powershell
kubectl -n wcsites-ns get ingress,middleware
scripts\55-remote-console.ps1 -Port <n>   # segunda ejecución: mismo PASS, sin duplicados
```

## 2. Verificar sin credenciales (automatizable)

```powershell
scripts\verify\check-remote-console.ps1 -Port <n>     # PASS esperado, exit 0
scripts\verify\check-all.ps1 -Port <n>                # PASS all: checks 1-6 en PASS
```

Comprobaciones manuales equivalentes (por si el check falla y hay que diagnosticar):

```powershell
# Ruta viva exigiendo autenticación (401)
curl.exe -s -o NUL -w "%{http_code}\n" http://localhost:<n>/management/weblogic/latest/domainRuntime

# Filtro de origen: desde un origen no loopback debe denegar (403)
$ip = (kubectl get node -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}')
wsl.exe bash -lc "curl -s -o /dev/null -w '%{http_code}\n' http://$ip:<n>/management/weblogic/latest/domainRuntime"

# No regresión de rutas públicas (2xx/3xx)
curl.exe -s -o NUL -w "%{http_code}\n" http://localhost:<n>/console
curl.exe -s -o NUL -w "%{http_code}\n" http://localhost:<n>/sites/sitesconfigsetup
curl.exe -s -o NUL -w "%{http_code}\n" -L http://localhost:<n>/sites/   # login de Sites, sin bucle
```

## 3. Instalar y conectar la consola (manual)

Pasos completos en `docs/remote-console.md`. Resumen:

1. Descargar `WebLogic-Remote-Console-3.0.7-win.exe` del release `v3.0.7` del repo oficial e instalarlo.
2. Crear una conexión nueva: **host** `localhost`, **puerto** `<n>`, sin SSL (HTTP `[PoC]`).
3. Autenticarse con el usuario y la contraseña de `secrets\weblogic-credentials`.

Esperado (P1/SC-001): el árbol del dominio muestra `adminserver` y el servidor gestionado en estado `RUNNING`; la configuración y las métricas son las reales de `wcsitesinfra`. Tiempo objetivo: <10 min desde cero siguiendo solo la documentación.

## 4. Escenarios de validación

| # | Escenario | Cómo | Esperado | Criterio |
|---|-----------|------|----------|----------|
| 1 | Publicación idempotente | `55-remote-console.ps1 -Port <n>` dos veces | PASS + dos objetos, sin duplicados | FR-011 |
| 2 | Check aislado | `check-remote-console.ps1 -Port <n>` | `PASS remote-console: …401…` | SC-002 |
| 3 | Cadena completa | `check-all.ps1 -Port <n>` | `PASS all: checks 1-6 en PASS` | SC-003 |
| 4 | Filtro de origen | curl a la IP del nodo (paso 2) | 403 (y 401 desde `localhost`) | FR-004 |
| 5 | Origen público intacto | curl a `/console`, `/sites/sitesconfigsetup` y `/sites/` (login) | 2xx/3xx, sin bucle de redirecciones | FR-008 |
| 6 | Dominio detenido | `owcs.ps1 -Action stop`; `check-remote-console.ps1 -Port <n>` | FAIL con detalle (502/503/504 → dominio detenido); `/console` y `/sites/*` siguen en 2xx/3xx | FR-012/SC-002 |
| 7 | Cambio reversible desde la consola | Editar la descripción de un servidor y confirmar; refrescar | El cambio persiste tras refrescar | User Story 2 |
| 8 | Operación no soportada | Intentar cambiar `serverStartPolicy`/réplicas desde la consola | El operador revierte al reconciliar; queda documentado en `docs/remote-console.md` y en el registro de `docs/procedimiento.md` | FR-009/FR-013 |
| 9 | Reconexión tras reinicio | Reiniciar Rancher Desktop/WSL2; `owcs.ps1 -Action start`; abrir la consola | La conexión guardada reconecta sin reconfigurar; `check-all -Port <n>` en PASS | SC-006 |
| 10 | Higiene | `check-hygiene.ps1` | `git ls-files secrets/` vacío; cero patrones de contraseña | SC-005 |
| 11 | Limpieza | `clean.ps1 -Level Partial` | El Ingress y el Middleware propios desaparecen; `check-remote-console.ps1` en FAIL por 404 | FR-011 |

## 5. Errores frecuentes

| Síntoma | Causa probable | Acción |
|---------|----------------|--------|
| `404` en `/management/...` | Manifiesto no aplicado, o chart del ingress desinstalado | `55-remote-console.ps1 -Port <n>`; comprobar `kubectl -n wcsites-ns get ingress,middleware` |
| `403` desde `localhost` | El `IPAllowList` no admite la dirección que ve Traefik | Revisar la dirección medida (R-03) y relanzar con `-ExtraSourceRange <cidr>/32` |
| `502/503/504` | Dominio detenido o admin no listo | `owcs.ps1 -Action status`; `scripts\owcs.ps1 -Action start` |
| `401` desde la IP del nodo | El filtro de origen no surte efecto → **fallo de fase** | No documentarlo como limitación: revisar la annotation de middlewares y que el `Middleware` esté en `wcsites-ns` |
| La consola «no reconoce el dominio» o falla al leer configuración | Versión de consola anterior a 3.0.7 | Reinstalar la versión fijada |
| La consola no conecta y el path no existe | El usuario configura JMX/T3 (fuera de alcance) | Usar la vía REST por `http://localhost:<n>` |
| No se puede descargar el instalador | Proxy corporativo / sin acceso a GitHub | Vía alternativa documentada en `docs/remote-console.md` |
