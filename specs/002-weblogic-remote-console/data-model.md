# Data Model: WebLogic Remote Console sobre el dominio local

La feature no añade datos persistidos: modela **recursos publicados** (K8s/versiones) y **comprobaciones**. Cada entidad del spec se concreta en un artefacto verificable del repo.

## E1. Punto de entrada local

| Campo | Valor |
|-------|-------|
| Dirección | `http://localhost:<puerto>` (`<puerto>` = el de `50-ingress.ps1 -Port`; 80 con el Traefik de k3s, 001 R-07) |
| Implementación | Traefik de k3s 2.11.x + hostPort del svclb `[PoC]` |
| Rutas preexistentes | `/console`, `/em`, `/wls-exporter`, `/weblogic`, `/sites`, `/cas` (chart `ingress-per-domain`) |
| Ruta añadida | `/management` → servicio del AdminServer de `wcsitesinfra` |
| Invariantes | Único punto de acceso desde Windows; sin `hosts`, sin TLS, sin `port-forward`; las rutas preexistentes MUST seguir respondiendo igual (FR-003, FR-008) |

## E2. Interfaz de administración remota

| Campo | Valor |
|-------|-------|
| Vía | API REST de administración de WebLogic sobre HTTP `[PoC]` (JMX/T3 fuera de alcance) |
| Prefijo | `/management/weblogic/latest/...` |
| Backend | `wcsitesinfra-adminserver:7001` (puerto de administración no seguro) |
| Sonda del check | `GET /management/weblogic/latest/domainRuntime`, **sin credenciales** |
| Estados | `viva-exige-auth` (401) · `ausente` (404: Ingress/Traefik sin ruta) · `sin-conexion` (000: Traefik/RD caídos) · `sin-endpoints` (502/503/504: dominio detenido o admin no listo) · `inesperada` (2xx/3xx/otros) |
| Invariante | Solo es alcanzable desde el origen admitido por el filtro (FR-004) |

## E3. Ruta publicada (objetos K8s nuevos)

| Objeto | Nombre | Namespace | Campos clave |
|--------|--------|-----------|--------------|
| `Middleware` (`traefik.io/v1alpha1`, `IPAllowList`) | `wcsitesinfra-remote-console-allow-local` | `wcsites-ns` | `sourceRange`: `127.0.0.1/32` (+ dirección medida del enlace host↔WSL2 si la medida lo exige, R-03) |
| `Ingress` (`networking.k8s.io/v1`) | `wcsitesinfra-remote-console` | `wcsites-ns` | `ingressClassName`/annotation `traefik`; regla sin `host`; `path: /management`; backend `wcsitesinfra-adminserver:7001`; annotations de middlewares encadenados: `<ns>-remote-console-allow-local@kubernetescrd`, `<ns>-custom-header@kubernetescrd` |

Reglas de validación:
- Plantilla con tokens `__WCSITES_NS__`, `__DOMAIN_UID__`, `__ADMIN_SERVER_NAME__`, `__ADMIN_PORT__`, `__ALLOWED_SOURCES__`; el render MUST fallar si queda algún `__TOKEN__` (convención `Get-RenderedYaml`).
- Repetir la aplicación MUST dejar el mismo estado (mismo nombre, `kubectl apply`), sin duplicar objetos (FR-011).
- El filtro MUST aplicarse **solo** a esta ruta: el middleware se referencia únicamente desde este Ingress (FR-008).
- Ningún secreto en el manifiesto (FR-006).

Transiciones de estado: `ausente` → (55-remote-console.ps1) → `publicada` → (clean Partial/Total) → `ausente`. La publicación es idempotente; el borrado MUST eliminar ambos objetos (el Ingress referencia un middleware del chart, que `clean` desinstala).

## E4. Consola remota de WebLogic

| Campo | Valor |
|-------|-------|
| Variante | Escritorio para Windows (la *hosted* queda fuera de alcance) |
| Versión | **3.0.7** (`REMOTE_CONSOLE_VERSION`), tag `v3.0.7` (`REMOTE_CONSOLE_TAG`), instalador `WebLogic-Remote-Console-3.0.7-win.exe` |
| Origen | Release del repositorio oficial de Oracle (documentado con URL y alternativa si hay proxy) |
| Invariante | Versión fijada y citada en la documentación (FR-002); versión anterior = síntoma documentado (no reconoce el dominio) |
| Fuera de alcance | Variante hosted, JMX/T3, instalación automatizada |

## E5. Conexión de consola

| Campo | Valor |
|-------|-------|
| Dónde vive | En la propia consola, en el equipo Windows (nada en el repo) |
| Contenido | Punto de entrada (`localhost:<puerto>`), credenciales del administrador, preferencias |
| Invariante | Reconecta sin reconfigurar tras reiniciar el entorno (SC-006); las credenciales MUST salir de `secrets/weblogic-credentials` y MUST NOT imprimirse ni versionarse (FR-006/SC-005) |
| Estados | `sin-configurar` · `conectada` (árbol con `adminserver` + servidor gestionado `RUNNING`) · `sin-alcanzar` (dominio detenido: mensaje claro, sin bloqueo) · `credenciales-rechazadas` |

## E6. Check de fase (`check-remote-console.ps1`)

| Campo | Valor |
|-------|-------|
| Salida | Una línea `PASS|FAIL remote-console: <detalle>`; exit 0/1 |
| Bloque 1 (ruta viva) | 401 → OK; 404/000/5xx/otros → FAIL con el código y su significado |
| Bloque 2 (filtro de origen) | Desde origen no loopback (IP del nodo, vía WSL2): 403 → OK; 401/2xx/3xx → FAIL «el filtro no surte efecto»; 000 → FAIL (no comprobable) |
| Bloque 3 (no regresión) | `/console` y `/sites/sitesconfigsetup` en 2xx/3xx → OK (FR-008) |
| Detalle | MUST incluir el punto de entrada comprobado y el código obtenido; MUST NOT contener credenciales |
| Parámetros | `-Port <n>` (obligatorio), `-SkipOriginFilter` (solo para diagnóstico manual, avisa `[PoC]`) |

## Trazabilidad FR ↔ artefacto

| FR | Artefacto |
|----|-----------|
| FR-001/FR-002 | `config/versions.env`, `docs/remote-console.md` (E4) |
| FR-003 | `config/wcsites/remote-console.yaml` ruta `/management` (E1/E3) |
| FR-004 | `Middleware IPAllowList` + bloque 2 del check (E3/E6) |
| FR-005/FR-012 | `docs/remote-console.md`, `quickstart.md` (E4/E5) |
| FR-006/SC-005 | `secrets/` + `check-hygiene.ps1` (E5/E6) |
| FR-007 | `check-remote-console.ps1` (E6) |
| FR-008 | Bloque 3 del check + `check-all.ps1` (E1/E6) |
| FR-009/FR-013 | `docs/remote-console.md` + `docs/procedimiento.md` (R-07) |
| FR-010 | `[PoC]` en manifiesto, script y docs (E2/E3) |
| FR-011 | `kubectl apply` idempotente (E3) |
