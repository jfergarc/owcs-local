# Tasks: WebLogic Remote Console sobre el dominio local (feature 002)

**Input**: Design documents from `specs/002-weblogic-remote-console/`

**Prerequisites**: [plan.md](plan.md), [spec.md](spec.md), [research.md](research.md), [data-model.md](data-model.md), [contracts/](contracts/), [quickstart.md](quickstart.md)

**Tests**: no se piden tests unitarios (el repo no tiene framework de tests). La verificación es por fases: un check por fase en `scripts/verify/` con salida `PASS|FAIL <fase>: <detalle>` y exit 0/1.

**Organization**: tareas por historia de usuario (US1 P1, US2 P2, US3 P3) para que cada una sea implementable y verificable por separado.

## Format: `[ID] [P?] [Story] Descripción con ruta`

- **[P]**: puede ejecutarse en paralelo (ficheros distintos, sin dependencias pendientes)
- **[Story]**: historia de `spec.md` (US1, US2, US3)
- Cada tarea incluye la ruta exacta del fichero que toca
- Numeración: continúa la serie global del repo (001 llegó a T049) para que los IDs citados en comentarios y docs sean únicos

## Convenciones de scripts (aplican a todas las tareas de script)

- PowerShell 5.1, ejecución desde la raíz del repo; mensajes en español; `[PoC]` en toda desviación (FR-010).
- Dot-source de `scripts/lib/common.ps1`; reutilizar `Read-VersionsEnv`, `Write-CheckResult`, `Get-RenderedYaml`, `Invoke-Kubectl`, `Invoke-Wsl`, `Write-PocNote`, `Test-ChildCheck` antes de añadir lógica nueva.
- Ningún script imprime credenciales (FR-006/SC-005); esta fase no necesita autenticarse.
- Idempotencia siempre que sea posible (`kubectl apply`); ninguna tarea imprime contraseñas.
- `Get-RenderedYaml -Path -Tokens` sustituye `__CLAVE__` por `Tokens['CLAVE']` (clave **sin** guiones bajos); el helper **no** comprueba tokens restantes (common.ps1), así que **quien renderiza MUST fallar** si queda algún `__TOKEN__` (guard `-match '__[A-Z][A-Z0-9_]*__'`, como `40-domain.ps1:130`), no aplicar un parche a medias.

## Phase 1: Setup

**Purpose**: fijar la versión de la consola en la única fuente de versiones (constitución II, FR-002).

- [ ] T050 [P] Añadir `REMOTE_CONSOLE_VERSION=3.0.7` y `REMOTE_CONSOLE_TAG=v3.0.7` a `config/versions.env`, con comentario de procedencia (release `v3.0.7` del repo oficial `oracle/weblogic-remote-console`); nada de `latest`. Referencia: research.md R-05

---

## Phase 2: Foundational (bloquea las tres historias)

**Purpose**: publicar la ruta `/management` del AdminServer por el punto de entrada ya existente (`localhost:<puerto>`, 001 R-07) y dejar medido el origen real que ve Traefik. Sin esto ni la consola (US1) ni el check (US3) tienen objeto.

**⚠️ CRÍTICO**: ninguna historia puede empezar hasta cerrar esta fase. Precondición de la fase completa: `scripts\verify\check-ingress.ps1 -Port <n>` en PASS.

- [ ] T051 [P] Medir y registrar la dirección de origen que Traefik ve para peticiones del Windows anfitrión (**cierre `TODO(RCSRCIP)`**, research.md R-03): `curl.exe -i http://localhost:<Port>/console` y leer `X-Forwarded-For`; medida **no intrusiva**, sobre la ruta pública ya existente. Regla: `allowed = {127.0.0.1/32} ∪ {ip_observada/32}` (deduplicado). Registrar el valor medido en `docs/procedimiento.md`, **junto con la IP del nodo** (`kubectl get node -o jsonpath=...InternalIP`): si ambas coinciden, dejar constancia para que el bloque 2 de T059 se mida desde otro origen distinto de todos los admitidos (F4). Si la lectura no se puede interpretar, dejar solo `127.0.0.1/32` y avisar en el script (T053). Prohibido cualquier rango de red (`0.0.0.0/0`, `/24` de la LAN)
- [ ] T052 [P] Crear la plantilla `config/wcsites/remote-console.yaml` con **dos objetos** según `contracts/manifests.md` y data-model.md E3:
      - `Middleware` (`apiVersion: traefik.io/v1alpha1`, `spec.ipAllowList`), `metadata.name: __DOMAIN_UID__-remote-console-allow-local`, `metadata.namespace: __WCSITES_NS__`, `sourceRange: __ALLOWED_SOURCES__`
      - `Ingress` (`apiVersion: networking.k8s.io/v1`), `metadata.name: __DOMAIN_UID__-remote-console`, label `weblogic.resourceVersion: domain-v2`, annotation `kubernetes.io/ingress.class: 'traefik'`, annotation `traefik.ingress.kubernetes.io/router.middlewares: '__WCSITES_NS__-remote-console-allow-local@kubernetescrd,__WCSITES_NS__-custom-header@kubernetescrd'`, regla **sin `host`**, `path: /management`, `pathType: ImplementationSpecific`, backend `__DOMAIN_UID__-__ADMIN_SERVER_NAME__:__ADMIN_PORT__`
      Tokens obligatorios: `__WCSITES_NS__`, `__DOMAIN_UID__`, `__ADMIN_SERVER_NAME__`, `__ADMIN_PORT__`, `__ALLOWED_SOURCES__`. Prohibido: TLS/`sslType`, `Rewrite`/`ReplacePath`, secretos, tocar el Ingress del chart (FR-006/FR-008, contracts/manifests.md «Prohibiciones explícitas»)
