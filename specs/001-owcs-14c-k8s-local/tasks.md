# Tasks: WebCenter Sites 14c sobre Kubernetes local con Oracle DB 26

**Input**: `specs/001-owcs-14c-k8s-local/` (plan.md, spec.md, research.md, data-model.md, contracts/, quickstart.md)

**Prerequisites**: plan.md, spec.md (presentes). Constitución en `.specify/memory/constitution.md`.

**Tests**: No solicitados. La verificación = scripts `check-<fase>` (FR-012), incluidos como tareas de cada historia. Sin tests unitarios.

**Organization**: por historia de usuario (US1–US4). Rutas relativas a la raíz del repo `owcs-local`.

## Format: `[ID] [P?] [Story] Descripción con ruta`

- **[P]**: paralelizable (ficheros distintos, sin dependencias pendientes)
- **[Story]**: US1–US4
- Toda desviación de la doc oficial: comentario `[PoC]` + cita de sección oficial (FR-013). Valores "a definir": marcar clarificación, no inventar.
- Documentación y mensajes de scripts en español (FR-015). Ningún script imprime contraseñas.

## Convenciones de scripts (aplican a todos)

- PowerShell 5.1 desde raíz del repo; scripts oficiales `fmw-kubernetes` (sh) se ejecutan en WSL2 desde `$env:WORKDIR`.
- Salida 0 = OK, ≠0 = fallo con mensaje en español. Cada script de fase invoca su check al final y aborta si falla.
- Checks: `scripts/verify/check-<fase>.ps1`, línea de salida `PASS|FAIL <fase>: <detalle>` (contracts/phase-checks.md).

---

## Phase 1: Setup (estructura del repo)

- [X] T001 Crear estructura de directorios vacía con `.gitkeep` donde proceda: `config/db/`, `config/wcsites/`, `config/secrets.example/`, `scripts/verify/`, `scripts/lib/`, `docs/`
- [X] T002 [P] Crear `.gitignore` en raíz que ignore `secrets/`, `*.log` y `domain.yaml` generado (SC-006)
- [X] T003 [P] Crear `config/versions.env` con `OPERATOR_VERSION=4.2.9`, `WCS_IMAGE_TAG=14.1.2.0.0`, `HELM_MIN=3.10.2`, `K3S_VERSION=` y `DB_IMAGE_TAG=` vacíos con comentario `TODO` (se fijan en T010 y T017; nunca `latest`), `WCS_IMAGE=container-registry.oracle.com/middleware/webcentersites`, `DB_IMAGE=container-registry.oracle.com/database/free`, namespaces (`operator-ns`, `wcsites-ns`, `db-ns`), `DOMAIN_UID=wcsitesinfra`, `WORKDIR=` (ruta fuera del repo donde se clona `fmw-kubernetes`; si queda vacía, `00-prereqs.ps1` la pide al usuario y no asume valor)
- [X] T004 [P] Crear plantillas sin valores reales en `config/secrets.example/` (`weblogic-credentials.example`, `rcu-credentials.example`, `db-sys.example`, `README.md` explicando que se copian a `secrets/` y no se commitean)
- [X] T005 [P] Crear `config/rancher-desktop.md` (español): K8s 1.29.x ≥1.29.1, `.wslconfig` con 16–20 GB para WSL2 (R-08), proxy en ajustes de RD y `HTTP(S)_PROXY/NO_PROXY` con `.svc`, `.cluster.local` y rangos pod/service (R-10); marcar `[PoC]` (Oracle no documenta k3s)
- [X] T006 [P] Crear esqueleto `docs/procedimiento.md` (español) con secciones por fase (prereqs, cluster, operador, BD, dominio, ingress, config Sites, limpieza, reinicio) y leyenda `[PoC]`

---

## Phase 2: Foundational (bloquea todas las historias)

**⚠️ CRITICAL**: ninguna historia empieza antes de completar esta fase.

