# Contrato: manifiesto de la ruta de administración remota

`config/wcsites/remote-console.yaml` contiene **dos** objetos. Se renderiza con `Get-RenderedYaml -Path -Tokens` (clave sin guiones bajos) y se aplica con `kubectl apply -f -`. Invariantes obligatorios:

## Tokens (el render MUST fallar si queda alguno)

| Token | Valor | Origen |
|-------|-------|--------|
| `__WCSITES_NS__` | `config/versions.env` → `WCSITES_NS` | no inventar |
| `__DOMAIN_UID__` | `DOMAIN_UID` | no inventar |
| `__ADMIN_SERVER_NAME__` | `adminserver` (coincide con `create-domain-inputs.yaml` y con el chart) | `config/wcsites/create-domain-inputs.yaml` |
| `__ADMIN_PORT__` | `7001` (puerto no seguro del AdminServer) | `ingress-values.yaml` (`adminServerPort`) |
| `__ALLOWED_SOURCES__` | Lista separada por comas de CIDR `/32` admitidos | calculada por `55-remote-console.ps1` (R-03); **sin rangos de red** |

## Middleware

| Campo | Valor |
|-------|-------|
| `apiVersion` | `traefik.io/v1alpha1` (corresponde al Traefik 2.11.x de k3s; el mismo grupo que usa el chart) |
| `kind` | `Middleware` |
| `metadata.name` | `__DOMAIN_UID__-remote-console-allow-local` |
| `metadata.namespace` | `__WCSITES_NS__` |
| `spec.ipAllowList.sourceRange` | `__ALLOWED_SOURCES__` |
| Uso | referenciado **solo** por el Ingress de este manifiesto (FR-008: no debe afectar a `/console` ni `/sites/*`) |

## Ingress

| Campo | Valor |
|-------|-------|
| `apiVersion` | `networking.k8s.io/v1` |
| `metadata.name` | `__DOMAIN_UID__-remote-console` |
| `metadata.namespace` | `__WCSITES_NS__` |
| label | `weblogic.resourceVersion: domain-v2` (coherente con el chart) |
| annotation clase | `kubernetes.io/ingress.class: 'traefik'` (igual que el chart; k3s usa esa `IngressClass`) |
| annotation middlewares | `traefik.ingress.kubernetes.io/router.middlewares: '__WCSITES_NS__-remote-console-allow-local@kubernetescrd,__WCSITES_NS__-custom-header@kubernetescrd'` (el segundo lo crea el chart y quita `X-Forwarded-Proto`, igual que en el resto de rutas) |
| `spec.rules[0].host` | vacío (acceso por `localhost`, sin `hosts` custom — igual que el chart) |
| `spec.rules[0].http.paths[0].path` | `/management` |
| `pathType` | `ImplementationSpecific` (prefijo, como el resto del chart) |
| backend | `service.name: __DOMAIN_UID__-__ADMIN_SERVER_NAME__` (nombre real del servicio del admin, en minúsculas y con `_`→`-`), `port.number: __ADMIN_PORT__` |
| Rutas NO incluidas | Nada más: no se publica `/management`-adyacente (`/wls-exporter` ya lo publica el chart), ni `/console` (ya existe), ni rutas de la consola hosted (fuera de alcance) |

## Prohibiciones explícitas

- No usar TLS/`sslType` (HTTP sin cifrar, `[PoC]` documentado).
- No usar `Rewrite`/`ReplacePath` (el contexto `/management` del ingress es el del servidor).
- No incluir secretos, contraseñas ni tokens de autenticación en el manifiesto (FR-006).
- No aplicar el filtro de origen al Ingress del chart: el chart viene del clon de `fmw-kubernetes` y no se modifica (constitución I/III).
- No introducir un `IngressRoute` CRD: el repo ya usa `Ingress` + `Middleware` (R-04).

## Verificación del manifiesto

- `kubectl -n wcsites-ns get ingress,middleware` lista ambos objetos con el nombre esperado y sin duplicados tras aplicar dos veces (FR-011).
- `kubectl -n wcsites-ns get ingress __DOMAIN_UID__-remote-console -o yaml` no contiene ningún `__TOKEN__` restante.