- [ ] T053 Implementar `scripts/55-remote-console.ps1 -Port <n> [-ExtraSourceRange <cidr>] [-SkipOriginFilter]` según `contracts/scripts-cli.md`: comprobar la precondición (`check-ingress.ps1` en PASS, si no aborta con exit ≠0) y **leer el nombre real del Middleware del chart** (`kubectl -n wcsites-ns get middleware -o name`, p. ej. `wcsites-ns-custom-header`); si no existe, abortar con exit ≠0 (no inventar el nombre). Calcular `__ALLOWED_SOURCES__` (T051 + `-ExtraSourceRange`), renderizar con `Get-RenderedYaml -Path config\wcsites\remote-console.yaml -Tokens @{...}` (claves sin guiones bajos), **fallar si queda algún `__TOKEN__`** (guard `-match '__[A-Z][A-Z0-9_]*__'`, F1) y aplicar con `kubectl apply -f -` en `wcsites-ns`; mensajes en español con la marca `[PoC]` del filtro de origen y la lista de orígenes admitidos; termina invocando `verify\check-remote-console.ps1 -Port <n>` y propaga su exit code (esa llamada queda operativa tras T059; hasta entonces, avisar de que el check aún no existe y salir 0). Depende de T051, T052
- [ ] T054 Ejecutar `scripts\55-remote-console.ps1 -Port <n>` y cerrar **`TODO(RCPORT)`**: registrar el puerto real del punto de entrada (001 R-07: 80 con el Traefik de k3s) en `docs/procedimiento.md`; comprobar en `kubectl -n wcsites-ns get ingress,middleware` que aparecen los dos objetos con el nombre esperado, que ninguna contiene `__TOKEN__` restante (`kubectl -n wcsites-ns get ingress <uid>-remote-console -o yaml`) y que una segunda ejecución deja el mismo estado sin duplicados (FR-011). La comprobación se hace con `kubectl get`; la llamada al check de 55 **no puede dar PASS hasta T059** (avisa y sale 0). Depende de T053

**Checkpoint**: `/management/weblogic/latest/...` llega al AdminServer por `http://localhost:<n>` y ningún origen distinto de los admitidos entra. Aquí se puede validar la ruta a mano con `curl.exe -s -o NUL -w "%{http_code}\n" http://localhost:<n>/management/weblogic/latest/domainRuntime`

---

## Phase 3: User Story 1 - Administrar el dominio con la Remote Console (Priority: P1) 🎯 MVP

**Goal**: instalar la WebLogic Remote Console 3.0.7 de escritorio y conectarla al dominio `wcsitesinfra` por el punto de entrada local, con el árbol del dominio y datos reales.

**Independent Test**: en un equipo Windows con el dominio en ejecución, instalar la consola siguiendo `docs/remote-console.md` y crear una conexión contra `http://localhost:<n>` con las credenciales de `secrets\weblogic-credentials`; el árbol muestra `adminserver` y el servidor gestionado en estado `RUNNING`.