- [X] T007 Crear `scripts/lib/common.ps1`: funciones `Read-VersionsEnv` (carga `config/versions.env`, falla si algún valor contiene `latest` o está vacío cuando se requiere), `Write-CheckResult -Phase -Status -Detail` (emite `PASS|FAIL <fase>: <detalle>` y exit code), `Assert-Secret` (verifica existencia de fichero en `secrets/` sin mostrar contenido), `Invoke-Wsl` (ejecuta sh en WSL2 en `$env:WORKDIR`), `Write-PocNote` (imprime marca `[PoC]` + cita)
- [X] T008 Crear `scripts/00-prereqs.ps1` (`-Proxy` opcional): valida kubectl, helm ≥ `HELM_MIN`, git, WSL2, RAM ≥ 32 GB y asignación WSL2; resuelve `WORKDIR` desde `versions.env` o lo pide al usuario; aplica proxy si `-Proxy`; verifica login a `container-registry.oracle.com` (falla claro si no hay login/licencia, FR-014); clona `oracle/fmw-kubernetes` en `$env:WORKDIR` (fuera del repo) y comprueba que existe `OracleWebCenterSites/kubernetes`; usa `scripts/lib/common.ps1`
- [X] T009 Documentar en `docs/procedimiento.md` la sección "Prerrequisitos y proxy" (login registro Oracle, `WORKDIR`, secretos en `secrets/`) citando la doc oficial

**Checkpoint**: base de scripts lista; `00-prereqs.ps1` ejecutable.

---

## Phase 3: User Story 1 - Plataforma base local lista (P1) 🎯 MVP

**Goal**: clúster k3s fijado, operador 4.2.9 activo y BD Oracle 26 Free con persistencia y validación RCU.

**Independent Test**: checks `cluster`, `operator`, `database` en PASS; si RCU de validación falla, error registrado + fallback documentado (FR-005).

### Cluster

- [X] T010 [US1] Cerrar R-02: elegir en Rancher Desktop la v1.29.x más reciente disponible (≥1.29.1), escribirla en `K3S_VERSION` de `config/versions.env` y registrar en `docs/procedimiento.md` (no inventar patch; verificar con `kubectl version`)
- [X] T011 [P] [US1] Crear `scripts/verify/check-cluster.ps1`: nodo `Ready`, server version ∈ 1.25–1.29 y = `K3S_VERSION`, `helm version` ≥ `HELM_MIN`
- [X] T012 [US1] Crear `scripts/10-cluster.ps1`: verifica K8s de Rancher Desktop contra `versions.env`, muestra guía de `config/rancher-desktop.md` si no coincide, invoca `check-cluster.ps1`

### Operador

- [X] T013 [P] [US1] Crear `scripts/verify/check-operator.ps1`: release Helm chart 4.2.9 en `operator-ns`, pod `Running/Ready`, imagen tag 4.2.9, ns `wcsites-ns` con label `weblogic-operator=enabled`
- [X] T014 [US1] Crear `scripts/20-operator.ps1`: crea ns `operator-ns` y `wcsites-ns` (label `weblogic-operator=enabled`), SA `operator-sa`, `helm repo add weblogic-operator` y `helm install weblogic-operator weblogic-operator/weblogic-operator --version 4.2.9 -n operator-ns` con `domainNamespaces={wcsites-ns}`, espera Ready, invoca `check-operator.ps1`. Cita: doc oficial "Install the WebLogic Kubernetes Operator" (R-04)

### Base de datos

