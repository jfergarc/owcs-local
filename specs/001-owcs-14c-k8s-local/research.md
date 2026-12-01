# Research: WCS 14c sobre K8s local

Fuente base: doc oficial WCS 14.1.2 on Kubernetes (https://docs.oracle.com/en/middleware/webcenter/sites/14.1.2/sites-kubernetes/index.html, doc 24.4.3) y `oracle/fmw-kubernetes`. Lo no respaldado por doc Oracle = `[PoC]`.

## R-01 Distribución K8s
- **Decision**: Rancher Desktop (k3s) con K8s 1.29.x ≥1.29.1.
- **Rationale**: Oracle soporta 1.25.0+…1.29.1+; 1.29 es la más alta soportada. Constitución fija Rancher Desktop. `[PoC]`: Oracle no documenta k3s.
- **Alternatives**: kind/minikube/Docker Desktop K8s (fuera de constitución); 1.25–1.28 (más antiguas, sin ventaja).

## R-02 Pin patch k3s
- **Decision**: elegir en Rancher Desktop la v1.29.x más reciente disponible (≥1.29.1) y registrarla en `config/versions.env` en la primera tarea de implementación.
- **Rationale**: lista de versiones depende de la release de Rancher Desktop instalada; no inventar patch. Cierra `TODO(K3S_VERSION)`.
- **Alternatives**: fijar ahora un patch sin verificarlo (rechazado: principio I).

## R-03 Imagen Oracle DB 26 Free
- **Decision**: imagen de `container-registry.oracle.com/database/free` con tag exacto de la serie 26 verificado en el registro al implementar; registrar en `versions.env`. Nunca `latest`.
- **Rationale**: tag no verificado en esta sesión; doc de Oracle solo cubre DB externa estándar. Cierra `TODO(DB26_IMAGE)`.
- **Alternatives**: 23ai Free / 19c = fallback FR-005 previa enmienda.
- **Riesgo**: certificación DB 26 con WCS 14.1.2 no confirmada → PoC (RCU en fase 3).

## R-04 Operador
- **Decision**: Helm `weblogic-operator/weblogic-operator --version 4.2.9`, ns `operator-ns`, SA `operator-sa`; ns de dominio `wcsites-ns` etiquetado `weblogic-operator=enabled`.
- **Rationale**: doc oficial, sección "Install the WebLogic Kubernetes Operator". Imagen operador `4.2.9`.
- **Alternatives**: otras versiones (prohibido por constitución II).

## R-05 Base de datos y RCU
- **Decision**: DB 26 Free como StatefulSet en ns propio (`db-ns`) con PVC local-path; `rcuDatabaseURL` apunta al Service DNS del clúster. RCU lo ejecuta el job de `create-domain.sh` (esquemas STB, OPSS, IAU*, WLS, WCSITES); no hay paso RCU separado.
- **Rationale**: doc oficial crea RCU dentro del job de dominio. El check "BD + esquemas" (spec FR-004) se hace por tanto: (a) BD acepta conexión y PDB/servicio correcto, (b) tras crear dominio, esquemas con prefijo existen. Si RCU falla en el job, se activa fallback.
- **Alternativa para fail-fast**: ejecutar RCU manual previo con pod auxiliar de la imagen WCS (`rcu -silent`) para detectar incompatibilidad de DB 26 antes del dominio. **Decisión**: incluirlo como paso de validación en fase 3 (cumple spec US1.3 y principio V); si no es viable con la imagen, degradar a check del job y documentar. `[PoC]`.
- **Pendiente**: nombre de servicio/PDB y formato `rcuDatabaseURL` para DB Free (`host:1521/FREEPDB1` por defecto en imágenes Free; confirmar al implementar).

## R-06 Almacenamiento
- **Decision**: StorageClass `local-path` de k3s; PV/PVC de dominio creados con `create-pv-pvc.sh` adaptado (hostPath/local-path en lugar de NFS), tamaño reducido (p.ej. 20–50 GB, a ajustar; Oracle exige ≥250 GB en producción) `[PoC]`.
- **Rationale**: spec FR-006/Assumptions; persistencia ante reinicios (FR-003).
- **Riesgo**: permisos del volumen para usuario `oracle` (uid 1000) en WSL2; verificar ownership. Si falla, initContainer/chown documentado.
- **Alternatives**: NFS en WSL2 (más complejo, fiel a doc; rechazado por alcance).

## R-07 Ingress y acceso
- **Decision**: Traefik, chart `ingress-per-domain` de `fmw-kubernetes` (NONSSL), `service.type=NodePort`. Acceso `localhost:<puerto>`: Rancher Desktop reenvía puertos NodePort/LoadBalancer a localhost; puerto concreto se fija en `ingress-values.yaml` (default doc LB 30305). Sin hostname custom: `traefik.hostname` vacío/`localhost`.
- **Rationale**: spec clarificación 2026-12-01; constitución IV. Traefik 2.2.1+.
- **Pendiente**: que el chart acepte regla sin host (o `localhost`) y que RD exponga NodePort 30305 en localhost; validar en fase 5. Si k3s trae Traefik propio (v2/v3 con CRDs distintos), preferir instalarlo por Helm en ns `traefik` y desactivar el de k3s para evitar conflictos de CRD `[PoC]`.
- **Alternatives**: NGINX (soportado, fuera de alcance), `hosts` custom (descartado por spec).

## R-08 Dimensionado
- **Decision**: Admin 4 GB (como doc); 1 Managed con heap reducido (partir de `-Xms2g -Xmx4g`, ajustar), `configuredManagedServerCount` mínimo viable (1–2), cluster `wcsites-cluster` configurado. Recursos WSL2: ≥16–20 GB para la VM (`.wslconfig`), dejando margen a Windows. DB Free limitada (sga/pga bajas por diseño).
- **Rationale**: Oracle mínimo 2×16 GB managed; en 32 GB no cabe `[PoC]`.
- **Pendiente**: valores finales de heap/requests por prueba; no son parámetro de negocio.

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
| Id | Qué | Cuándo |
|----|-----|--------|
| R-02 | patch k3s | T de cluster |
| R-03 | tag DB 26 Free | T de BD |
| R-05 | URL/servicio RCU DB Free | T de BD |
| R-07 | puerto localhost final | T de ingress |
| R-08 | heap/recursos finales | T de dominio |
| R-11 | semántica re-crear tras limpieza parcial | T de limpieza |
