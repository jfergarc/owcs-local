# Procedimiento: WebCenter Sites 14c sobre Kubernetes local con Oracle DB 23ai (fallback FR-005)

Fuente oficial: [WebCenter Sites on Kubernetes 14.1.2](https://docs.oracle.com/en/middleware/webcenter/sites/14.1.2/sites-kubernetes/index.html) y repo `oracle/fmw-kubernetes` (`OracleWebCenterSites/kubernetes`).

**Leyenda**: `[PoC]` = desviación de la doc oficial o punto sin respaldo oficial, con su justificación. "Clarificación" = valor a definir; no se inventa.

Todos los comandos se ejecutan desde la raíz del repo en PowerShell 5.1, salvo indicación. Los secretos viven en `secrets/` (no versionado). Cada script de fase invoca su check al final (`scripts/verify/check-<fase>.ps1`, salida `PASS|FAIL <fase>: <detalle>`).

> **Estado de validación** (2026-12-01): prerrequisitos, cluster, operador y base de datos ejecutados y en `PASS` (US1). El dominio está en ejecución/ajuste (US2); los puntos marcados "se confirma en Tnnn" requieren ejecución real.

## Prerrequisitos y proxy

1. Windows 11, 32 GB RAM, WSL2 con 16–20 GB (`.wslconfig`), Rancher Desktop con K8s 1.29.x, `kubectl`, `helm` ≥ 3.10.2, `git`. Ver [`config/rancher-desktop.md`](../config/rancher-desktop.md).
2. Login al registro Oracle: `docker login container-registry.oracle.com` (o `nerdctl`). Requiere cuenta Oracle y aceptar la licencia de las imágenes *WebCenter Sites* y *Database Free*. (Doc oficial: "Prepare your environment — Oracle Container Registry".)
3. Secretos: copiar cada plantilla de `config/secrets.example/` a `secrets/<nombre>` (sin `.example`) y rellenar. Ver el README de esa carpeta.
4. `scripts/00-prereqs.ps1 [-Proxy http://host:puerto]`:
   - valida herramientas, RAM, memoria de WSL2 y login al registro;
   - pide `WORKDIR` (ruta **Linux dentro de WSL2**, p. ej. `/home/<usuario>/wcs`; no se asume valor) y lo guarda en `config/workdir.local` (ignorado por git);
   - clona `oracle/fmw-kubernetes` en `$WORKDIR/fmw-kubernetes` con la ref `FMW_K8S_REF` (`release/24.4.3`, `[PoC]`: alineada con la doc 24.4.3; el script falla si la ref no existe).
5. `[PoC]` `WORKDIR` es ruta WSL2 (no `/mnt/c`) para conservar permisos de ejecución de los `.sh` y finales de línea LF.
6. Proxy: `NO_PROXY` debe incluir `.svc`, `.cluster.local` y los rangos de pod/service (k3s por defecto `10.42.0.0/16`, `10.43.0.0/16`).

## Cluster

- Rancher Desktop con Kubernetes **1.29.x ≥ 1.29.1** (Oracle soporta 1.25.0+ … 1.29.1+). `[PoC]` Oracle no documenta k3s.
- Patch fijado (T010, 2026-12-01): `K3S_VERSION=v1.29.15+k3s1`, tomado de `kubectl version` (Server Version; cliente v1.29.15) en Rancher Desktop 1.25.0. `scripts/10-cluster.ps1` verifica contra este valor.
- `scripts/10-cluster.ps1` verifica contra `versions.env` y ejecuta `check-cluster.ps1` (nodo `Ready`, K8s ∈ 1.25–1.29 y = `K3S_VERSION`, helm ≥ mínimo).

## Operador

Fuente: doc oficial "Install the WebLogic Kubernetes Operator" (R-04).

`scripts/20-operator.ps1`: crea `operator-ns` y `wcsites-ns` (label `weblogic-operator=enabled`), ServiceAccount `operator-sa`, y `helm upgrade --install weblogic-operator weblogic-operator/weblogic-operator --version 4.2.9 -n operator-ns --set serviceAccount=operator-sa --set "domainNamespaces={wcsites-ns}"`. Check: release 4.2.9, pod `Running/Ready`, imagen tag 4.2.9.

## Base de datos

`[PoC]` La doc oficial asume una BD Oracle externa; aquí Oracle DB 23ai Free corre como StatefulSet en `db-ns` con PVC `local-path` (FR-003). La certificación de DB 26 con WCS 14.1.2 **no está confirmada** (la doc solo dice que aplican los requisitos existentes) y se valida con RCU real.

1. Tag de imagen: `DB_IMAGE_TAG` en `versions.env` = `23.6.0.0` (**fallback FR-005 activado 2026-12-01**; antes `23.26.4.0`, rechazada por RCU, ver Registro de compatibilidad). T017 había fijado `23.26.4.0`: Oracle AI Database 26ai Free se publica con versionado `23.26.x` (no existe tag `26.x`). Oracle AI Database 26ai Free se publica en el registro con versionado `23.26.x`; no existe tag `26.x`. Es el último tag no-lite de la serie; nunca `latest`. `[PoC]` interpretación de "serie 26"; certificación con WCS 14.1.2 pendiente (T023).
2. `scripts/30-database.ps1 [-SkipRcuValidation]`:
   - exige `secrets/db-sys`, `secrets/rcu-credentials`, `secrets/registry-credentials`;
   - crea `ocr-pull-secret` en `db-ns` y `wcsites-ns`, `db-sys-credentials` en `db-ns` y `wcsitesinfra-rcu-credentials` en `wcsites-ns` (con `create-rcu-credentials.sh` oficial). Ningún valor se imprime;
   - aplica `config/db/` (imagen sustituida desde `versions.env`) y espera `Ready`;
   - ejecuta `check-database.ps1` (pod Ready, PVC `Bound`, SQL OK, imagen con tag fijado, y salvo `-SkipRcuValidation` la validación RCU de `scripts/lib/rcu-validate.ps1`).
3. Orden recomendado: `30-database.ps1 -SkipRcuValidation` → servicio/PDB real confirmado (**T021**, ver punto 4) → `rcu-validate` (**T022/T023**).
4. Servicio/PDB real (**cerrado T021, 2026-12-01**): `FREEPDB1`, confirmado con `select name from v$services` y conexión `sys@//localhost:1521/FREEPDB1 as sysdba` dentro del pod `oracle-db-0` (ORACLE_HOME `/opt/oracle/product/26ai/dbhomeFree`). `rcuDatabaseURL` resultante: `oracle-db.db-ns.svc.cluster.local:1521/FREEPDB1` (coincide con `config/wcsites/create-domain-inputs.yaml`).
5. `[PoC]` Arranque en PVC `local-path`: el directorio nace como root y no aplica `fsGroup`; el tar inicial de la imagen falla (`oradata: Cannot utime/change mode`). Se resuelve con el initContainer `fix-perms` (chown 54321:54321, uid del usuario `oracle` verificado en la imagen). Un StatefulSet no sustituye un pod en CrashLoop: tras cambiar la plantilla, `kubectl -n db-ns delete pod oracle-db-0`.
6. Entorno WSL2 (distro `rancher-desktop`, Alpine): los scripts usan `bash` y acceso a internet. Hizo falta `apk add bash` y, por fallo de DNS interno (192.168.127.1), `nameserver 1.1.1.1` en `/etc/resolv.conf`. Ambos cambios pueden perderse al reiniciar WSL/Rancher Desktop. `[PoC]`
7. (**2026-12-01**, al ejecutar T028) La distro es Alpine con BusyBox: su `mktemp` no acepta plantillas con sufijo, y los scripts oficiales usan `mktemp /tmp/x-XXXXXXXXX.sh` (GNU coreutils), de modo que `create-pv-pvc.sh`/`create-domain.sh` fallan con `mktemp: : Invalid argument` y luego con "parámetro X missing, null or empty". Se añade `coreutils`. `00-prereqs.ps1` instala `bash` + `coreutils` y arregla el DNS de forma idempotente (ya no es un ajuste manual). `[PoC]`
8. Dimensionado (**cerrado T029, 2026-12-01**): PVC `oracle-db-pvc` a 20Gi y `resources` a 3Gi/6Gi. Con `limits: 4Gi` el pod vivía en 3.98 GiB (al borde del `OOMKill`). Detalle en "Dimensionado y memoria".

### Registro de compatibilidad DB 23ai (FR-005)

- **2026-12-01 13:38** — validación RCU en DB 23ai `23.6.0.0` (fallback FR-005): **PASS**. Esquemas con prefijo temporal TMPVAL creados y borrados sin error.

- **2026-12-01 13:26** — validación RCU en DB 26ai `23.26.4.0` (tag de T017): **FAIL**. Fase del pod: 'Failed'. Resumen del log: === CREATE start | ERROR - RCU-6002 Prerequisite validation failed. | CAUSE - RCU-6002 The minimum requirements to load metadata repository were not met for the specified database. | ACTION - RCU-6002 Modify the database configuration to meet the prerequisite requirements. | ERROR - RCU-6080 Global prerequisite check failed for the specified database. | CAUSE - RCU-6080 Global prerequisite check failed. Check requirement for the specified database. | ACTION - RCU-6080 Modify the database configuration to meet the global prerequisite requirements. | === CREATE rc=200. Log completo: out/rcu-validate.log (no versionado). Fallback: DB 19c o 23ai Free, previa enmienda de la constitución.

<!-- rcu-validate.ps1 inserta aquí cada resultado (PASS/FAIL) con fecha. -->

### Fallback FR-005

| Situación | Acción | Requisito |
|-----------|--------|-----------|
| No existe tag de la serie 26 en el registro | Parar; registrar clarificación | No inventar tag (OJO: 26ai se publica como `23.26.x`) |
| RCU de validación falla con la BD 26ai | Registrar error aquí, marcar `[PoC]` (OCURRIDO 2026-12-01; fallback aplicado: 23ai `23.6.0.0`) | FR-005 |
| Fallback elegido | DB 19c o 23ai Free | **Previa enmienda** de la constitución (principio II) |
| Tras enmienda | Actualizar `DB_IMAGE`/`DB_IMAGE_TAG`, repetir T017–T023 | — |

## Dominio

Fuente: doc oficial "Create WebCenter Sites domain" (Domain on PV). Inputs versionados en `config/wcsites/`.

`scripts/40-domain.ps1`:

1. Precondición: `check-database` (sin RCU de validación) en PASS. Coherencia: `image` de los inputs debe coincidir con `versions.env`.
2. Secreto de WebLogic con `create-weblogic-credentials.sh` (lee `secrets/weblogic-credentials`).
3. Copia los inputs al `$WORKDIR/inputs` (WSL2) y avisa de claves del fichero oficial que no estén en los nuestros (revisar contra el clon).
4. PV/PVC con `create-pv-pvc.sh`. `[PoC]` HOST_PATH local en vez de NFS. **Cerrado en T029 (2026-12-01)**: `weblogicDomainStorageSize: 20Gi` (oficial ≥ 250 GB). Medido tras crear el dominio: 1.2 GB en `/var/lib/wcsites/domain`; el disco del nodo tiene 923 GB libres. Se dimensiona con holgura porque un PV/PVC **no se amplía in situ**.
5. Permisos: un pod auxiliar como root hace `chown -R 1000:0` en el volumen (usuario `oracle`, uid 1000; R-06). Idempotente.
6. `create-domain.sh` (job RCU + domain home en el PV) y `kubectl apply` de `domain.yaml` generado y `wcs-services.yaml`.
7. Espera Admin y managed `1/1 Running` y ejecuta `check-domain.ps1`: Domain `Available`, `domainHomeSourceType=PersistentVolume`, cluster `wcsites-cluster` **configurado** (sin `<dynamic-servers>`), ≥ 7 esquemas con prefijo `WCS`.

`[PoC]` Restricción de formato de los inputs (descubierta en T028/T029, 2026-12-01): los scripts oficiales parsean el YAML de forma literal, así que **un comentario en la misma línea que un valor pasa a formar parte del valor** (`weblogicDomainStorageType: HOST_PATH  # [PoC]` → valor inválido). Los comentarios van en línea propia; `40-domain.ps1` lo rechaza. Los enumerados distinguen mayúsculas (`serverStartPolicy: IfNeeded`, no `IF_NEEDED`).

### Dimensionado y memoria (T029, 2026-12-01)

Valores cerrados por medición con el dominio en `Running` (host de 32 GB; WSL2 con 20 GB, R-08):

| Elemento | Valor final | Medición / motivo |
|----------|-------------|-------------------|
| Heap Admin y Managed | `-Xms2g -Xmx4g` | Arranca estable; `kubectl top` da 3.2 GB (Admin) y 3.5 GB (managed) en reposo |
| `serverPodMemoryRequest` / `Limit` | 5G / 7G | El RSS real supera el heap (metaspace, code cache, hilos) |
| `configuredManagedServerCount` | 2 | La doc es inconsistente (5 en texto, 3 en tabla); 1 replicado con 32 GB |
| BD: `requests` / `limits` | 3Gi / 6Gi | Con `limits: 4Gi` el pod vivía en 3.98 GiB — al borde del `OOMKill`. La imagen Free dimensiona SGA/PGA desde el límite del cgroup, así que se amplió |
| PV/PVC de dominio y PVC de BD | 20Gi cada uno | Dominio 1.2 GB; BD 4.5 GB sin esquemas RCU. No se amplían in situ |

Suma de `limits` del nodo: 7+7 (servidores) + 6 (BD) + ~0.6 (operador, Traefik) = 20.6 GB, ligeramente por encima de los 19.5 GiB asignables → sobreventa declarada y aceptada en un entorno mono-inquilino; los `requests` (13 GiB, 67 %) son los que gobiernan la planificación. Comprobación: `kubectl describe node <nodo> | sed -n '/Allocated resources/,/Events/p'`.

`[PoC]` El cambio de recursos de la BD se aplicó con `kubectl apply` del StatefulSet renderizado (`30-database.ps1` sustituye `__DB_IMAGE__`/`__DB_IMAGE_TAG__`); un StatefulSet no reinicia el pod solo por cambiar `resources` en algunos casos, así que se verificó con `kubectl -n db-ns get pod oracle-db-0` y `check-database.ps1`. Los tamaños de PV/PVC **no** se aplican al entorno ya creado: rigen la próxima reinstalación (T043).

Síntoma de falta de memoria: pods `OOMKilled`/`Evicted` o managed que no arranca (`kubectl -n wcsites-ns describe pod …`), y en la BD `ORA-04030`/salida del pod en `CrashLoopBackOff`. Ajuste, por orden: bajar heap en `javaOptions`, subir `memory` en `.wslconfig` (16–20 GB, R-08), o subir `limits` de la BD en `config/db/30-statefulset.yaml`.

### Reinicio de un pod y datos (US2.2) — **verificado en T030, 2026-12-01**

```powershell
kubectl -n wcsites-ns delete pod <pod-managed>     # el operador lo recrea
kubectl -n wcsites-ns wait --for=condition=Ready pod/<pod-managed> --timeout=900s
./scripts/verify/check-domain.ps1
```

Ejecutado sobre `wcsitesinfra-wcsites-server1`: borrado a las 13:05:55 UTC y `Ready` a las 13:08:23 UTC (**2 min 28 s**), con 0 reinicios del contenedor. `/var/lib/wcsites/domain` siguió en 1.2 GB y `check-domain.ps1` volvió a PASS (Admin + managed `1/1`, Domain `Available`, 8 esquemas `WCS`): el `domainHome` vive en el PV y el estado de negocio en la BD, así que el pod es desechable.

PV perdido/corrupto: síntomas `pv-perms-fix` en `Failed`, `create-domain` que falla al encontrar `domainHome` inconsistente, o el Admin que no arranca por `config.xml` ausente. Acción: limpieza (ver "Limpieza") y recrear.

Observado en T029 (2026-12-01): al reiniciar el pod de la BD (`kubectl apply` de `30-statefulset.yaml` con nuevos `resources`), Admin y managed siguieron `1/1 Running` con 0 reinicios y `check-domain.ps1` volvió a PASS en cuanto la BD estuvo `Ready`. Evidencia útil para R-12/T043.

### Segundo servidor gestionado (2 réplicas) — **verificado 2026-12-01**

`[PoC]` El cluster arranca con 1 réplica (`initialManagedServerReplicas: 1`) y **ese es el modo de trabajo por defecto**: con 2 managed la máquina de 32 GB se satura (decisión del usuario, 2026-12-11). `owcs.ps1 start` vuelve a fijar 1 réplica salvo `-Replicas 2`. Solo para probar 2 managed:

```powershell
.\scripts\owcs.ps1 start -Replicas 2
# o: kubectl -n wcsites-ns scale cluster wcsitesinfra-wcsites-cluster --replicas=2
```

Hallazgos (no hay respaldo en la doc oficial; medidos en este entorno):

- **El operador tarda 1-2 min en reconciliar** cada cambio del `Cluster`/`Domain` (`status.observedGeneration` va por detrás de `metadata.generation`); no es un fallo.
- **`wcsites-server2` entraba en bucle de reinicios (exit 137)**: la liveness probe que genera el operador (`initialDelaySeconds=30`, `timeoutSeconds=5`, `failureThreshold=1`) es más corta que el arranque de WCS (~3 min, CPU al límite de 2000m). No fue OOM (`dmesg` limpio, sin `MemoryPressure`). La causa se infiere por el patrón temporal, no se comprobó con la traza del script de la sonda.
- **Corrección**: `config/wcsites/domain-server2-liveness-patch.yaml` (`initialDelaySeconds=300`, `periodSeconds=60`, `timeoutSeconds=30`, `failureThreshold=5`) aplicado por `40-domain.ps1` (paso 6c) solo a `wcsites-server2` vía `spec.managedServers`; `adminserver` y `server1` no se reiniciaron. Resultado: `server2` `1/1` con 0 reinicios en ~3 min y `check-domain.ps1` en PASS (Admin + 2 managed).
- **Un pod con la sonda antigua no se reemplaza solo** al cambiar `managedServers`: hubo que borrarlo (`kubectl delete pod`). Tras el borrado el operador no lo recreó hasta cambiar `spec.replicas` (1 → 2); anotar el `Domain` no bastó.
- **Pendientes**: `scale` solo cambia el `Cluster` en vivo; `40-domain.ps1` sigue creando 1 réplica (no se cambió `initialManagedServerReplicas`). Con 2 managed los `requests` del nodo rondan el 90 % y el CAS interno (T049) apunta al propio pod, por lo que un ticket emitido por un servidor y validado por el otro puede reabrir el bucle `ERR_TOO_MANY_REDIRECTS`: **sin validar**, y `60-sites-config.md` asume N=1.

## Ingress

Fuente: doc oficial "Configure an Ingress (Traefik)" + chart `ingress-per-domain` (R-07).

`scripts/50-ingress.ps1 -Port <n> [-UseK3sTraefik]`. **Cerrado en T035 (2026-12-01): `50-ingress.ps1 -Port 80 -UseK3sTraefik`** (en PASS con `/console=307`, `/sites/sitesconfigsetup=200`).

- `[PoC]` Rancher Desktop trae Traefik activo en `kube-system` (imagen `rancher/mirrored-library-traefik:2.11.20`, ns `kube-system`). Se **reutiliza** con `-UseK3sTraefik` en vez de instalar otro por Helm: evita el choque de CRDs y una copia extra del proxy. Sin ese flag el script se detiene con las dos opciones.
- Puerto: **80**. El `svclb-traefik` publica `hostPort: 80` en el nodo y Rancher Desktop lo expone en `localhost`; no hizo falta ningun NodePort (el NodePort aleatorio 32542 **no** es accesible desde Windows). `TRAEFIK_CHART_VERSION` queda vacio: la rama de instalacion por Helm no se usa.
- El chart `ingress-per-domain` con `traefik.hostname: ""` genera una regla **sin host**, que es lo que permite entrar por `localhost`; queda validado que Traefik 2.11 la acepta. Detalle de claves en `config/wcsites/ingress-values.yaml` (`sslType`, no `tls`).
- `[PoC]` Helm dentro de WSL2 necesita `KUBECONFIG` explicito: en la distro `kubectl` es un enlace al binario de k3s (usa `/etc/rancher/k3s/k3s.yaml`), pero `helm` no lo adivina y falla con `dial tcp 127.0.0.1:8080: connect: connection refused`. Lo resuelve `Get-WslKubeConfig` (`scripts/lib/common.ps1`).
- `[PoC]` Hallazgo (T035): `loadBalancerHostName`/`loadBalancerPortNumber` de los inputs del dominio **no llegan al dominio en ejecucion**. `create-domain.sh` los graba en el script `server-config-update.sh` del PV y lo inserta como initContainer `server-config-update` en el `domain.yaml` generado, pero en la version clonada (`FMW_K8S_REF`) ese initContainer **no aparece** en el YAML generado, asi que el script nunca se ejecuta. Consecuencia: en `config/fmwconfig/servers/*/config/wcs_properties_bootstrap.ini` las claves `oracle.wcsites.hostname` y `oracle.wcsites.portnumber` quedan **vacias**, de modo que WCS construye las URLs con el host de la peticion (funciona por `localhost`). Los inputs se dejaron igualmente en `localhost:80` para que coincidan con el acceso real si ese initContainer llega a ejecutarse.

## Configuración de Sites

Guía manual en [`scripts/60-sites-config.md`](../scripts/60-sites-config.md) (`sitesconfigsetup`, reinicio del managed con N=1, `cookieserver.validnames=JSESSIONID,sticky`, login, contenido de prueba). Check: `scripts/verify/check-sites-config.ps1 -Port <n>` (confirmaciones + `curl /sites/` + tiempo SC-004).

### Prerequisito: la config del dominio debe estar inicializada (T036, 2026-12-01)

`[PoC]` El `domain.yaml` que genera `create-domain.sh` **no incluye** el initContainer `server-config-update` que el propio script oficial inserta (`create-domain.sh` lo añade con un `sed` que en la ref clonada no surte efecto). Sin ese initContainer, `server-config-update.sh` nunca se ejecuta y quedan sin resolver:

- `@hostname@`, `@portnumber@`, `@CSConnectPrefix@`, `@context-path@`, `@unique_id@` en `cas.properties`, `customBeans.xml` y `host.properties`;
- los valores de `config/fmwconfig/wcsconfig/wcs_properties_bootstrap.ini`.

Síntoma: el asistente `sitesconfigsetup` falla con **HelloCS / Ping DB / DB Permissions** en el paso final. El log del managed lo dice explícitamente: `URL http://<hostname>:<portnumber>/sites/version.jsp` → `HttpHostConnectException: Connection refused`, y las tres comprobaciones se hacen sobre esa URL.

Lo resuelve `40-domain.ps1`, que **inyecta el initContainer** en el `Domain` (`spec.serverPod.initContainers`) — es idempotente: el script oficial se salta el trabajo si ya existe `updated.txt`.

**El host del balanceador debe ser resoluble DENTRO del pod.** El asistente comprueba desde el propio servidor gestionado, así que `localhost` apunta a su loopback (Connection refused = los 3 FAIL); con `traefik.kube-system.svc.cluster.local` (Service de Traefik de k3s) pasan, verificado con `/sites/version.jsp` = 200.

**Decisión del usuario (2026-12-01): usar `localhost:80`** (acceso por localhost, como pide la spec). El registro de servicios de CAS es un comodín (`(?:^(http?|https?|imaps?)://.*)|[*]`, en `config/services/oracle-10000001.json`). El CAS **interno** (validación servidor-a-servidor del ticket) se corrige aparte en T049 (ver más abajo): con `localhost` a secas el login entraba en bucle de redirecciones.

`[PoC]` **Cambiar el host NO basta con editar el `.ini`**: el runtime de WCS lee `config/fmwconfig/wcsconfig/wcs_properties.json`, que el asistente genera con el host grabado en **18 claves** (`oracle.wcsites.hostname`, URL del servidor CAS, el servicio CAS `…/sites/*`, la URL de `ContentServer`, etc.). Hay que sustituirlo también ahí (hay copias en `shared/` y en `config/fmwconfig/servers/<servidor>/config/`; en este entorno esas dos ya estaban correctas). Síntoma si solo se toca el `.ini`: el redirect de `/sites/wem/…` sigue apuntando al host antiguo.

`[PoC]` **Sitios de ejemplo**: el usuario decidió **instalarlos** (2026-12-01), desviación de FR-009 (que pedía sin ejemplos). `sitesSamples: true` en `config/wcsites/create-domain-inputs.yaml` alimenta las tres banderas del script oficial (`fsii`, `avisports`, `Samples`); el asistente confirmó las tres.

### Login en bucle (`ERR_TOO_MANY_REDIRECTS`): CAS interno (T049, 2026-12-01)

Síntoma: tras autenticarse en `/cas/login`, el navegador vuelve a `/sites/wem/fatwire/wem/Welcome?ticket=ST-…` y encadena redirecciones hasta `ERR_TOO_MANY_REDIRECTS`.

Causa raíz (verificada en el log del managed, `…/servers/<servidor>/config/logs/cas_stacktrace.log`):

1. `server-config-update.sh` fija `oracle.wcsites.cas.hostnameLocal`/`portnumberLocal` a partir de `loadBalancerHostName`/`PortNumber` (`localhost`/`80`).
2. El bootstrap de WCS sustituye esos valores en `wcsites.cas.internal.url` (`sites-bootstrap-config.xml`: `@cas_internal_host@` ← `Variables.oracle.wcsites.cas.hostnameLocal`, `@cas_internal_port@` ← `Variables.oracle.wcsites.cas.portnumberLocal`) → `http://localhost:80/cas`.
3. El filtro CAS de WEM (`com.fatwire.wem.sso.cas.filter.CASFilter`, que lee `wcsites.cas.host`/`port`/`internal.url` en `com.fatwire.wem.sso.cas.conf.CASConfig`) **valida el ticket con una llamada servidor-a-servidor** a `http://localhost:80/cas/proxyValidate` desde dentro del pod, donde el puerto 80 no escucha: `org.jasig.cas.client.util.CommonUtils` → `java.net.ConnectException: … 'localhost', port: '80'`.
4. La validación falla, el filtro responde con un redirect a `/cas/login` (log: `Ticket ST-… is already validated or CAS is not avalilable`) y CAS, que conserva la sesión (`TGT`), emite otro ticket: bucle infinito.

Corrección `[PoC]`: el CAS **interno** apunta al propio pod (el CAS va en el propio servidor gestionado, `cas.server.name=http://<pod>:7103`), sin tocar el CAS **público** (`oracle.wcsites.cas.hostname`/`portnumber` = `localhost:80`), que es el que usa el navegador. Lo hace el propio initContainer `server-config-update` (tras el script oficial, cada arranque):

```bash
oracle.wcsites.cas.hostnameLocal   = <pod>      # = $HOSTNAME del pod
oracle.wcsites.cas.portnumberLocal = 7103       # managedServerPort
wcsites.cas.internal.url           = http://<pod>:7103/cas   # en wcsconfig y en shared/wcs_properties.json
```

Verificado 2026-12-01: login CAS + `Welcome` = **200** (9.2 KB, título `Oracle WebCenter Sites`) y `cas_stacktrace.log` vacío después. `[PoC]` con N=1 managed el CAS del propio pod es el que emite el ticket; con varios servidores gestionados hay que validar contra el nodo que lo emitió (registry de tickets por nodo).
**T049b (2026-12-14) — el Admin pisaba el CAS interno.** Reaparición del bucle tras un `owcs.ps1 start`: `cas_stacktrace.log` del managed mostraba `ConnectException … 'wcsitesinfra-adminserver', port: '7103'`. Causa: `wcsconfig` vive en el volumen compartido por Admin y managed, y el initContainer `server-config-update` se ejecuta también en el Admin, que reescribía `hostnameLocal`/`wcsites.cas.internal.url` con su propio `$HOSTNAME` (`wcsitesinfra-adminserver:7103`, donde no escucha nada). Según el orden de arranque/reinicio de los pods ganaba el Admin y el login volvía a entrar en bucle. Corrección `[PoC]`: `config/wcsites/domain-initcontainer-patch.yaml.tmpl` sale con `exit 0` si `$HOSTNAME` es el del Admin (`<DOMAIN_UID>-<ADMIN_SERVER_NAME>`), de modo que solo el managed fija el CAS interno. Aplicado en vivo con `kubectl patch domain` (renderizando la plantilla); `40-domain.ps1` ya la usa en instalaciones nuevas. Tras el patch: `wcs_properties.json` → `http://wcsitesinfra-wcsites-server1:7103/cas`, `cas_stacktrace.log` vacío, `/cas/login` y `/sites/` = 200. Con 2 managed, el último en arrancar seguiría pisando el valor del otro (compartido): limitación conocida, sin validar.



`[PoC]` Pendiente de la ref clonada: `server-config-update.sh` invoca `python` para configurar los puertos de caché (`SITES_CACHE_PORTS`) y en la imagen no existe (`python: command not found`); y no sustituye `@context-path@` ni `@username@`/`@password@` en `cas.properties`, ni los marcadores de `auth-wls/SSOConfig.xml` y `auth-idcs/SSOConfig.xml` (solo aplican con SSO). Ninguno de esos huecos afecta al flujo de la spec (sin SSO), pero quedan registrados.

## Limpieza

`scripts/clean.ps1 -Level Partial|Total [-Force]` (Total pide escribir `BORRAR TODO` o `-Force`).

| Nivel | Elimina | Conserva |
|-------|---------|----------|
| Partial | Domain/Cluster, jobs, release `<uid>-ingress`, Traefik y su ns | `db-ns`, PVC de BD, PV/PVC de dominio, operador |
| Total | Todo lo anterior + operador, PV/PVC, datos hostPath, namespaces | nada |

`check-clean.ps1 -Level` verifica el estado residual al terminar.

> **Pendiente (R-11 / T039)**: re-crear el dominio tras `Partial` choca con esquemas RCU y `domainHome` existentes. La semántica (vaciar `domainHome` + `rcu -dropRepository`, o que `Partial` no soporte recreación directa) requiere decisión del usuario (`/speckit-clarify`); mientras tanto `Partial` no garantiza que `40-domain.ps1` pueda repetirse sobre los restos.

## Arranque y parada rápidos (`owcs.ps1`)

Sin borrar nada (datos, PV/PVC y BD se conservan). Cambia `spec.serverStartPolicy` del `Domain` (`Never` / `IfNeeded`) y espera al operador (ref: documentación del WebLogic Kubernetes Operator, *Domain lifecycle → Startup*).

```powershell
.\scripts\owcs.ps1 status                    # política, réplicas, pods y BD (solo lectura)
.\scripts\owcs.ps1 stop                      # para Admin y managed; la BD sigue arriba
.\scripts\owcs.ps1 stop -WithDb              # además para la BD (libera RAM)
.\scripts\owcs.ps1 start                     # arranca la BD si estaba parada y el dominio con 1 managed (por defecto)
.\scripts\owcs.ps1 start -Replicas 2         # solo bajo petición expresa: 2 managed (satura la máquina de 32 GB)
```

- `[PoC]` **1 managed por defecto** (decisión del usuario, 2026-12-11): con 2 managed la máquina colapsa. `start` fija siempre el cluster a `-Replicas` (1 si no se indica), aunque antes se hubiera escalado a 2 a mano.

- `[PoC]` El operador tarda 1–2 min en reaccionar y el arranque completo varios minutos; el script espera hasta `-TimeoutMinutes` (20 por defecto) y falla con `FAIL owcs: ...` si se agota. No reintenta parches.
- `[PoC]` Con `-WithDb` en `stop`, el siguiente `start` arranca primero la BD y espera a `Ready`; el orden BD → dominio es obligatorio.
- Tras `start`, verificar con `.\scripts\verify\check-domain.ps1`.


## Reinicio del equipo / WSL2

Tras reiniciar: Rancher Desktop arranca k3s; el StatefulSet de la BD y el operador vuelven solos; el dominio vuelve a `Ready` cuando la BD responde (el operador reintenta; R-12). Orden: esperar BD `Ready` antes de esperar el dominio.

Persistencia (FR-003) con centinela:

```powershell
./scripts/verify/check-all.ps1 -Seed          # antes de reiniciar: inserta un registro en la BD
# reiniciar equipo / WSL2, esperar a que los pods estén Ready
./scripts/verify/check-all.ps1 -VerifySeed    # comprueba que el registro sigue
./scripts/verify/check-all.ps1 -Port <n>      # checks 1-5 (SC-003)
```

Reconstrucción completa: `clean.ps1 -Level Total` → `00-prereqs` → `10-cluster` → `20-operator` → `30-database` → `40-domain` → `50-ingress -Port <n>` → seguir `60-sites-config.md`. Tiempo objetivo ≤ 4 h sin descargas (SC-001) — **medición pendiente (T043)**.

## Administración remota (WebLogic Remote Console) — feature 002

Medidas del 2026-12-03 en este equipo (T051, T060, T063). Sin credenciales en ningún paso.

- **Código anónimo** de `GET /management/weblogic/latest/domainRuntime` = **401** (`Www-Authenticate: Basic realm="weblogic"`), sin `Rewrite`. Cierra `TODO(RC401)`.
- **Origen que ve Traefik** (`TODO(RCSRCIP)`): `X-Forwarded-For` no sirve, la respuesta no lo devuelve. Medido por sondeo con un `IPAllowList` temporal: el acceso a `localhost:80` (Windows y WSL2) llega con origen **10.42.0.52**, IP del pod `svclb-traefik` (klipper publica el hostPort y hace SNAT). `127.0.0.1/32` no es el origen real; `55-remote-console.ps1` admite las IP de los pods `svclb-traefik` (`[PoC]`) más `-ExtraSourceRange`.
- **Origen no admitido**: `http://192.168.68.52:80` (IPv4 LAN del anfitrión) da **403** con esa lista y 401 con `0.0.0.0/0` (sonda temporal, ya retirada). El nodo `192.168.127.2` no responde desde WSL2 (000); por eso el bloque 2 del check usa la IPv4 LAN del anfitrión.
- **Riesgo**: la IP del pod `svclb-traefik` cambia si el pod se recrea. `55` la recalcula al ejecutarse; si no se vuelve a ejecutar, `check-remote-console` da FAIL (403 en localhost).
- **Dominio parado** (`owcs.ps1 -Action stop`, T063a): `/management`, `/console` y `/sites/*` responden **404** (Traefik retira las rutas cuyo servicio no tiene endpoints); no aparece 502/503/504. El check da FAIL en el bloque 1 («dominio detenido: el AdminServer no tiene endpoints») y en el bloque 3 («ruta publica afectada»). **Desviación** frente a `phase-checks.md` (que esperaba 2xx/3xx en el bloque 3 con el dominio parado): decisión pendiente.
- Tras `owcs.ps1 -Action start` (AdminServer y managed `1/1`), `check-all.ps1 -Port 80` → `PASS all: checks 1-6 en PASS`.
- **Middleware de Traefik**: `kubectl get middleware` resuelve al grupo `traefik.containo.us` (vacío). Los middlewares del chart (`custom-header`) y el propio son `traefik.io/v1alpha1` → el script usa `middlewares.traefik.io` explícito. Referencia en la annotation: `wcsites-ns-wcsitesinfra-remote-console-allow-local@kubernetescrd`.
- **No ejecutado**: `clean.ps1 -Level Partial` (T063b): destruye el dominio; pendiente de confirmación. La limpieza del Ingress y el Middleware propios (T062) está en el script pero sin prueba en vivo.
- **Pendiente manual**: T056 (instalar la consola y conectar), T058 (efecto de operaciones de ciclo de vida desde la consola), T066 (quickstart completo).
