# Feature Specification: Instalación local de WebCenter Sites 14c sobre Kubernetes con Oracle DB 26

**Feature Branch**: `001-owcs-14c-k8s-local` (sin rama git creada; no hay hook `before_specify`)

**Created**: 2026-11-30

**Status**: Draft

**Input**: User description: "instalar WebCenter Sites 14c en local sobre Kubernetes con Oracle DB 26"

## Clarifications

### Session 2026-12-01

- Q: ¿Cómo debe acceder el usuario a consolas y Sites desde el navegador del equipo local? → A: Ingress Traefik con puerto local (`localhost:<puerto>`), sin nombre de host personalizado ni cambios en `hosts`
- Q: ¿Qué debe borrar el procedimiento de limpieza respecto a los datos persistentes (base de datos y volumen del dominio)? → A: Dos niveles: "parcial" (borra dominio/pods, conserva BD y volúmenes) y "total" (borra todo, incluidos volúmenes y datos)
- Q: ¿Cuánto tiempo máximo debe tardar la instalación completa de principio a fin, sin contar descargas de imágenes? → A: Hasta 4 horas
- Q: ¿Qué debe ocurrir con los datos de la base de datos Oracle si su pod se reinicia o se reinicia el equipo? → A: La BD usa volumen persistente local; datos y esquemas sobreviven a reinicios de pod y de equipo
- Q: ¿Qué configuración inicial de Sites debe considerarse completada para dar por buena la fase final? → A: Completar `sitesconfigsetup`, iniciar sesión como administrador y crear un contenido de prueba (sin sitios de ejemplo)

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Plataforma base local lista (Priority: P1)

Como analista/arquitecto del proyecto, quiero un clúster Kubernetes local operativo con el operador de WebLogic y una base de datos Oracle 26 con los esquemas de repositorio creados, para disponer de la base sobre la que desplegar WebCenter Sites.

**Why this priority**: Sin clúster, operador y base de datos con esquemas, nada más puede desplegarse. Es además el punto de mayor riesgo (certificación de DB 26 no confirmada), por lo que validarlo primero evita trabajo en vano.

**Independent Test**: Se verifica por sí sola comprobando que el clúster responde, el operador está activo, la base de datos acepta conexiones y los esquemas de repositorio se crean sin errores.

**Acceptance Scenarios**:

1. **Given** un equipo Windows con los requisitos de recursos y acceso a internet/proxy, **When** se ejecutan los pasos documentados de preparación del clúster, **Then** el clúster local queda en estado listo con la versión de Kubernetes fijada.
2. **Given** el clúster listo, **When** se despliega el operador en la versión fijada, **Then** el operador queda activo y listo para gestionar dominios.
3. **Given** la base de datos Oracle 26 en ejecución dentro del clúster, **When** se crean los esquemas de repositorio requeridos por WebCenter Sites, **Then** la creación finaliza con éxito, o falla con un error documentado que activa el plan de contingencia (otra versión de BD, previa enmienda).

---

### User Story 2 - Dominio de WebCenter Sites en ejecución (Priority: P2)

Como analista/arquitecto, quiero crear el dominio de WebCenter Sites 14c sobre el clúster, para tener la aplicación arrancada con sus componentes (servidor de administración y servidor gestionado) en estado listo.

**Why this priority**: Es el núcleo de la entrega: entrega la instancia WCS funcional. Depende de la plataforma base (P1).

**Independent Test**: Con la plataforma base lista, se crea el dominio y se comprueba que todos los pods del dominio alcanzan estado en ejecución y listo.

**Acceptance Scenarios**:

1. **Given** la plataforma base validada y las credenciales requeridas creadas fuera de git, **When** se crea el dominio con las entradas versionadas, **Then** el servidor de administración y el servidor gestionado quedan en ejecución y listos.
2. **Given** el dominio creado, **When** se reinicia un pod del dominio, **Then** el pod vuelve a estado listo conservando la configuración y los datos del dominio.

---

### User Story 3 - Acceso y configuración inicial de Sites (Priority: P3)

Como usuario del equipo, quiero acceder desde el navegador del equipo local a las consolas y a la aplicación Sites y completar la configuración inicial, para poder empezar a usar el CMS en pruebas de viabilidad.

**Why this priority**: Convierte el despliegue técnico en algo utilizable; depende del dominio (P2).