- [X] T015 [P] [US1] Crear `config/db/00-namespace.yaml` (ns `db-ns`) y `config/db/10-pvc.yaml` (PVC `oracle-db-pvc`, StorageClass `local-path`, tamaño reducido a fijar como clarificación, no inventar; comentario `[PoC]`: persistencia local, FR-003)
- [X] T016 [P] [US1] Crear `config/db/20-service.yaml` (Service `oracle-db` puerto 1521, ClusterIP) en ns `db-ns`
- [X] T017 [US1] Cerrar R-03: verificar en `container-registry.oracle.com/database/free` el tag exacto de la serie 26 disponible, escribirlo en `DB_IMAGE_TAG` de `config/versions.env` (nunca `latest`); si no existe tag 26 accesible, parar y registrar clarificación en `docs/procedimiento.md` (activa FR-005, no inventar tag)
- [X] T018 [US1] Crear `config/db/30-statefulset.yaml`: StatefulSet `oracle-db` en `db-ns`, imagen `DB_IMAGE:DB_IMAGE_TAG` (sustituida desde `versions.env`), `imagePullSecrets`, montaje del PVC en la ruta de datos de la imagen Free, password SYS desde Secret `db-sys-credentials`, requests/limits de memoria reducidos `[PoC]`, readinessProbe de la BD (depende de T015, T016, T017)
- [X] T019 [P] [US1] Crear `scripts/verify/check-database.ps1 [-SkipRcuValidation]`: pod DB Ready, conexión SQL al servicio, imagen con tag de `versions.env`, PVC `Bound`, y (salvo `-SkipRcuValidation`) ejecuta `scripts/lib/rcu-validate.ps1` (creado en T022)
- [X] T020 [US1] Crear `scripts/30-database.ps1` (`-SkipRcuValidation`): exige secretos (`Assert-Secret`); sin mostrar valores crea Secret `db-sys-credentials` en `db-ns`, pull-secret del registro Oracle en `db-ns` **y en `wcsites-ns`**, y secret de credenciales RCU en `wcsites-ns` con `create-rcu-credentials.sh` (reutilizados luego por T028); aplica `config/db/`, espera Ready, invoca `check-database.ps1` pasando `-SkipRcuValidation` si se indicó
- [X] T021 [US1] Cerrar R-05 (parcial), tras ejecutar T020 con `-SkipRcuValidation`: documentar en `docs/procedimiento.md` el nombre de servicio/PDB real (`FREEPDB1` por defecto en imágenes Free; confirmar contra el pod en ejecución) y el formato `rcuDatabaseURL` resultante (`oracle-db.db-ns.svc.cluster.local:1521/<servicio>`)
- [X] T022 [US1] Crear `scripts/lib/rcu-validate.ps1`: lanza pod auxiliar con imagen WCS (`WCS_IMAGE:WCS_IMAGE_TAG`) en `wcsites-ns` (usa pull-secret y credenciales RCU de T020 y URL de T021) que ejecuta `rcu -silent -createRepository` con prefijo temporal, comprueba esquemas y los borra con `-dropRepository`; si falla, escribe el error en `docs/procedimiento.md` (sección "Registro de compatibilidad DB 26", FR-005), marca `[PoC]` y devuelve ≠0 referenciando fallback (DB 19c o 23ai Free, previa enmienda). Si la imagen no permite el pod auxiliar, degradar a check del job de dominio y documentarlo (R-05)
- [X] T023 [US1] Ejecutar `scripts/30-database.ps1` completo (sin `-SkipRcuValidation`) y registrar el resultado de la validación RCU en `docs/procedimiento.md` (PASS, o FAIL + activación del fallback FR-005 antes de continuar)
- [X] T024 [US1] Completar secciones "Cluster", "Operador" y "Base de datos" de `docs/procedimiento.md` con comandos, citas oficiales y marcas `[PoC]`; añadir la tabla de fallback FR-005

**Checkpoint**: US1 operativa y verificable por separado (checks 1–3 PASS). **STOP y validar** antes de seguir (MVP).

---

## Phase 4: User Story 2 - Dominio de WebCenter Sites en ejecución (P2)

**Goal**: dominio `wcsitesinfra` con Admin + 1 Managed en `Ready`, sobre PV local.

**Independent Test**: con US1 en PASS, `40-domain.ps1` deja Admin y managed `1/1 Running`; reinicio de un pod vuelve a Ready conservando datos.

