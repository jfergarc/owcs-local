# Research: WebLogic Remote Console sobre el dominio local

Fuente base: repositorio oficial `oracle/weblogic-remote-console` (release `v3.0.7`) y doc oficial de WebLogic Server 14.1.2 (interfaz REST de administración). Lo no respaldado por doc Oracle o por medida en este entorno = `[PoC]`.

## R-01 Por qué hace falta
- **Decision**: WLS 14.1.2 no incluye la consola clásica; `/console` ya solo redirige a una página informativa. La administración gráfica soportada es **WebLogic Remote Console** en su variante de **escritorio** (`WebLogic-Remote-Console-3.0.7-win.exe`), que se conecta al dominio por la **interfaz REST de administración**.
- **Rationale**: spec Contexto + clarificación 2026-12-03; la variante *hosted* (WAR desplegado en el AdminServer) queda fuera de alcance por decisión explícita.
- **Alternatives**: consola clásica (no existe en esta versión), *hosted* (descartada), `wlst`/scripts oficiales (ya cubiertos por 001, no dan administración gráfica).

## R-02 Ruta de administración remota y código sin credenciales
- **Decision**: publicar **solo** las rutas `/management` al servicio del AdminServer (`wcsitesinfra-adminserver:7001`), **sin reescritura de path** (el contexto `/management` del ingress es el mismo que el del servidor). La consola se apunta a `http://localhost:<puerto>` y añade `/management/weblogic/latest/...`.
- **Decision (check)**: sondeo anónimo a `/management/weblogic/latest/domainRuntime` → **PASS solo si 401**; 404 (sin ruta), 000 (sin conexión) y 5xx (dominio detenido o admin sin endpoints) → FAIL; cualquier otro código → FAIL (`respuesta inesperada`).
- **Rationale**: FR-007 (una ruta protegida que responde 401 sin credenciales demuestra que el ingress llega al AdminServer y que la autenticación está activa, sin manejar secretos). La API REST de administración exige autenticación HTTP; sin credenciales no devuelve datos.
- **Medida empírica (cierre en implementación)**: confirmar con `curl -i` el **código exacto** y que `/management` no requiere *rewrite*. Si el código observado no fuera 401 (p. ej. 403 o redirección a login), el check MUST ajustarse al código observado, documentando el porqué y sin relajar el criterio (respuesta de autenticación exigida, no 404/000/5xx) — cierre `TODO(RC401)`.
- **Alternatives**: sondeo autenticado (rechazado: manejaría credenciales en el check, FR-006/SC-005); publicar `/management/*` con `Rewrite`/`PathPrefix` extra (innecesario, más superficie); exponer también `/console` (ya expuesto por el chart).

## R-03 Filtro de origen: qué dirección ve Traefik
- **Decision**: `Middleware` propio de tipo **`IPAllowList`** (`traefik.io/v1alpha1`, Traefik 2.11) referenciado **solo** por el Ingress nuevo (annotation `traefik.ingress.kubernetes.io/router.middlewares: 'wcsites-ns-remote-console-allow-local@kubernetescrd,wcsites-ns-custom-header@kubernetescrd'`, encadenado con el `custom-header` que ya crea el chart). Lista de orígenes: **`127.0.0.1/32`** y, **solo si la medida lo exige** y `[PoC]` (clarificación 2026-12-03), la **única** dirección del enlace host↔WSL2 de este mismo equipo.
- **Rationale**: FR-004 exige rechazar cualquier origen distinto de `127.0.0.1` en el punto de entrada, no confiar en el firewall del anfitrión. `IPAllowList` responde **403** a un origen no admitido, lo que da un criterio observable y distinguible de 404/401; aplicar el middleware solo al Ingress nuevo garantiza que `/console` y `/sites/*` no se ven afectados (FR-008, edge case «el filtro bloquea también al propio usuario»).
- **Medida empírica (cierre en implementación)**: en Rancher Desktop el puerto se publica en Windows mediante el reenvío de la distro, así que la dirección de origen que llega a Traefik puede ser el loopback de la VM o la del enlace host↔WSL2. Medida **no intrusiva**: leer `X-Forwarded-For` en la respuesta de la ruta pública ya existente (`curl -i http://localhost:<puerto>/console`), que Traefik rellena con la IP del cliente. Regla: `allowed = {127.0.0.1/32} ∪ {ip_observada/32}` (deduplicado), registrada en `docs/procedimiento.md`; si la lectura falla, se aplica solo `127.0.0.1/32` y se avisa. `55-remote-console.ps1 -ExtraSourceRange <cidr>` permite añadir/forzar un rango. Cierre `TODO(RCSRCIP)`. El origen de prueba del bloque 2 del check SHOULD ser distinto de **todas** las direcciones admitidas: si la IP observada del anfitrión coincide con la del nodo, medir desde otra interfaz y documentarlo (F4).
- **Alternatives**: firewall de Windows (rechazado por la clarificación: es del anfitrión, no del punto de entrada); `kubectl port-forward` (fuera de alcance); confiar en que el Service de Traefik no se publica (no demuestra el rechazo); `forwardedHeaders`/`ipStrategy` con `X-Forwarded-For` (más frágil: la cabecera es *spoofeable*; solo se contempla si la medida mostrara una IP intermedia y ningún valor estable — no es el caso esperado).

