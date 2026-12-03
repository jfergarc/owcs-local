# Feature Specification: WebLogic Remote Console sobre el dominio local

**Feature Branch**: `002-weblogic-remote-console` (sin rama git creada; no hay hook `before_specify`)

**Created**: 2026-12-03

**Status**: Draft

**Input**: User description: "Quiero poder usar la consola de WebLogic tal y como indica este repo. https://github.com/oracle/weblogic-remote-console/releases"

## Clarifications

### Session 2026-12-03

- Q: El repo publica app de escritorio y versión "hosted" (WAR en el AdminServer). ¿Cuál se quiere? → A: App de **escritorio** (`WebLogic-Remote-Console-<version>-win.exe`); la versión hosted (WAR) queda fuera de alcance.
- Q: ¿Cómo debe alcanzarse el servidor de administración desde Windows? → A: Por el **ingress ya existente en `localhost:<puerto>`** (mismo punto de entrada que `/console` y `/sites/sitesconfigsetup`), no por `kubectl port-forward`.
- Q: ¿Por qué vía debe conectarse la consola al dominio: la API REST de administración sobre HTTP, o la interfaz JMX/T3? → A: **REST de administración sobre HTTP**; JMX/T3 queda fuera de alcance (un punto de entrada HTTP no puede publicarlo).
- Q: ¿Cómo se debe garantizar que la administración remota solo sea alcanzable desde el equipo local (FR-004)? → A: Con un **filtro de origen en el punto de entrada que solo admita `127.0.0.1`** aplicado a la ruta de administración (no basta con confiar en el firewall del equipo anfitrión).
- Q: ¿Qué debe comprobar exactamente el check de la fase para dar PASS sobre la administración remota? → A: **Sondeo sin credenciales**: PASS si la ruta responde exigiendo autenticación (401) y FAIL ante ruta ausente (404), conexión rechazada (000) o error del servidor (5xx).
- Q: ¿Qué versión de la consola se fija como definitiva en la fuente única de versiones? → A: **`v3.0.7`** (la referencia ya citada), sin comprobar novedades durante la implementación.
- Q: FR-004 exige admitir solo `127.0.0.1`, pero la medida de R-03 puede mostrar que el tráfico del Windows anfitrión llega a Traefik con otra dirección (la del enlace host↔WSL2). ¿Se admite? → A: Sí, `[PoC]`: se admite además la **única** dirección del propio equipo observada en `X-Forwarded-For`; nunca un rango de red, y cualquier otro origen sigue siendo fallo de la fase.

## Contexto

WebLogic Server 14.1.2 ya **no incluye** la consola de administración clásica: `http://localhost/console` solo redirige a una página informativa. Oracle sustituye esa consola por **WebLogic Remote Console**, una aplicación que se conecta al dominio por la interfaz de administración remota. Sin ella, el dominio de este PoC no es administrable gráficamente.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Administrar el dominio con la Remote Console (Priority: P1)

Como analista/arquitecto del proyecto, quiero instalar la WebLogic Remote Console en mi equipo Windows y conectarla al dominio `wcsitesinfra` en ejecución a través del punto de entrada local ya publicado, para inspeccionar y administrar el dominio sin depender de la consola clásica (que ya no existe en esta versión).

**Why this priority**: Es el objetivo de la petición y el único camino soportado para administrar gráficamente el dominio en WLS 14.1.2. El resto de historias solo aportan valor si esta funciona.

**Independent Test**: Se instala la consola en un equipo Windows y, con el dominio en ejecución, se crea una conexión contra el punto de entrada local usando las credenciales del administrador; la consola muestra el árbol del dominio con `adminserver` y el servidor gestionado en estado en ejecución.

**Acceptance Scenarios**:

1. **Given** un equipo Windows con el dominio en ejecución y la versión de consola fijada descargada del repositorio oficial, **When** el usuario instala la consola, **Then** la aplicación arranca y ofrece crear una conexión a un dominio.
2. **Given** la consola instalada y el punto de entrada local publicado, **When** el usuario crea una conexión con la URL local y las credenciales del administrador de dominio, **Then** la conexión se establece y la consola lista los servidores del dominio con su estado.
3. **Given** una conexión establecida, **When** el usuario navega a la configuración y a la monitorización del dominio, **Then** ve los datos reales del dominio `wcsitesinfra` (no un árbol vacío ni un error de permiso).
4. **Given** el dominio detenido, **When** el usuario intenta conectar, **Then** la consola informa de que no puede alcanzar el servidor de administración, sin colgarse ni mostrar un error ilegible.

