# Research: WCS 14c sobre K8s local

Fuente base: doc oficial WCS 14.1.2 on Kubernetes (https://docs.oracle.com/en/middleware/webcenter/sites/14.1.2/sites-kubernetes/index.html, doc 24.4.3) y `oracle/fmw-kubernetes`. Lo no respaldado por doc Oracle = `[PoC]`.

## R-01 Distribución K8s
- **Decision**: Rancher Desktop (k3s) con K8s 1.29.x ≥1.29.1.
- **Rationale**: Oracle soporta 1.25.0+…1.29.1+; 1.29 es la más alta soportada. Constitución fija Rancher Desktop. `[PoC]`: Oracle no documenta k3s.
- **Alternatives**: kind/minikube/Docker Desktop K8s (fuera de constitución); 1.25–1.28 (más antiguas, sin ventaja).

## R-02 Pin patch k3s
- **Decision**: Rancher Desktop con k3s **`v1.29.15+k3s1`** (`kubectl version`, 2026-12-01; T010). Registrado en `config/versions.env` (`K3S_VERSION`).
- **Rationale**: la 1.29.x más reciente disponible en la instalación de Rancher Desktop; no se inventó patch. Cerrado `TODO(K3S_VERSION)`.
- **Alternatives**: fijar un patch sin verificarlo (rechazado: principio I).

## R-03 Imagen Oracle DB Free
- **Decision**: **fallback FR-005 aplicado**: `container-registry.oracle.com/database/free:23.6.0.0` (23ai Free) en `config/versions.env`. La serie 26ai se publica como `23.26.x`: el tag `23.26.4.0` es el último no-lite, pero **RCU lo rechaza** (RCU-6002/RCU-6080, prerequisito global) → FAIL registrado en `docs/procedimiento.md` y enmienda PATCH 1.0.1 de la constitución. Validación RCU con 23ai: **PASS** (esquemas temporales creados y borrados). Cerrado `TODO(DB26_IMAGE)`.
- **Rationale**: FMW 14c exige 23ai ≥ 23.4 para el repositorio; la doc de WCS solo cubre BD externa estándar. No se inventa tag.

## R-04 Operador
- **Decision**: Helm `weblogic-operator/weblogic-operator --version 4.2.9`, ns `operator-ns`, SA `operator-sa`; ns de dominio `wcsites-ns` etiquetado `weblogic-operator=enabled`.
- **Rationale**: doc oficial, sección "Install the WebLogic Kubernetes Operator". Imagen operador `4.2.9`.
- **Alternatives**: otras versiones (prohibido por constitución II).

## R-05 Base de datos y RCU
- **Decision**: DB Free como StatefulSet en `db-ns` con PVC `local-path` (20Gi); `rcuDatabaseURL` = `oracle-db.db-ns.svc.cluster.local:1521/FREEPDB1` (T021: servicio/PDB `FREEPDB1` confirmado con `v$services`). RCU lo ejecuta el job de `create-domain.sh` (esquemas STB, OPSS, IAU*, WLS, WCSITES; 8 con prefijo `WCS` verificados en T028).- **Decision**: DB Free como StatefulSet en `db-ns` con PVC `local-path` (20Gi); `rcuDatabaseURL` = `oracle-db.db-ns.svc.cluster.local:1521/FREEPDB1` (T021: servicio/PDB `FREEPDB1` confirmado con `v$services`). RCU lo ejecuta el job de `create-domain.sh` (esquemas STB, OPSS, IAU*, WLS, WCSITES; 8 con prefijo `WCS` verificados en T028).
- **Rationale**: doc oficial crea RCU dentro del job de dominio. La validación previa con pod auxiliar de la imagen WCS (`scripts/lib/rcu-validate.ps1`) detectó la incompatibilidad de 26ai antes de invertir en el dominio. Cerrado `TODO(CERT_DB26)`.
- **Alternatives**: RCU separado a mano (descartado: el job ya lo hace).

## R-06 Almacenamiento
- **Decision**: PV/PVC de dominio con `create-pv-pvc.sh` adaptado: `weblogicDomainStorageType: HOST_PATH`, ruta `/var/lib/wcsites/domain` en el nodo, tamaño **20Gi** (T029); PVC de BD `local-path` de 20Gi. Oficial exige ≥250 GB en producción.
- **Rationale**: spec FR-006/Assumptions; persistencia ante reinicios (FR-003). Ni `local-path` ni hostPath **se amplían in situ**, por eso se dimensiona con holgura.
- **Riesgo (resuelto)**: permisos del volumen para `oracle` (uid 1000) en WSL2; se corrige con un pod auxiliar que hace `chown -R 1000:0` (T028).
- **Alternatives**: NFS en WSL2 (más complejo, fiel a doc; rechazado por alcance).

## R-07 Ingress y acceso
- **Decision**: Traefik, chart `ingress-per-domain` de `fmw-kubernetes` (NONSSL, `sslType: NONSSL`). Se reutiliza el Traefik de k3s (2.11.20) con `-UseK3sTraefik`: acceso por `http://localhost:80` (hostPort del svclb); el NodePort del Service no es alcanzable desde Windows. Regla sin host: `traefik.hostname: ""` (T035).
- **Rationale**: spec clarificación 2026-12-01; constitución IV. Traefik >= 2.2.1 (2.11.20 en uso).
- **Alternatives**: NGINX (soportado, fuera de alcance), `hosts` custom (descartado por spec), Traefik por Helm en ns `traefik` (descartado: el de k3s ya sirve y evita choque de CRDs).

## R-08 Dimensionado
- **Decision**: heap `-Xms2g -Xmx4g` en Admin y Managed; `serverPodMemoryRequest/Limit` 5G/7G; 1 managed replicado y `configuredManagedServerCount: 2`; cluster `wcsites-cluster` configurado. WSL2 20 GB (host de 32 GB). BD: `requests/limits` 3Gi/6Gi (T029).
- **Rationale**: Oracle pide 2x16 GB por managed; en 32 GB no cabe `[PoC]`. Medido: Admin 3.2 GB y managed 3.5 GB en reposo; la BD vivia en 3.98 GiB con limite de 4Gi.

## R-09 Config inicial de Sites
- **Decision**: manual guiado: `/sites/sitesconfigsetup` (no cambiar ruta sites-config), reiniciar managed (`kubectl patch cluster … replicas 0→1`; la doc usa 3 → aquí N=1), `cookieserver.validnames=JSESSIONID,sticky` (Traefik), login admin y contenido de prueba. Sin sitios de ejemplo.
- **Rationale**: doc oficial "Configure WebCenter Sites"; spec FR-009.
- **Nota doc**: la doc es inconsistente sobre `configuredManagedServerCount` (5 en texto, 3 en tabla); fijar explícito en inputs.

## R-10 Proxy y registro
- **Decision**: `docker login`/`nerdctl login` a container-registry.oracle.com antes de pull; secret `imagePullSecrets` en `wcsites-ns`; proxy vía ajustes de Rancher Desktop + `HTTP(S)_PROXY/NO_PROXY` en WSL2 (incluir `.svc`, `.cluster.local`, rangos de pod/service).
- **Rationale**: constitución restricciones; FR-014. Imagen WCS debe re-etiquetarse `oracle/wcsites:14.1.2.0.0` (default de `create-domain-inputs.yaml`) o cambiar `image` en inputs; **elegido**: cambiar `image` en inputs al nombre completo del registro (menos pasos, versionado).

## R-11 Limpieza dos niveles
- **Decision**: *Parcial*: eliminar recurso `Domain`/`Cluster`, job RCU/de dominio, y namespace de ingress; conservar `db-ns`, PVC de BD y PV/PVC de dominio. *Total*: helm uninstall (ingress, traefik, operador), borrar namespaces, PV/PVC (y datos hostPath), imágenes opcionales.
- **Nota**: tras parcial, recrear dominio sobre PV existente requiere vaciar `domainHome` o fallará `create-domain` y esquemas RCU ya existentes (prefijo). Documentar: parcial + reintento = además `rcu -dropRepository` o limpiar prefijo. **Pendiente de diseño en tareas** (clarificar si "parcial" debe permitir re-crear dominio directo).

## R-12 Reinicio equipo/WSL2
- **Decision**: verificar tras reinicio que StatefulSet DB y operador levantan solos y dominio vuelve a `Ready`; check SC-003. Documentar orden/espera (DB antes que dominio; el operador reintenta).

## Resumen de decisiones diferidas (a cerrar en tareas, no inventar)
| Id | Que | Cierre |
|----|-----|--------|
| R-02 | patch k3s | T010: `v1.29.15+k3s1` |
| R-03 | tag DB | T017/T023: `23.6.0.0` (23ai Free, fallback FR-005) |
| R-05 | URL/servicio RCU | T021: `FREEPDB1`, `oracle-db.db-ns.svc.cluster.local:1521/FREEPDB1` |
| R-07 | puerto localhost | T035: 80 (Traefik de k3s reutilizado) |
| R-08 | heap/recursos/PV | T029: heap 2g/4g, servers 5G/7G, BD 3Gi/6Gi, PV y PVC 20Gi |
| R-11 | semantica re-crear tras limpieza parcial | **Pendiente** (T039, requiere decision; `/speckit-clarify`) |

## Entorno WSL2 (PoC, cerrado en T028-T035)
| Tema | Hecho |
|------|-------|
| Distro | `rancher-desktop` (Alpine). `kubectl` es un enlace al binario de k3s. |
| Paquetes | Hacen falta `bash` y `coreutils` (el `mktemp` de BusyBox no acepta plantillas con sufijo). `00-prereqs.ps1` los instala. |
| DNS | Si el resolv interno no responde, `nameserver 1.1.1.1` en `/etc/resolv.conf`; `00-prereqs.ps1` lo aplica solo si falla. |
| Helm | Necesita `KUBECONFIG` explicito (`/etc/rancher/k3s/k3s.yaml`): `Get-WslKubeConfig`. |
| PowerShell 5.1 | Borra las comillas dobles al pasar argumentos a ejecutables nativos: los helpers evitan comillas (`\"` o base64) y el SQL va con terminador `;`. |