- [ ] T055 [US1] Crear `docs/remote-console.md` con el procedimiento de instalación y primera conexión (FR-005/FR-012, research.md R-06 y R-01): descarga del instalador `WebLogic-Remote-Console-3.0.7-win.exe` desde el release `v3.0.7` del repo oficial `oracle/weblogic-remote-console` (URL exacta), vía alternativa si hay proxy corporativo o no hay acceso a GitHub, instalación, creación de la conexión (**host** `localhost`, **puerto** `<n>`, sin SSL → HTTP `[PoC]`), autenticación con las credenciales de `secrets\weblogic-credentials` (indicar la ruta, nunca el valor), verificación del árbol del dominio, y comportamiento esperado con el dominio detenido o reiniciándose (cómo comprobar el estado antes de conectar: `owcs.ps1 -Action status`). Citar la versión y su procedencia (FR-002) y advertir del síntoma de versión anterior a 3.0.7 («no reconoce el dominio»)
- [ ] T056 [US1] Verificar manualmente los escenarios 1-4 de US1 con el dominio en ejecución: (a) la consola arranca y ofrece crear conexión; (b) la conexión se establece y lista los servidores con su estado; (c) navegando a configuración y monitorización se ven los datos reales de `wcsitesinfra` (no árbol vacío ni error de permiso); (d) con el dominio detenido (`owcs.ps1 -Action stop`) la consola informa de que no alcanza el servidor de administración sin colgarse. Probar además credenciales incorrectas (aviso de autenticación, sin dejar la conexión a medias). Registrar el resultado en `docs/procedimiento.md` (FR-013). Depende de T055

**Checkpoint**: US1 completa y verificable por sí sola (MVP): dominio visible y administrable desde la consola

---

## Phase 4: User Story 2 - Administración útil sin romper la gestión del operador (Priority: P2)

**Goal**: dejar explícito en la documentación qué operaciones hacer desde la consola y cuáles por los scripts del proyecto, con el comportamiento real observado al usar la vía no soportada.

**Independent Test**: con la consola conectada, editar la descripción de un servidor y confirmar → el cambio persiste tras refrescar; intentar una operación de ciclo de vida sobre un servidor gestionado → el operador la revierte o queda documentada como no soportada.

- [ ] T057 [US2] Añadir a `docs/remote-console.md` las dos listas explícitas de `research.md` R-07 (FR-009): **válidas** (consulta/edición de configuración con confirmación, estado y métricas, logs, despliegue y despliegue inverso de aplicaciones dentro del PoC) y **no válidas** (ciclo de vida de servidores y todo lo que el operador regenera: `serverStartPolicy`, réplicas, puertos, número de servidores → se hacen con `scripts\owcs.ps1` o `kubectl`), con el comportamiento observado al usar la vía no soportada y el recordatorio de que la vía JMX/T3 está fuera de alcance (el síntoma es el fallo de conexión por el punto de entrada HTTP)
- [ ] T058 [US2] Cerrar **`TODO(RCOPS)`** (research.md R-07): (a) hacer un cambio reversible (p. ej. la descripción de un servidor) y confirmar que persiste tras refrescar la consola; (b) intentar una operación de ciclo de vida sobre un servidor gestionado y registrar el efecto real (el operador revierte el cambio al reconciliar el `Domain`); (c) anotar la no persistencia de los cambios que el operador regenera como limitación conocida del PoC en `docs/remote-console.md` y en `docs/procedimiento.md` (FR-009/FR-013). Requiere la consola conectada (T056)

**Checkpoint**: US1 y US2 funcionan de forma independiente; el usuario sabe qué tocar y qué no

---

## Phase 5: User Story 3 - Verificación automática del acceso a la administración remota (Priority: P3)

**Goal**: un check de fase que detecte la regresión (ruta caída, filtro inefectivo, dominio detenido) sin abrir la consola a mano, integrado en la cadena de verificación.

**Independent Test**: con el dominio en ejecución el check devuelve `PASS remote-console: …401…` y exit 0; con el dominio detenido devuelve FAIL con detalle comprensible; desde un origen no loopback la ruta queda denegada.

