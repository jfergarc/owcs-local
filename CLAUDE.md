# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Qué es

Procedimiento reproducible (PoC) para desplegar **Oracle WebCenter Sites 14.1.2 (14c) sobre Kubernetes local** (Rancher Desktop / k3s en WSL2, Windows 11) con WebLogic Kubernetes Operator y Oracle DB Free en un StatefulSet. Son scripts PowerShell 5.1 + YAML + docs; no hay build ni tests unitarios. Contenido en español; mantener español. Repo **público** `github.com/jfergarc/owcs-local` (rama `main`), árbol de trabajo `C:\owcs-local`: nada de secretos, rutas personales ni nombres de cliente puede entrar aquí. Spec Kit activo (`.specify/`, `specs/001-owcs-14c-k8s-local/`): ciclo `/speckit-specify` → `plan` → `tasks` → `implement`. `tasks.md` (T0xx) es la referencia de estado; los IDs T0xx se citan en comentarios y docs.

## Comandos

Todo desde la raíz del repo en PowerShell 5.1. Cada fase = script + check; salida `PASS|FAIL <fase>: <detalle>`, exit 0/1.

```powershell
scripts\00-prereqs.ps1 [-Proxy http://host:puerto]   # herramientas, WSL2, login registro, clona fmw-kubernetes en $WORKDIR
scripts\10-cluster.ps1
scripts\20-operator.ps1
scripts\30-database.ps1 [-SkipRcuValidation]
scripts\40-domain.ps1
scripts\50-ingress.ps1 -Port <n> [-UseK3sTraefik]
scripts\55-remote-console.ps1 -Port <n> [-ExtraSourceRange <ip>/32] [-SkipOriginFilter]   # ruta /management (feature 002)
scripts\owcs.ps1 -Action start|stop|status [-Replicas 1|2] [-WithDb] [-TimeoutMinutes n]  # dia a dia: arranca/para sin borrar nada; start fija 1 managed salvo -Replicas 2
scripts\clean.ps1 -Level Partial|Total [-Force]       # Total es destructivo (pide 'BORRAR TODO')

scripts\verify\check-<fase>.ps1                      # un check suelto (cluster|operator|database|domain|ingress|sites-config|clean|hygiene)
scripts\verify\check-all.ps1 [-Port n] [-Seed|-VerifySeed]  # checks 1-6 (6 = remote-console); -Seed/-VerifySeed prueban persistencia de BD tras reinicio
```

`60-sites-config.md` es guía manual (sitesconfigsetup), no script. Interfaz completa: `specs/001-owcs-14c-k8s-local/contracts/scripts-cli.md` y `phase-checks.md`.

## Arquitectura