**Independent Test**: Con el dominio listo, se accede por navegador a la consola de administración y a la página de configuración inicial de Sites, y se completa dicha configuración.

**Acceptance Scenarios**:

1. **Given** el dominio listo, **When** el usuario abre la URL `localhost:<puerto>` publicada por el ingress, **Then** obtiene respuesta HTTP de la aplicación.
2. **Given** acceso a la página de configuración inicial de Sites, **When** el usuario completa la configuración, **Then** Sites queda inicializado y se puede iniciar sesión con el usuario administrador.

---

### User Story 4 - Reconstrucción repetible del entorno (Priority: P3)

Como miembro del equipo, quiero poder destruir y volver a crear el entorno completo desde cero siguiendo comandos documentados, para disponer de un entorno desechable y reproducible.

**Why this priority**: Refuerza la reproducibilidad exigida por la constitución, pero no bloquea la primera instalación.

**Independent Test**: Se elimina el entorno y se repite el procedimiento documentado de principio a fin, obteniendo el mismo resultado.

**Acceptance Scenarios**:

1. **Given** un entorno instalado, **When** se ejecuta la limpieza "total" documentada, **Then** no quedan recursos del despliegue en el equipo ni en el clúster (incluidos volúmenes y datos de BD).
2. **Given** un entorno instalado, **When** se ejecuta la limpieza "parcial" documentada, **Then** se eliminan el dominio y sus pods, y se conservan la base de datos y los volúmenes persistentes.
3. **Given** un equipo limpio con los requisitos previos, **When** se sigue el procedimiento completo documentado, **Then** se obtiene un entorno equivalente sin pasos manuales no documentados.

---

### Edge Cases

- La creación de esquemas de repositorio falla porque la versión 26 de la base de datos no está certificada para WCS 14.1.2 → se registra el error, se marca `[PoC]` y se activa el fallback (Oracle DB 19c o 23ai Free) previa enmienda de la constitución/plan.
- El equipo está tras proxy corporativo y la descarga de imágenes falla → se configuran las variables de proxy y se reintenta; el procedimiento documenta este requisito.
- Las imágenes del registro de Oracle no se pueden descargar por falta de login o licencia aceptada → el procedimiento documenta la autenticación previa y falla de forma clara.
- Memoria insuficiente en el equipo (32 GB compartidos con Windows y WSL2) → el dimensionado reducido debe arrancar; si un pod se queda sin recursos, se documenta el síntoma y el ajuste.
- El volumen persistente local se pierde o corrompe → el dominio no puede arrancar; se documenta cómo detectarlo y reconstruir.
- Reinicio del equipo/WSL2 → el entorno debe recuperarse sin reinstalar.
- Una fase falla → no se avanza a la siguiente hasta resolverla o documentarla.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: El sistema MUST proveer un clúster Kubernetes local en una versión comprendida entre 1.25 y 1.29, con la versión concreta fijada explícitamente.
- **FR-002**: El sistema MUST desplegar el operador de WebLogic en la versión fijada 4.2.9 y verificar que está activo antes de crear dominios.
- **FR-003**: El sistema MUST ejecutar Oracle Database 26 (edición Free, solo dev/test) dentro del clúster, con imagen y etiqueta fijadas (nunca `latest`), y con volumen persistente local para que datos y esquemas sobrevivan a reinicios de pod y de equipo.
- **FR-004**: El sistema MUST crear los esquemas de repositorio que WebCenter Sites requiere en la base de datos y verificar el resultado antes de crear el dominio.
- **FR-005**: El sistema MUST registrar el resultado de la validación de compatibilidad de DB 26 con WCS 14.1.2 y, si falla, documentar el fallback (DB 19c o 23ai Free) sin avanzar en silencio.
- **FR-006**: El sistema MUST desplegar WebCenter Sites 14.1.2.0.0 como dominio con servidor de administración y un servidor gestionado, usando almacenamiento persistente local.
- **FR-007**: El sistema MUST respetar las restricciones soportadas por Oracle: dominio sobre volumen persistente (no en imagen), clústeres configurados (no dinámicos) y solo contenedores Linux.
- **FR-008**: El sistema MUST publicar el acceso a las consolas y a Sites desde el equipo local mediante ingress Traefik accesible en `localhost:<puerto>`, sin nombre de host personalizado ni modificación del fichero `hosts` de Windows.
- **FR-009**: El sistema MUST permitir completar la configuración inicial de Sites (`/sites/sitesconfigsetup`), el inicio de sesión del administrador y la creación de un contenido de prueba; la instalación de sitios de ejemplo queda fuera de alcance.
- **FR-010**: El sistema MUST dejar todas las entradas de configuración (inputs, values, manifiestos) y scripts versionados en git, y MUST NOT incluir secretos en el repositorio.
- **FR-011**: El sistema MUST ofrecer comandos documentados para desplegar desde cero y para limpiar el entorno en dos niveles: "parcial" (elimina dominio y pods; conserva BD y volúmenes) y "total" (elimina todo, incluidos volúmenes y datos).
- **FR-012**: El sistema MUST definir un check observable por fase (clúster, operador, BD + esquemas, dominio, ingress, configuración de Sites) y no avanzar si el check falla.
- **FR-013**: Toda desviación respecto a la documentación oficial (distribución local, DB 26, dimensionado reducido, volumen local) MUST marcarse `[PoC]` con justificación y cita de la sección oficial usada.
- **FR-014**: El procedimiento MUST contemplar la configuración de proxy corporativo y el acceso autenticado al registro de imágenes de Oracle.
- **FR-015**: La documentación del procedimiento MUST estar en español.