- [X] T025 [P] [US2] Crear `config/wcsites/create-wcsites-pv-pvc-inputs.yaml` a partir del fichero homónimo de `fmw-kubernetes/OracleWebCenterSites/kubernetes/create-weblogic-domain-pv-pvc/`: `baseName=domain`, `domainUID=wcsitesinfra`, `namespace=wcsites-ns`, StorageClass `local-path`/hostPath en lugar de NFS, tamaño reducido (marcar como clarificación, se cierra en T029; la doc pide ≥250 GB), comentario `[PoC]` (R-06)
- [X] T026 [P] [US2] Crear `config/wcsites/create-domain-inputs.yaml` a partir del oficial: `domainUID=wcsitesinfra`, `namespace=wcsites-ns`, `image` = nombre completo del registro con tag `WCS_IMAGE_TAG` (R-10), `adminPort=7001`, cluster configurado `wcsites-cluster`, managed port 7103, `initialManagedServerReplicas=1`, `configuredManagedServerCount` explícito (1–2; la doc es inconsistente 5/3), `rcuSchemaPrefix`, `rcuDatabaseURL` (de T021), heap Admin 4 GB y managed `-Xms2g -Xmx4g` `[PoC]` (R-08; valores finales por prueba en T029), `persistentVolumeClaimName`
- [X] T027 [P] [US2] Crear `scripts/verify/check-domain.ps1`: `kubectl -n wcsites-ns get domain,cluster,pods`; Admin y 1 managed `Running` y `1/1 Ready`; `Domain` con condición `Available`; el clúster `wcsites-cluster` es de tipo configurado (no dinámico) y `domainHomeSourceType` = PersistentVolume (FR-007); esquemas con prefijo `rcuSchemaPrefix` presentes en BD
- [X] T028 [US2] Crear `scripts/40-domain.ps1`: (1) reutiliza pull-secret y secret RCU de T020 (los crea si faltan); (2) crea secreto de WebLogic con `create-weblogic-credentials.sh` leyendo `secrets/`; (3) `create-pv-pvc.sh` con T025; (4) verifica permisos del volumen para uid 1000 y, si falla, aplica solución documentada (initContainer/chown o ajuste de permisos del hostPath, R-06); (5) `create-domain.sh` con T026; (6) `kubectl apply -f domain.yaml` generado y `wcs-services.yaml`; (7) espera Ready e invoca `check-domain.ps1`. Marca `[PoC]` en desviaciones
- [X] T029 [US2] Cerrar R-08 y tamaño de PV: ejecutar en la máquina, ajustar heap/requests del managed hasta arrancar estable en 32 GB y fijar el tamaño del PV/PVC del dominio y de la BD; registrar valores finales en `config/wcsites/create-domain-inputs.yaml`, `config/wcsites/create-wcsites-pv-pvc-inputs.yaml`, `config/db/10-pvc.yaml` y `docs/procedimiento.md` (incluye síntoma de falta de memoria y ajuste, edge case de spec). **Cerrado 2026-12-01**: heap 2g/4g, requests/limits 5G/7G (medido 3.2 GB Admin, 3.5 GB managed); BD 3Gi/6Gi (vivía en 3.98 GiB con limit 4Gi); PV/PVC de dominio y PVC de BD a 20Gi (medido 1.2 GB y 4.5 GB; no se amplían in situ).
- [X] T030 [US2] Documentar y verificar el escenario US2.2: reiniciar un pod del dominio (`kubectl delete pod`) y confirmar que vuelve a Ready conservando datos; añadir pasos a `docs/procedimiento.md` junto con detección de PV perdido/corrupto (edge case). **Cerrado 2026-12-01**: `wcsites-server1` Ready en 2 min 28 s, domainHome intacto (1.2 GB), check-domain PASS.
- [X] T031 [US2] Completar sección "Dominio" de `docs/procedimiento.md` con comandos, citas oficiales y marcas `[PoC]`

**Checkpoint**: US1 + US2 funcionales; check 4 PASS.

---

## Phase 5: User Story 3 - Acceso y configuración inicial de Sites (P3)

**Goal**: acceso por `localhost:<puerto>` vía Traefik y Sites inicializado con admin y contenido de prueba.

**Independent Test**: `/console` y `/sites/sitesconfigsetup` responden; login admin y contenido de prueba creado en <10 min (SC-004).