## R-04 Manifiesto propio en lugar de valores del chart
- **Decision**: `config/wcsites/remote-console.yaml` con dos objetos: `Middleware wcsitesinfra-remote-console-allow-local` e `Ingress wcsitesinfra-remote-console` (namespace `wcsites-ns`, regla sin `host` y `path: /management`, `pathType: ImplementationSpecific`), aplicado con `Get-RenderedYaml` + `kubectl apply -f -` (idempotente).
- **Rationale**: el chart `ingress-per-domain` **no expone** `/management` (verificado en el clon: `/console`, `/em`, `/wls-exporter`, `/weblogic`, `/sites`, `/cas`) y no acepta rutas extra por `values`; editarlo rompería la trazabilidad con `fmw-kubernetes` (constitución I/III). Dos Ingress en el mismo ns/host conviven en Traefik, cada uno con sus rutas.
- **Alternatives**: parchear el chart clonado (rechazado); un `IngressRoute` CRD (más idiomático en Traefik pero introduce un formato no usado por el resto del repo); `kubectl patch` sobre el Ingress del chart (no idempotente ni declarativo).

## R-05 Versión de la consola
- **Decision**: `REMOTE_CONSOLE_VERSION=3.0.7` y `REMOTE_CONSOLE_TAG=v3.0.7` en `config/versions.env` (única fuente, constitución II); instalador `WebLogic-Remote-Console-3.0.7-win.exe`. No se comprueban releases posteriores durante la implementación.
- **Rationale**: clarificación 2026-12-03; es la versión que declara soporte para WLS 14.1.2.
- **Alternatives**: `latest` (prohibido por constitución II); fijar solo el tag (menos útil para construir el nombre del instalador).

## R-06 Entrega del instalador y credenciales
- **Decision**: la descarga e instalación son **manuales y documentadas** (`docs/remote-console.md`): URL de release del repo oficial, nombre exacto del fichero, versión mínima, síntoma de versión insuficiente (no reconoce el dominio) y vía alternativa si el equipo está tras proxy o sin acceso a GitHub. Las credenciales que se teclean en la consola provienen de `secrets/weblogic-credentials` (ignorado por git) y **no se imprimen ni se incorporan** al repo; la consola guarda la conexión con sus propias credenciales, fuera del repo.
- **Rationale**: FR-005/FR-006 y edge cases de proxy/versión. Automatizar la instalación de software de escritorio en Windows excede el alcance y no es verificable por el check.
- **Alternatives**: descargar e instalar por script (descartado: proxy corporativo, instalador interactivo, SC-005); guardar la contraseña en un fichero de la conexión (descartado).

## R-07 Operaciones desde la consola y no persistencia
- **Decision**: `docs/remote-console.md` incluye dos listas explícitas: **válidas** (consulta/edición de configuración con confirmación, estado y métricas, logs, despliegue/despliegue inverso de aplicaciones dentro del PoC) y **no válidas** (ciclo de vida de servidores y cambios que el operador regenera: `serverStartPolicy`, réplicas, puertos, número de servidores → se hacen con `owcs.ps1`/`kubectl`), con el comportamiento observado al usar la vía no soportada (el operador revierte el cambio al reconciliar el `Domain`).
- **Rationale**: FR-009 + User Story 2; la doc oficial del operador establece que el ciclo de vida lo gobierna el CR `Domain`.
- **Medida empírica (cierre en implementación)**: realizar un cambio reversible (descripción de un servidor) y confirmar que persiste tras refrescar; probar una operación de ciclo de vida y registrar el efecto real (revertida por el operador) en `docs/procedimiento.md` (FR-013). Cierre `TODO(RCOPS)`.

## Resumen de decisiones a cerrar en implementación (no inventar)

| Id | Qué | Cómo se cierra |
|----|-----|----------------|
| `TODO(RC401)` | Código HTTP exacto de `/management/...` sin credenciales | `curl -i` en la fase; si ≠401, ajustar el check al código observado documentándolo (R-02) |
| `TODO(RCSRCIP)` | Dirección de origen que ve Traefik desde el Windows anfitrión | `X-Forwarded-For` de la ruta pública; fijar la lista del `IPAllowList` y registrarla (R-03) |
| `TODO(RCOPS)` | Efecto real de una operación de ciclo de vida desde la consola | Prueba manual + registro en `docs/procedimiento.md` (R-07) |
| `TODO(RCPORT)` | Puerto del punto de entrada usado en la fase | El mismo que `50-ingress.ps1 -Port` (001 R-07: 80 con el Traefik de k3s) |

## Cierres en implementación (2026-12-03)

Valores medidos en este equipo; sustituyen a las hipótesis de R-02/R-03 donde difieren.

| Id | Valor medido | Corrección frente al diseño |
|----|--------------|-----------------------------|
| `TODO(RC401)` | Anónimo `GET /management/weblogic/latest/domainRuntime` = **401**, `Www-Authenticate: Basic realm="weblogic"`, sin `Rewrite` | Ninguna |
| `TODO(RCSRCIP)` | Origen que ve Traefik para `localhost:80` = **10.42.0.52**, IP del pod `svclb-traefik` (klipper hostPort, SNAT). Origen no admitido de prueba: IPv4 LAN del anfitrión (403) | `X-Forwarded-For` no aparece en la respuesta: medida hecha con `IPAllowList` temporal. `127.0.0.1/32` no es el origen real: `55` admite las IP de los pods svclb-traefik (recalculadas en cada ejecución) |
| `TODO(RCOPS)` | Pendiente de prueba manual con la consola (T058) | — |
| `TODO(RCPORT)` | **80** (hostPort del Traefik de k3s) | Ninguna |

Otros hallazgos: `kubectl get middleware` resuelve a `traefik.containo.us` (vacío); el middleware `custom-header` del chart es `traefik.io/v1alpha1` (referencia `wcsites-ns-custom-header@kubernetescrd`). Con el dominio parado Traefik responde 404 a `/management`, `/console` y `/sites/*` (no 502/503/504).
