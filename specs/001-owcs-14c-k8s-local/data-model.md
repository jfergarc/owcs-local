# Data Model: entidades de despliegue

No hay datos de aplicación propios; se modelan los recursos/configuración que el procedimiento crea y versiona.

## Entidades

| Entidad | Atributos clave | Origen / ubicación | Reglas |
|---------|-----------------|--------------------|--------|
| Versiones | `K3S_VERSION`, `OPERATOR_VERSION=4.2.9`, `WCS_IMAGE_TAG=14.1.2.0.0`, `DB_IMAGE_TAG`, `HELM_MIN=3.10.2` | `config/versions.env` | Sin `latest`; K8s ∈ [1.25,1.29]; cambio = enmienda |
| Clúster local | nombre nodo, versión K8s, CPU/RAM WSL2 | Rancher Desktop | `kubectl get nodes` Ready |
| Operador | ns `operator-ns`, SA `operator-sa`, release Helm | `scripts/20-operator.ps1` | Activo antes de crear dominio; watch ns `wcsites-ns` |
| BD Oracle 26 Free | ns `db-ns`, StatefulSet, Service, PVC, servicio/PDB | `config/db/` | Imagen fijada; PVC persistente (FR-003) |
| Credenciales | admin dominio, RCU (user, pwd, sys user/pwd), pull-secret registro | `secrets/` (ignorado) + `config/secrets.example/` | Nunca en git; secretos K8s por scripts oficiales |
| PV/PVC dominio | `wcsitesinfra-domain-pv/pvc`, StorageClass local-path, tamaño reducido | `create-wcsites-pv-pvc-inputs.yaml` | Dominio fuera de imagen (Domain on PV) |
| Esquemas RCU | prefijo `rcuSchemaPrefix`; STB, OPSS, IAU, IAU_APPEND, IAU_VIEWER, WLS, WCSITES | creados por job de dominio (+ validación previa) | Existen antes de arrancar servidores |
| Dominio WCS | `wcsitesinfra`, ns `wcsites-ns`, Admin 7001, cluster `wcsites-cluster`, managed 7103, N managed = 1 | `create-domain-inputs.yaml` → `domain.yaml` generado | Cluster configurado; `configuredManagedServerCount` explícito |
| Ingress | release `wcsitesinfra-ingress`, Traefik NONSSL, NodePort → `localhost:<puerto>` | `ingress-values.yaml` | Sin host custom |
| Config Sites | `sitesconfigsetup` hecho, `cookieserver.validnames`, usuario admin, contenido de prueba | manual guiado | Sin sitios de ejemplo |

## Relaciones

Versiones → (parametrizan) Clúster, Operador, BD, Dominio.
Clúster ⊃ Operador, BD, Dominio, Ingress.
BD ← Esquemas RCU ← Dominio (job de creación).
Credenciales → BD (sys), Esquemas, Dominio, Pull de imágenes.
PV/PVC → Dominio.

## Estados del entorno (transiciones)

```
Vacío → Clúster listo → Operador activo → BD lista → Esquemas validados
      → Dominio Ready → Acceso HTTP → Sites configurado
Sites configurado --limpieza parcial--> BD lista (dominio eliminado, BD y PV conservados)
cualquier estado  --limpieza total----> Vacío (incl. volúmenes y datos)
```

Regla: solo se avanza si el check de la fase pasa (FR-012); estado "Fallido(fase)" exige resolver o documentar.

## Validaciones

- `versions.env` sin cadena `latest`.
- `git` no contiene ficheros de `secrets/` ni valores de contraseñas (SC-006).
- Toda desviación en inputs/manifiestos lleva comentario `[PoC]` con cita (SC-007).
