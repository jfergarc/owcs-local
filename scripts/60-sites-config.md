# Configuración inicial de WebCenter Sites (pasos manuales guiados)

Fuente oficial: doc "Configure WebCenter Sites" (WebCenter Sites 14.1.2 on Kubernetes), R-09. Precondición: check `ingress` en PASS. `<puerto>` = el de `50-ingress.ps1 -Port`.

Marcar la hora de inicio (SC-004: contenido de prueba en < 10 min desde dominio Ready).

## 1. sitesconfigsetup

1. Abrir `http://localhost:<puerto>/sites/sitesconfigsetup`.
2. Completar el asistente **sin cambiar la ruta `sites-config`** (la doc oficial indica no modificarla).
3. Credenciales de administración: las de `secrets/weblogic-credentials` (no copiarlas a ningún fichero versionado).
4. Sin sitios de ejemplo (spec FR-009).

## 2. Reiniciar el managed server (N = 1)

La doc oficial reinicia 3 managed; aquí hay 1 `[PoC]`. Con el operador 4.2.9 se escala el `Cluster`:

```powershell
kubectl -n wcsites-ns patch cluster wcsitesinfra-wcsites-cluster --type merge -p '{"spec":{"replicas":0}}'
# esperar a que el pod managed desaparezca (kubectl -n wcsites-ns get pods -w)
kubectl -n wcsites-ns patch cluster wcsitesinfra-wcsites-cluster --type merge -p '{"spec":{"replicas":1}}'
```

> El nombre del recurso `Cluster` se confirma con `kubectl -n wcsites-ns get cluster` (suele ser `<domainUID>-<clusterName>`).

Esperar `1/1 Running` del managed.

## 3. Traefik y cookies de sesión

Añadir `cookieserver.validnames=JSESSIONID,sticky` en la configuración de Sites (propiedad indicada por la doc oficial para Traefik), y reiniciar el managed como en el paso 2 si el cambio lo requiere. `[PoC]` verificar la ubicación exacta de la propiedad en la doc oficial al ejecutar.

## 4. Login y contenido de prueba

1. Login de administración en Sites (`http://localhost:<puerto>/sites/`).
2. Crear contenido de prueba mínimo (un asset/página de prueba).
3. Marcar la hora de fin y calcular el tiempo transcurrido.

## 5. Verificación

```powershell
./scripts/verify/check-sites-config.ps1 -Port <puerto>
```