- [ ] T059 [US3] Crear `scripts/verify/check-remote-console.ps1 -Port <n> [-SkipOriginFilter]` según `contracts/phase-checks.md` y data-model.md E6: **una** línea `PASS|FAIL remote-console: <detalle>` con el punto de entrada comprobado y el código obtenido, sin credenciales. Bloque 1 (sonda anónima `GET /management/weblogic/latest/domainRuntime`: 401 → PASS; 404/000/502/503/504/403/otros → FAIL con su significado, incluido 502-504 = «dominio detenido o admin no disponible»). Bloque 2 (desde WSL2 al IP del nodo: 403 → PASS, 401/2xx/3xx → FAIL «el filtro no surte efecto», 404/000 → FAIL no comprobable; `-SkipOriginFilter` lo omite con aviso `[PoC]` y detalle que indique que la exposición no se comprobó). Bloque 3 (no regresión: `/console` y `/sites/sitesconfigsetup` en 2xx/3xx, mismo criterio que `check-ingress.ps1`). Reutilizar `Invoke-Wsl`/`curl.exe` y `Write-CheckResult`. Depende de T054
- [ ] T060 [US3] Cerrar **`TODO(RC401)`** (research.md R-02): medir con `curl -i` desde `localhost` el **código exacto** de una petición **anónima** a `/management/weblogic/latest/domainRuntime` y comprobar que no hace falta `Rewrite`; si el código estable observado no es 401, ajustar el bloque 1 de `check-remote-console.ps1` a ese código documentándolo en `docs/procedimiento.md`, **sin relajar nunca** el criterio (nunca aceptar 404/000/5xx como PASS). Depende de T059
- [ ] T061 [US3] Modificar `scripts/verify/check-all.ps1` (contracts/scripts-cli.md): añadir el check 6 `check-remote-console.ps1 -Port <n>` a la lista `$checks`, después de `check-ingress.ps1`; el texto final pasa a `checks 1-6 en PASS` con `-Port` (y `checks 1-4 en PASS` sin él, manteniendo el aviso actual y sin comprobar ingress ni remote-console)
- [ ] T062 [US3] Modificar `scripts/clean.ps1` (contracts/scripts-cli.md, data-model.md E3): en el bloque común (niveles `Partial` y `Total`), **antes** de `helm uninstall $uid-ingress`, borrar el `Ingress` `$uid-remote-console` y el `Middleware` `$uid-remote-console-allow-local` de `$ns` con `--ignore-not-found`. Motivo: el Ingress referencia un middleware que crea el chart y, si se desinstala el chart antes, Traefik deja el router en error. Orden esperado: borrar nuestros objetos → `helm uninstall $uid-ingress` (existente) → resto igual que hoy. Sin cambios en `check-clean.ps1`
- [ ] T063 [US3] Verificar los escenarios 6 y 11 de `quickstart.md`: (a) dominio detenido con `owcs.ps1 -Action stop` → `check-remote-console.ps1 -Port <n>` en FAIL con detalle (502/503/504) **y** `/console` y `/sites/sitesconfigsetup` siguen en 2xx/3xx (FR-012/SC-002); (b) `clean.ps1 -Level Partial` → desaparecen el Ingress y el Middleware propios (confirmarlo con `kubectl -n wcsites-ns get ingress,middleware`) y el check pasa a FAIL por 404 (FR-011). Depende de T059, T061, T062

**Checkpoint**: la administración remota queda cubierta por el ciclo de fases (SC-002/SC-003) y la limpieza no deja restos

---

## Phase 6: Polish & Cross-Cutting

- [ ] T064 [P] Actualizar `README.md` (sección 3 «Puesta en marcha»: paso `scripts\55-remote-console.ps1 -Port <n>` tras el ingress; **sección 4 «Verificación de la entrega»: el `check-all.ps1 -Port` pasa a `checks 1-6` y el criterio SC-002 se renumera**; sección 6 «Seguridad» o «Limitaciones conocidas»: HTTP sin cifrar y filtro de origen en el punto de entrada, ambos `[PoC]`) y `CLAUDE.md` (lista de comandos: `55-remote-console.ps1`; en el apartado de arquitectura/verificación: fase 6 y «checks 1-6»)
- [ ] T065 [P] Consolidar en `docs/procedimiento.md` la sección «Administración remota (Remote Console)» con lo exigido por FR-013: versión de consola usada (3.0.7), vía de conexión (REST de administración sobre HTTP), puerto del punto de entrada, dirección de origen medida (T051), límites observados (no persistencia de lo que el operador regenera, JMX/T3 fuera de alcance) y los cierres de `TODO(RCPORT)`, `TODO(RCSRCIP)`, `TODO(RCOPS)` y `TODO(RC401)`. Sin secretos
- [ ] T066 Ejecutar `quickstart.md` de principio a fin (escenarios 1-11) y corregir cualquier discrepancia entre comandos documentados y scripts reales; incluir el escenario 9 (reiniciar Rancher Desktop/WSL2, `owcs.ps1 -Action start`, `check-all.ps1 -Port <n>` en PASS y la conexión guardada reconectando sin reconfigurar, SC-006) y el escenario 10 (`check-hygiene.ps1`: `git ls-files secrets/` vacío y cero patrones de contraseña, SC-005). Depende de T061, T063, T064, T065
- [ ] T067 Auditar `config/wcsites/remote-console.yaml`, `scripts/55-remote-console.ps1`, `scripts/verify/check-remote-console.ps1` y `docs/remote-console.md`: toda desviación (HTTP sin cifrar, filtro de origen en el punto de entrada, ejecución local) lleva `[PoC]` + justificación + cita de la fuente oficial (FR-010); **ningún script de la fase imprime credenciales (FR-006)**; ningún `__TOKEN__` sin sustituir en los objetos aplicados; ningún secreto ni contraseña versionada ni impresa. Depende de T063
- [ ] T068 Actualizar `specs/002-weblogic-remote-console/research.md` (tabla «decisiones a cerrar en implementación»): marcar cerrados `TODO(RC401)`, `TODO(RCSRCIP)`, `TODO(RCOPS)` y `TODO(RCPORT)` con los valores reales medidos. Después, commit y push a `main` (convención del proyecto: commit y push al cerrar cada hito, sin preguntar). Depende de T060, T065, T067

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (1)**: sin dependencias → T050 puede hacerse ya
- **Foundational (2)**: depende de Setup; **bloquea las tres historias** (T051, T052 en paralelo → T053 → T054)
- **US1 (3)**: depende de Foundational (ruta publicada). Es el MVP
- **US2 (4)**: depende de Foundational; su verificación práctica necesita la consola conectada (T056 de US1), pero la documentación (T057) puede escribirse antes
- **US3 (5)**: depende de Foundational; T061/T062 (integración en check-all y clean) pueden hacerse en paralelo con el resto
- **Polish (6)**: depende de las historias que se quieran cerrar (T066 exige US3; T068 exige todo lo anterior)