### Key Entities

- **Clúster local**: entorno Kubernetes de un solo nodo en el equipo del usuario; versión fijada; aloja todos los demás componentes.
- **Operador de WebLogic**: componente que gestiona el ciclo de vida del dominio; versión fijada.
- **Base de datos Oracle 26 Free**: almacén de los esquemas de repositorio de WCS; solo dev/test; datos en volumen persistente local.
- **Esquemas de repositorio**: conjunto de esquemas que WCS necesita para funcionar; se crean antes del dominio.
- **Dominio de WebCenter Sites**: servidor de administración + servidor gestionado; persiste en volumen local.
- **Credenciales**: administrador de dominio, esquemas de repositorio y registro de Oracle; gestionadas fuera de git.
- **Entradas de configuración**: ficheros versionados que describen el despliegue y permiten reproducirlo.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Una persona con los requisitos previos cumplidos completa la instalación de principio a fin siguiendo solo la documentación, sin pasos no documentados, en un máximo de 4 horas (sin contar la descarga de imágenes).
- **SC-002**: Las 6 fases de verificación (clúster, operador, BD + esquemas, dominio, acceso HTTP, configuración de Sites) pasan su check al 100% en la instalación final.
- **SC-003**: El 100% de los componentes del dominio están en estado listo tras la instalación y tras un reinicio del equipo.
- **SC-004**: El usuario administrador accede a la consola de Sites y puede crear contenido de prueba en menos de 10 minutos desde que el dominio está listo.
- **SC-005**: El entorno se reconstruye desde cero en una segunda ejecución con el mismo resultado, sin intervención fuera del procedimiento.
- **SC-006**: Cero secretos presentes en el repositorio tras la instalación.
- **SC-007**: El 100% de las desviaciones respecto a la documentación oficial están registradas con marca `[PoC]` y justificación.

## Assumptions

- "WebCenter Sites 14c" se interpreta como Oracle WebCenter Sites 14.1.2.0.0, versión fijada en la constitución del proyecto.
- "Oracle DB 26" se interpreta como Oracle Database 26 Free contenerizada en el clúster; su certificación para WCS 14.1.2 no está confirmada y se valida mediante PoC (fallback: 19c o 23ai Free).
- Plataforma: Rancher Desktop / k3s sobre WSL2 en Windows, equipo con 32 GB de RAM.
- Dimensionado reducido `[PoC]`: servidor de administración de 4 GB y un servidor gestionado con heap reducido, por debajo del mínimo de Oracle; no válido para producción.
- Almacenamiento `[PoC]`: volumen persistente local en lugar de NFS.
- Ingress: Traefik (el incluido en k3s), accesible por `localhost:<puerto>`; NGINX es alternativa soportada pero fuera del alcance por defecto.
- Uso exclusivo de un usuario en local, para pruebas de viabilidad; sin alta disponibilidad, sin requisitos de rendimiento ni de seguridad de producción.
- Existe acceso a container-registry.oracle.com con licencia aceptada y, si procede, proxy corporativo configurable.
- Quedan fuera de alcance: sitios de ejemplo, despliegue en producción, integración con sistemas externos (SSO, CDN), migración de contenidos y carga de los contenidos del proyecto origen.