---

### User Story 2 - Administración útil sin romper la gestión del operador (Priority: P2)

Como analista/arquitecto, quiero usar la consola para las tareas de administración que aportan valor en un PoC (consultar y cambiar configuración con confirmación explícita, ver estado y métricas, desplegar y desplegar-aplicaciones, ver logs), sabiendo qué operaciones están reservadas al operador, para no dejar el dominio en un estado que el operador deshaga o que lo rompa.

**Why this priority**: Evita que la consola se use de forma que entre en conflicto con la gestión del ciclo de vida del dominio por el operador de WebLogic; es requisito para que la consola sea segura de usar, no solo accesible.

**Independent Test**: Con la consola conectada se realiza un cambio de configuración reversible (por ejemplo, editar la descripción de un servidor) y se confirma; el cambio sobrevive a un refresco de la consola. Después se intenta una operación de ciclo de vida sobre un servidor gestionado y se comprueba que el operador la revierte o que está documentada como no soportada.

**Acceptance Scenarios**:

1. **Given** una conexión establecida, **When** el usuario edita un valor de configuración y confirma el cambio, **Then** el cambio queda aplicado y visible tras refrescar.
2. **Given** un cambio de configuración sin confirmar, **When** el usuario lo descarta, **Then** el dominio queda intacto.
3. **Given** un cambio en datos de configuración que el operador regenera (por ejemplo, puertos o número de servidores), **When** el usuario lo confirma, **Then** el resultado se documenta como no persistente y la operación válida se identifica en la documentación.
4. **Given** la documentación del procedimiento, **When** el usuario busca qué operaciones hacer desde la consola y cuáles por los scripts del proyecto, **Then** encuentra una lista explícita de ambas.

---

### User Story 3 - Verificación automática del acceso a la administración remota (Priority: P3)

Como miembro del equipo, quiero un check de fase que compruebe automáticamente que la administración remota es alcanzable desde Windows a través del punto de entrada local, para detectar la regresión (por ejemplo, tras un cambio de ingress o un reinicio del entorno) sin abrir la consola a mano.

**Why this priority**: Convierte la funcionalidad en algo verificable dentro del ciclo de fases del proyecto, pero no aporta valor hasta que la conexión manual (P1) existe.

**Independent Test**: Con el dominio en ejecución se ejecuta el check de la fase y devuelve un resultado de éxito; con el dominio detenido devuelve fallo con un detalle comprensible.

**Acceptance Scenarios**:

1. **Given** el dominio en ejecución y el punto de entrada publicado, **When** se ejecuta el check de la fase, **Then** devuelve éxito con el detalle del punto de entrada comprobado y de la respuesta obtenida (ruta viva exigiendo autenticación).
2. **Given** el dominio detenido, **When** se ejecuta el check, **Then** devuelve fallo indicando que la administración remota no responde.
3. **Given** el check ejecutado, **When** se consultan las rutas ya existentes (`/console`, `/sites/sitesconfigsetup`), **Then** siguen respondiendo igual que antes del cambio.
4. **Given** la ruta de administración publicada, **When** se consulta desde un origen distinto de `127.0.0.1`, **Then** el punto de entrada la rechaza y no llega ninguna respuesta del dominio.

---

### Edge Cases