### Dependencias puntuales

- T050 → T053 (el script lee `REMOTE_CONSOLE_VERSION`/`REMOTE_CONSOLE_TAG` para citar la versión; no lo necesita para renderizar el manifiesto)
- T051 → T053 (lista `__ALLOWED_SOURCES__`) → T054 (publicación e idempotencia)
- T052 → T053 → T054 → T059 (el check solo tiene sentido con la ruta publicada; T054 se cierra con `kubectl get`/idempotencia, su PASS del check llega en T059) → T060
- T051 → (IP del nodo distinta de las admitidas) → T059 bloque 2 (F4)
- T059 → T061/T062/T063
- T061 → T066; T063 → T067 → T068
- T055 → T056 → T058 (la prueba de US2 necesita la consola conectada)

### Parallel Opportunities

- T050 y T052 no dependen de nada del entorno: pueden escribirse antes de tener el dominio arriba (T051 y T054 sí exigen entorno en ejecución)
- T051 y T052 son [P] entre sí (ficheros distintos)
- Con Foundational cerrado: US1 (T055) y US3 (T059) pueden avanzar en paralelo; T057 (documentación de US2) también
- T061, T062 y T064 son ediciones en ficheros distintos: paralelizables

## Parallel Example

```text
# Foundational:
T051 (medida de X-Forwarded-For)  ·  T052 (plantilla YAML)

# Tras T054 (ruta publicada), en paralelo:
T055 [US1] docs/remote-console.md  ·  T059 [US3] check-remote-console.ps1  ·  T057 [US2] listas de operaciones

# Integración y cierre:
T061 (check-all.ps1)  ·  T062 (clean.ps1)  ·  T064 (README.md + CLAUDE.md)
```

## Implementation Strategy

### MVP (solo US1)
1. Setup + Foundational (T050-T054): la ruta `/management` publicada y filtrada es el único riesgo técnico real (`TODO(RCSRCIP)`)
2. US1 (T055-T056) → **VALIDAR**: dominio visible en el árbol de la consola (SC-001, <10 min desde cero)
3. Parar y demostrar

### Entrega incremental
1. Setup + Foundational → ruta viva y filtrada
2. US1 → consola conectada (MVP)
3. US2 → operaciones válidas/no válidas documentadas y probadas
4. US3 → automación del check y limpieza
5. Polish → docs de conjunto, quickstart completo, cierres de TODOs y commit

## Notes

- [P] = ficheros distintos, sin dependencias pendientes
- Las tareas «Cerrar TODO(RCxx)» exigen **medida real** en el equipo: no inventar valores (constitución I)
- Siete tareas (T051, T054, T056, T058, T060, T063, T066) requieren el entorno de 001 en ejecución (dominio `wcsitesinfra` con `adminserver` + managed `Running/Ready`)
- Sin secretos en git: `secrets\weblogic-credentials` es la única fuente de credenciales y no se imprime (FR-006/SC-005)
- Cualquier cambio de versión de la consola exige enmienda (constitución II): reabrir T050