- [X] T032 [P] [US3] Crear `config/wcsites/ingress-values.yaml` para chart `ingress-per-domain` de `fmw-kubernetes` (`type: TRAEFIK`, `tls: NONSSL`, `traefik.hostname` vacío/`localhost` sin host custom, `service.type=NodePort`, puerto fijado, default doc 30305); comentario `[PoC]` (R-07)
- [X] T033 [P] [US3] Crear `scripts/verify/check-ingress.ps1 -Port`: `curl` a `http://localhost:<puerto>/console` y `/sites/sitesconfigsetup`; PASS con 200/302, FAIL con 404 de Traefik o conexión rechazada
- [X] T034 [US3] Crear `scripts/50-ingress.ps1 -Port <n>`: detecta si Rancher Desktop trae Traefik activo y decide (el de k3s vs. instalación Helm en ns `traefik` con el de k3s desactivado si hay conflicto de CRD `[PoC]`, R-07), instala Traefik con `service.type=NodePort`, instala `ingress-per-domain` con T032, invoca `check-ingress.ps1`
- [X] T035 [US3] Cerrar R-07: validar que Rancher Desktop expone el NodePort en `localhost` y que el chart acepta regla sin host; fijar puerto final en `config/wcsites/ingress-values.yaml` y documentarlo. **Cerrado 2026-12-01**: se reutiliza el Traefik de k3s (2.11.20) con `-UseK3sTraefik`; el acceso es su `hostPort` **80** en `localhost` (el NodePort 32542 del Service no es alcanzable desde Windows). Regla sin host validada. Corregidas las claves del values (`sslType`, no `tls`). Hallazgo: el initContainer `server-config-update` no aparece en el `domain.yaml` generado, asi que las claves de balanceador de los inputs no llegan al dominio (host/port vacios en `wcs_properties_bootstrap.ini`; WCS usa el host de la peticion).
- [X] T036 [US3] Crear `scripts/60-sites-config.md` (español): `sitesconfigsetup` en `/sites/sitesconfigsetup` (sin cambiar ruta sites-config), reinicio del managed (`kubectl patch cluster wcsites-cluster … replicas 0→1`, N=1), `cookieserver.validnames=JSESSIONID,sticky` para Traefik, login admin, creación de contenido de prueba; sin sitios de ejemplo; cita "Configure WebCenter Sites" (R-09)
- [X] T037 [P] [US3] Crear `scripts/verify/check-sites-config.ps1`: pide confirmación interactiva de los pasos manuales, `curl` a `/sites/` OK tras reinicio del managed, confirma contenido de prueba visible, y registra el tiempo transcurrido desde que el dominio estaba Ready hasta el contenido de prueba (SC-004 <10 min; informa PASS/FAIL del tiempo sin bloquear el check)
- [X] T038 [US3] Completar secciones "Ingress" y "Configuración de Sites" de `docs/procedimiento.md`

**Checkpoint**: US1–US3 funcionales; checks 1–6 PASS (SC-002).

---

## Phase 6: User Story 4 - Reconstrucción repetible del entorno (P3)

**Goal**: limpieza parcial/total y reconstrucción desde cero sin pasos no documentados.

**Independent Test**: limpieza total deja entorno vacío; parcial conserva BD y volúmenes; segunda instalación completa da el mismo resultado.

- [ ] T039 [US4] Cerrar R-11: decidir y documentar en `docs/procedimiento.md` la semántica de re-crear dominio tras limpieza parcial (vaciar `domainHome` + `rcu -dropRepository` / limpiar prefijo antes de `create-domain`); si no es resoluble sin criterio del usuario, parar y pedir clarificación (`/speckit-clarify`) en vez de asumir
- [X] T040 [US4] Crear `scripts/clean.ps1 -Level Partial|Total [-Force]`: **Partial** elimina `Domain`/`Cluster`, jobs de dominio, releases de ingress y su ns; conserva `db-ns`, PVC de BD y PV/PVC de dominio. **Total** (exige confirmación o `-Force`) hace helm uninstall (ingress, traefik si instalado, operador), borra namespaces, PV/PVC y datos hostPath. Al final verifica estado residual y lo informa (según T039)
- [X] T041 [P] [US4] Crear `scripts/verify/check-clean.ps1 -Level`: tras Partial confirma que no hay dominio/pods y que BD+PVC siguen; tras Total confirma cero recursos (namespaces, PV, PVC, releases Helm) del despliegue
- [X] T042 [US4] Crear `scripts/verify/check-all.ps1 [-Seed|-VerifySeed]`: ejecuta checks 1–5 en orden y devuelve PASS/FAIL global (check transversal tras reinicio, SC-003). `-Seed` inserta un registro centinela en una tabla de prueba de la BD antes del reinicio; `-VerifySeed` comprueba que sigue presente después (persistencia FR-003)
- [ ] T043 [US4] Documentar en `docs/procedimiento.md` el reinicio de equipo/WSL2 (DB antes que dominio, el operador reintenta, R-12; uso de `check-all.ps1 -Seed` / `-VerifySeed`) y el flujo de reconstrucción completa; ejecutar la limpieza total + reinstalación completa y registrar tiempo (SC-001 ≤4 h sin descargas, SC-005)

**Checkpoint**: todas las historias funcionales.

---

## Phase 7: Polish & Cross-Cutting