- El dominio está parado (`owcs.ps1 stop`) o el pod del servidor de administración está reiniciándose → la consola no conecta; el mensaje debe ser claro y el procedimiento debe indicar cómo comprobar el estado antes de conectar.
- El usuario introduce credenciales incorrectas → la consola rechaza la conexión con un aviso de autenticación, sin dejar la conexión a medias ni bloquear posteriores intentos.
- El equipo está tras proxy corporativo o sin acceso a GitHub → la descarga del instalador falla; el procedimiento documenta cómo obtener el instalador por otra vía y qué versión exacta se espera.
- La versión de consola instalada es anterior a la que dio soporte a esta versión del servidor → el procedimiento fija la versión mínima y advierte del síntoma (la consola no reconoce el dominio o falla al leer la configuración).
- La ruta de administración remota queda expuesta más allá de `localhost` → el punto de entrada debe rechazar cualquier origen distinto de las direcciones **del propio equipo** (loopback y, `[PoC]`, la del enlace host↔WSL2 medida en R-03); cualquier otro origen (la red, otro equipo) es fallo de la fase: si el filtro no surte efecto (el origen real se pierde por el camino), el dominio queda administrable desde la red y debe tratarse como fallo de la fase, no como limitación documentada.
- El filtro de origen bloquea también al propio usuario → la comprobación debe confirmar que `localhost` sigue pasando y que la ruta pública (`/console`, `/sites/sitesconfigsetup`) no se ve afectada por el filtro.
- La consola se configura por JMX/T3 (fuera de alcance) → el síntoma es un fallo de conexión por el punto de entrada HTTP; el procedimiento debe indicar la vía soportada.
- El entorno se reinicia (Rancher Desktop/WSL2) → tras recuperar el dominio, la conexión guardada debe seguir sirviendo sin reconfigurarla.
- Un cambio hecho desde la consola no sobrevive a un reinicio del dominio → debe documentarse como limitación conocida del PoC.
- La consola se conecta por HTTP sin cifrar → aceptable solo en este entorno local; debe quedar marcado como desviación.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: El sistema MUST permitir administrar el dominio `wcsitesinfra` con la WebLogic Remote Console en su versión de escritorio para Windows, descargada del repositorio oficial de Oracle.
- **FR-002**: La versión de la consola MUST fijarse explícitamente en la única fuente de versiones del proyecto y MUST NOT usarse una referencia flotante; la documentación MUST citar la versión y su procedencia oficial. Versión fijada: **`3.0.7`** (instalador de escritorio para Windows `WebLogic-Remote-Console-3.0.7-win.exe`).
- **FR-003**: El sistema MUST publicar la interfaz de administración remota del servidor de administración a través del punto de entrada local ya usado por el resto del entorno (`localhost:<puerto>`), sin exigir nombres de host personalizados ni modificar el fichero `hosts`. La vía de conexión MUST ser la API REST de administración sobre HTTP; JMX/T3 queda fuera de alcance.
- **FR-004**: La ruta de administración remota MUST quedar accesible únicamente desde el equipo local: el punto de entrada MUST rechazar el acceso procedente de cualquier origen distinto de `127.0.0.1` y, `[PoC]` solo si la medida de R-03 lo exige, de la única dirección del enlace host↔WSL2 de este mismo equipo (deducida de `X-Forwarded-For`; nunca un rango de red, nunca un origen ajeno al equipo), sin depender solo del firewall del equipo anfitrión, y MUST NOT quedar expuesta a la red.
- **FR-005**: El sistema MUST dejar operativo el procedimiento documentado de instalación y primera conexión (obtención del instalador, instalación, creación de la conexión, verificación), en español.
- **FR-006**: Las credenciales necesarias MUST tomarse de la gestión de secretos existente del proyecto y MUST NOT imprimirse ni incorporarse al repositorio.
- **FR-007**: El sistema MUST proporcionar un check de la fase con salida `PASS|FAIL <fase>: <detalle>` que verifique que la administración remota responde a través del punto de entrada local, y que falle de forma explícita cuando el dominio está detenido. El check MUST basarse en un sondeo **sin credenciales**: PASS si la ruta de administración responde exigiendo autenticación (401), FAIL ante ruta ausente (404), conexión rechazada (000) o error del servidor (5xx).
- **FR-008**: El sistema MUST NOT degradar las rutas y funcionalidades ya existentes del entorno (ingress, `/console`, `/sites/sitesconfigsetup`, login de Sites) tras publicar la administración remota.
- **FR-009**: La documentación MUST indicar qué operaciones de administración son válidas desde la consola y cuáles deben realizarse con los scripts del proyecto (ciclo de vida de servidores y cambios regenerados por el operador), incluyendo el comportamiento observado al usar la vía no soportada.
- **FR-010**: Toda desviación respecto a la documentación oficial de Oracle (por ejemplo, uso de HTTP sin cifrar, dimensión reducida, ejecución local) MUST marcarse `[PoC]` con justificación y cita de la fuente oficial empleada.
- **FR-011**: Los componentes añadidos MUST ser idempotentes: repetir los pasos MUST dejar el entorno en el mismo estado, sin duplicar recursos ni rutas.
- **FR-012**: El procedimiento MUST contemplar el escenario de dominio detenido o reiniciado, indicando cómo comprobar el estado y qué esperar.
- **FR-013**: El registro de compatibilidad y hallazgos del proyecto MUST actualizarse con la versión de consola utilizada, la vía de conexión y los límites observados.

