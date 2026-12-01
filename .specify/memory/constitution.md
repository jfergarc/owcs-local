# OWCS Local Constitution

## Core Principles

### I. Documentación oficial como fuente de verdad
Todo paso de instalación MUST derivar de la documentación oficial de Oracle WebCenter Sites
14.1.2 on Kubernetes
(https://docs.oracle.com/en/middleware/webcenter/sites/14.1.2/sites-kubernetes/index.html)
y del repositorio `oracle/fmw-kubernetes`, citando la sección usada. Toda desviación (k3s,
Oracle DB 26ai, dimensionado reducido, PV local) MUST marcarse `[PoC]` con su justificación.
Parámetros desconocidos MUST marcarse como clarificación; no se inventan valores.
Rationale: Oracle no documenta soporte para distribuciones locales; la trazabilidad evita
configuraciones inventadas.

### II. Versiones fijadas (NON-NEGOTIABLE)
Las versiones MUST fijarse explícitamente y nunca usar `latest`:
- WebCenter Sites 14.1.2.0.0 (imagen `container-registry.oracle.com/middleware/webcentersites`).
- WebLogic Kubernetes Operator 4.2.9.
- Kubernetes entre 1.25 y 1.29; versión fijada: k3s `v1.29.15+k3s1` (Rancher Desktop; T010).
- Helm 3.10.2 o superior.
- Base de datos: Oracle Database 23ai Free `23.6.0.0` (`container-registry.oracle.com/database/free`) `[PoC]`. Fallback FR-005 activado el 2026-12-01: el RCU de la imagen WCS 14.1.2 rechaza 26ai Free (23.26.4.0). Mínimo exigido por FMW 14c: 23ai (23.4).
- Imágenes Oracle Linux 8/9 con JDK 17 o 21.
Cambiar cualquier versión requiere enmienda documentada del plan.
Rationale: el operador 4.2.9 y las versiones de K8s son los únicos combos soportados por Oracle.

### III. Infraestructura como código reproducible
Inputs (`create-domain-inputs.yaml`, values de Helm, manifiestos YAML) y scripts MUST estar
versionados en git. El despliegue MUST poder repetirse desde cero con comandos documentados.
Secretos (credenciales de dominio, RCU, registro Oracle) MUST NOT commitearse; se crean con
`create-weblogic-credentials.sh` / `create-rcu-credentials.sh` o ficheros ignorados por git.
Rationale: entorno local desechable y reconstruible; evitar fuga de credenciales.

### IV. Restricciones soportadas por Oracle
El despliegue MUST respetar las limitaciones documentadas: modelo Domain on PV (no
domain-in-image), solo clusters configurados (no dinámicos; tamaño máximo definido al crear el
dominio), solo contenedores Linux, publishing vía NodePort y ingress Traefik o NGINX.
Rationale: son los límites del producto; salirse invalida el soporte y la validez del PoC.

### V. Verificación por fases
Cada fase MUST tener un check observable antes de avanzar: clúster (`kubectl get nodes`),
operador, base de datos + RCU, dominio (pods `Running/Ready`), ingress (respuesta HTTP) y
`/sites/sitesconfigsetup`. Una fase fallida MUST resolverse o documentarse antes de la siguiente.
Rationale: fallos tempranos en RCU o PV son difíciles de diagnosticar si se detectan tarde.

## Restricciones del entorno local

- **Plataforma**: Rancher Desktop / k3s sobre WSL2 en Windows. Equipo con 32 GB de RAM.
- **Dimensionado `[PoC]`**: Admin Server 4 GB y 1 Managed Server con heap reducido, por debajo del
  mínimo Oracle (2 Managed de 16 GB). Se acepta menor rendimiento; no es válido para producción.
- **Almacenamiento `[PoC]`**: PV local (local-path/hostPath) en lugar de NFS; la doc de Oracle usa NFS.
- **Base de datos**: Oracle Database 23ai Free contenerizada dentro del clúster, solo dev/test (Oracle exige DB externa estándar en producción). Certificación: 26ai Free `23.26.4.0` **rechazada por RCU** el 2026-12-01 (RCU-6002/6080); se usa el fallback 23ai Free `23.6.0.0`, validado con RCU en PASS.
- **Red**: tras proxy corporativo, `http_proxy`, `https_proxy` y `no_proxy` MUST configurarse.
- **Imágenes**: requieren login en container-registry.oracle.com y aceptación de licencia.

## Flujo de trabajo y calidad

- Se sigue el ciclo Spec Kit: `/speckit-specify` → `/speckit-plan` → `/speckit-tasks` →
  `/speckit-implement`.
- Cada cambio de configuración MUST quedar en git con mensaje descriptivo.
- Todo plan MUST incluir un Constitution Check contra estos principios.
- La documentación del proyecto se mantiene en español.

## Governance

Esta constitución prevalece sobre otras prácticas del proyecto. Las enmiendas MUST hacerse con
`/speckit-constitution`, documentando motivo y versión según semver: MAJOR para eliminar o
redefinir principios de forma incompatible, MINOR para añadir principios o ampliar guía de forma
material, PATCH para aclaraciones. Cada plan y revisión MUST verificar cumplimiento; las
desviaciones se justifican por escrito y se marcan `[PoC]` cuando aplique.

**Version**: 1.0.2 | **Ratified**: 2026-11-30 | **Last Amended**: 2026-12-01