- [X] T044 [P] Crear `scripts/verify/check-hygiene.ps1`: `git ls-files secrets/` vacío, búsqueda de patrones de contraseña en ficheros tracked = 0 (regex a definir en el propio script, p. ej. `password\s*[:=]\s*\S+` fuera de `config/secrets.example/`), `versions.env` sin `latest`, todo fichero en `config/` con desviación contiene `[PoC]` (SC-006, SC-007)
- [X] T045 [P] Auditar `config/`, `scripts/` y `docs/procedimiento.md`: toda desviación (k3s, DB 26, dimensionado, PV local) lleva `[PoC]` + justificación + cita oficial; cada decisión R-xx pendiente quedó cerrada o registrada como clarificación
- [X] T046 Actualizar `specs/001-owcs-14c-k8s-local/research.md` (tabla "decisiones diferidas") con los valores cerrados: patch k3s, tag DB, URL RCU, puerto, heap, tamaños PV, semántica de limpieza
- [X] T047 Enmienda PATCH de la constitución con `/speckit-constitution`: cerrar `TODO(K3S_VERSION)` y `TODO(DB26_IMAGE)` con los valores de T010 y T017 (y `TODO(CERT_DB26)` con el resultado de T023), y eliminar el bloque temporal SYNC IMPACT REPORT; actualizar versión y fecha en `.specify/memory/constitution.md`
- [ ] T048 Ejecutar `quickstart.md` de principio a fin y corregir discrepancias entre comandos y scripts reales; confirmar SC-002 (6 checks PASS)
- [X] T049 [US3] Corregir el bucle de redirecciones del login (`ERR_TOO_MANY_REDIRECTS`): fijar el CAS **interno** (`wcsites.cas.internal.url`) al propio pod en el initContainer `server-config-update` (claves `oracle.wcsites.cas.hostnameLocal`/`portnumberLocal`), manteniendo el CAS público en `localhost:80`; documentar en `docs/procedimiento.md`. **Cerrado 2026-12-01**: causa raíz en el log (`CommonUtils → ConnectException localhost:80 /cas/proxyValidate` → `Ticket ST-… is already validated or CAS is not avalilable`); tras el arreglo, login + `Welcome` = 200 y `cas_stacktrace.log` vacío

---

## Dependencies & Execution Order

### Phase Dependencies

- Setup (1) → Foundational (2) → US1 (3) → US2 (4) → US3 (5) → US4 (6) → Polish (7)
- Las historias son secuenciales por dependencia técnica real: US2 requiere BD + operador (US1); US3 requiere dominio (US2); US4 requiere un entorno instalado (US1–US3).
- Se puede avanzar con ficheros [P] de una historia siguiente (YAML de inputs) mientras se valida la anterior.

### Dentro de cada historia

- Inputs/manifiestos [P] → script de fase → check → documentación.
- Tareas "Cerrar R-xx" requieren ejecución real en el equipo; no inventar valores.

### Dependencias puntuales

- BD (sin ciclo): T017 → T018 → T020 (con `-SkipRcuValidation`) → T021 (URL) → T022 → T023 (validación RCU completa). T019 debe existir antes de ejecutar T020.
- T010 → T011/T012 (versión fijada antes del check).
- T021 → T026 (URL en inputs de dominio); T020 → T028 (secrets reutilizados).
- T029 antes de dar por cerrados T015/T025 (tamaños).
- T035 antes de T034 final; T039 → T040; T047 tras T010, T017 y T023.

## Parallel Example

```text
# Setup:
T002, T003, T004, T005, T006
# US1 (tras T008):
T011, T013, T015, T016, T019
# US2:
T025, T026, T027
# US3:
T032, T033, T037
```

## Implementation Strategy

### MVP (solo US1)
1. Setup + Foundational. 2. US1 completa. 3. **Validar**: checks 1–3 PASS o fallback FR-005 documentado. El riesgo mayor (certificación DB 26) se resuelve aquí antes de invertir en el dominio.

### Entrega incremental
US1 → US2 (instancia WCS) → US3 (uso real) → US4 (reproducibilidad) → Polish. Commit y push al cerrar cada hito.

## Notes

- Sin secretos en git; `secrets/` ignorado.
- Parámetros pendientes (patch k3s, tag DB 26, puerto, heap, tamaños PV) se cierran con T010, T017, T035, T029.
- R-11 (T039) puede requerir `/speckit-clarify` antes de T040.