### Key Entities

- **Consola remota de WebLogic**: aplicación de escritorio instalada en el equipo Windows del usuario; versión fijada; se conecta al dominio por la interfaz de administración remota.
- **Conexión de consola**: configuración guardada en la consola (punto de entrada, credenciales, preferencias) que permite reconectar sin reconfigurar.
- **Punto de entrada local**: dirección `localhost:<puerto>` publicada por el ingress del entorno; único punto de acceso desde Windows para consola, Sites y administración remota.
- **Interfaz de administración remota**: API REST de administración del servidor de administración (sobre HTTP) a la que la consola se conecta; alternativa JMX/T3 descartada; su disponibilidad depende de que el dominio esté en ejecución.
- **Credenciales de administrador de dominio**: usuario y contraseña del administrador; gestionadas fuera de git y compartidas con el resto del procedimiento.
- **Check de fase**: comprobación automática con resultado `PASS|FAIL` que verifica la accesibilidad de la administración remota.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Una persona con el entorno en ejecución pasa de no tener la consola a un dominio visible en su árbol en menos de 10 minutos, siguiendo solo la documentación.
- **SC-002**: Con el dominio en ejecución, el check de la fase devuelve éxito en el 100% de las ejecuciones; con el dominio detenido, devuelve fallo en el 100% de las ejecuciones.
- **SC-003**: Los checks 1-5 de `check-all.ps1 -Port <n>` (clúster, operador, BD + esquemas, dominio, ingress) siguen en PASS al 100% tras publicar la administración remota, y las rutas públicas (`/console`, `/sites/sitesconfigsetup` y el login de Sites) siguen respondiendo igual (cero regresiones).
- **SC-004**: El 100% de las operaciones de administración listadas como válidas en la documentación se completan con éxito desde la consola en una sesión de prueba; ninguna operación listada como no soportada deja el dominio en estado no recuperable.
- **SC-005**: Cero secretos o credenciales presentes en el repositorio y cero apariciones de contraseñas en la salida de los scripts tras el cambio.
- **SC-006**: La conexión guardada sigue funcionando tras reiniciar el entorno (Rancher Desktop/WSL2) y recuperar el dominio, sin tocar la configuración de la consola.

## Assumptions

- La consola se usa en su variante de **escritorio para Windows**; la variante "hosted" (aplicación web desplegada en el servidor de administración) queda fuera de alcance por decisión de la clarificación del 2026-12-03.
- Versión **fijada** por clarificación del 2026-12-03: `3.0.7` (publicada el 2026-11-12), que declara soporte para WebLogic Server 14.1.2; no se comprueban releases posteriores durante la implementación.
- El instalador de Windows (`WebLogic-Remote-Console-<version>-win.exe`) se obtiene del repositorio oficial de Oracle; se asume permiso para instalar software en el equipo del usuario.
- La conexión se hace por HTTP sin cifrar y por la API REST de administración porque el entorno es local y de un solo usuario; se marca `[PoC]`. La restricción de origen se aplica en el punto de entrada, no en el dominio (el flujo interno del clúster no se toca): `127.0.0.1/32` y, `[PoC]`, la única dirección del enlace host↔WSL2 medida en el propio equipo (R-03).
- El dominio sigue siendo el de este PoC (un servidor de administración y un servidor gestionado, gestionado por el operador de WebLogic); no se cambia el dominio para habilitar la consola.
- El usuario conoce las credenciales del administrador de dominio y estas están disponibles en la gestión de secretos del proyecto.
- Uso exclusivo local para pruebas de viabilidad: sin alta disponibilidad, sin requisitos de seguridad de producción y sin exponer la administración fuera del equipo.
- Quedan fuera de alcance: la consola clásica (no existe en esta versión), la variante hosted, la conexión por JMX/T3, `kubectl port-forward` como vía de acceso, y el acceso a la administración desde otros equipos de la red.