- `config/versions.env` = **única fuente de versiones** (constitución II). Nunca `latest`; `Read-VersionsEnv` lo rechaza. Valores vacíos (`WORKDIR`, `TRAEFIK_CHART_VERSION`) se fijan en su tarea de cierre, no se inventan.
- `scripts/lib/common.ps1` = helpers compartidos (dot-source): `Read-VersionsEnv`, `Write-CheckResult`, `Invoke-Wsl`, `Invoke-Kubectl`, `Invoke-DbSql`, `Read-SecretFile`, `Test-ChildCheck`, `Write-PocNote`, `Get-RenderedYaml`... Reutilizar antes de añadir lógica nueva. `lib/rcu-validate.ps1` valida creación de esquemas RCU contra la BD.
- Los scripts oficiales de Oracle (`create-domain.sh`, `create-pv-pvc.sh`, `create-rcu-credentials.sh`) corren **dentro de WSL2** (distro `rancher-desktop`, Alpine/BusyBox) sobre el clon de `oracle/fmw-kubernetes` en `$WORKDIR` (ruta Linux, no `/mnt/c`). `00-prereqs.ps1` instala `bash` + `coreutils` y arregla DNS de forma idempotente. `config/wcsites/*.yaml` son los inputs de esos scripts; `config/db/` son manifiestos de la BD (namespace, PVC, servicio, StatefulSet con initContainer `fix-perms`).
- `40-domain.ps1` **inyecta el initContainer `server-config-update`** en el `Domain` (el `domain.yaml` generado no lo trae; su `sed` no surte efecto en la ref clonada): resuelve los marcadores de `cas.properties`/`customBeans.xml`/`wcs_properties_bootstrap.ini` y, tras el script oficial, fija el **CAS interno** (`oracle.wcsites.cas.hostnameLocal/portnumberLocal` → `wcsites.cas.internal.url`) al propio pod (`<pod>:7103`). Sin eso, la validación del ticket CAS (llamada servidor-a-servidor a `/cas/proxyValidate`) apunta a `localhost:80` dentro del pod y el login entra en bucle (`ERR_TOO_MANY_REDIRECTS`). El CAS **público** sigue en `localhost:80` (T049, ver `docs/procedimiento.md`).
- Acceso desde Windows: `http://localhost/…` (hostPort 80 del Traefik de k3s; el NodePort del Service no es alcanzable).
- **1 réplica managed por defecto y modo de trabajo habitual** (`initialManagedServerReplicas: 1`; `owcs.ps1 start` re-fija 1 aunque se hubiera escalado antes): con 2 la máquina del usuario colapsa, no proponer 2 por defecto. Pasar a 2 con `owcs.ps1 start -Replicas 2` (o `kubectl scale cluster wcsitesinfra-wcsites-cluster --replicas=2`) exige `config/wcsites/domain-server2-liveness-patch.yaml` — la liveness que genera el operador es más corta que el arranque de WCS y `wcsites-server2` se reinicia en bucle (exit 137); `40-domain.ps1` (paso 6c) la aplica solo a ese servidor. Con 2 managed los `requests` del nodo rondan el 90 % y el CAS interno apunta al propio pod, así que un ticket emitido por un servidor y validado por el otro puede reabrir el bucle `ERR_TOO_MANY_REDIRECTS` (**sin validar**; `60-sites-config.md` asume N=1). Ver `docs/procedimiento.md`.
- **Liveness con N=1 (observado 2026-12-11, sin corregir)**: con CPU al límite (Admin y server1 ~2000m cada uno, nodo ~54 %) `adminserver` y `wcsites-server1` también caen por la liveness del operador (`livenessProbe.sh: WebLogic Server instance process not found`, exit 255) y acumularon ~9 reinicios antes de quedarse `1/1` solos. El parche de liveness de 6c solo cubre `server2`; si se repite, ampliar `domain-server2-liveness-patch.yaml` a los tres servidores (el merge patch sustituye la lista `managedServers` entera; el Admin va en `spec.adminServer.serverPod`). Durante el arranque la API de k3s puede cortar conexiones (`wsarecv ... forcibly closed`): esperar y reintentar, no es fallo de los scripts.
- **Administración de WebLogic**: WLS 14.1.2 no trae consola web clásica (`/console` → 307 a `/console/welcome/`, página informativa). Se gestiona con **WebLogic Remote Console 3.0.7** de escritorio contra `http://localhost:80` (ruta `/management`, Ingress `wcsitesinfra-remote-console` → `adminserver:7001`), credenciales de `secrets/weblogic-credentials`. Ciclo de vida y réplicas, con `owcs.ps1` (el operador revierte lo que se haga desde la consola). Ver `docs/remote-console.md`.
- **El filtro de origen de `/management` caduca al reiniciar**: el Middleware `wcsitesinfra-remote-console-allow-local` admite la IP del pod `svclb-traefik` (origen real tras el SNAT de klipper), y esa IP cambia cuando el pod se recrea (visto 10.42.0.52 → 10.42.0.100). Síntoma: `check-remote-console.ps1` en FAIL con **403 también desde localhost**. Solución: volver a ejecutar `scripts\55-remote-console.ps1 -Port 80` (idempotente; recalcula la IP). Tras reiniciar Rancher Desktop/WSL2: `owcs.ps1 start` y luego `55-remote-console.ps1 -Port 80`.
- Namespaces: `operator-ns`, `wcsites-ns`, `db-ns`; `DOMAIN_UID=wcsitesinfra`.
- Gitignored/generado: `secrets/` (plantillas en `config/secrets.example/`), `config/*.local` (p. ej. `workdir.local`), `out/`, `domain.yaml`, `*.log`. Nunca commitear secretos ni imprimir contraseñas.
- `docs/procedimiento.md` = procedimiento + registro de compatibilidad/hallazgos por fase; actualizarlo al cerrar cada tarea.

## Convenciones del proyecto

- Constitución (`.specify/memory/constitution.md`, v1.0.2): doc oficial Oracle como fuente (citar sección); toda desviación (k3s, PV local, dimensionado reducido, DB Free) marcada `[PoC]` con justificación; parámetros desconocidos = clarificación, no inventar valores; verificación por fases antes de avanzar; cambios de versión requieren enmienda.
- DB fijada en **23ai Free 23.6.0.0** (fallback FR-005): 26ai Free (23.26.4.0) fue rechazada por el RCU de la imagen WCS 14.1.2. Referencias antiguas a "DB 26" son obsoletas.
- Scripts idempotentes cuando sea posible; mensajes en español; cada script informa cita de doc oficial y `[PoC]`.
- `Get-RenderedYaml -Path -Tokens` sustituye `__CLAVE__` por `Tokens['CLAVE']` (clave **sin** los guiones bajos; p. ej. `IMAGE`, no `__IMAGE__`); quien renderiza debe fallar si queda algún `__TOKEN__`, no aplicar un parche a medias.
- Git: commit y push al cerrar cada hito (T0xx), sin preguntar. Rama principal `main`.
- Entorno WSL2: bash/DNS de la distro `rancher-desktop` pueden perderse al reiniciar WSL/Rancher Desktop; reejecutar `00-prereqs.ps1`.
