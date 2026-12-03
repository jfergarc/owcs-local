# WebLogic Remote Console (escritorio) sobre el dominio local

Feature 002. Consola gráfica de administración de WebLogic **3.0.7** (`REMOTE_CONSOLE_VERSION`, `REMOTE_CONSOLE_TAG=v3.0.7` en `config/versions.env`), variante **escritorio para Windows**, conectada al dominio `wcsitesinfra` por la interfaz REST de administración.

- Fuente: release `v3.0.7` del repositorio oficial `oracle/weblogic-remote-console`. WLS 14.1.2 no incluye la consola clásica (`/console` solo redirige a una página informativa).
- `[PoC]` Ruta publicada en HTTP sin TLS, en el punto de entrada local, con filtro de origen (ver «Límites»).

## 1. Requisitos

- Dominio en ejecución: `scripts\owcs.ps1 -Action status` (AdminServer y managed en `RUNNING`).
- Ruta publicada y comprobada: `scripts\55-remote-console.ps1 -Port 80` (la fase termina con `PASS remote-console: ...`).

## 2. Instalar la consola

1. Descargar el instalador (no se instala por script: es interactivo y depende del proxy del equipo):
   `https://github.com/oracle/weblogic-remote-console/releases/download/v3.0.7/WebLogic-Remote-Console-3.0.7-win.exe`
2. Vía alternativa si GitHub no es accesible (proxy corporativo): descargar el mismo fichero desde un equipo con acceso y copiarlo; comprobar que el nombre coincide con `WebLogic-Remote-Console-3.0.7-win.exe`.
3. Ejecutar el instalador y seguir el asistente.
4. `[PoC]` Síntoma de versión insuficiente: si la consola **no reconoce el dominio** al conectar, la versión instalada es anterior a 3.0.7. Desinstalar y reinstalar 3.0.7.

## 3. Primera conexión

Datos de la conexión nueva:

| Campo | Valor |
|-------|-------|
| Host | `localhost` |
| Puerto | `80` (el del punto de entrada: `50-ingress.ps1 -Port`) |
| SSL | desactivado → HTTP `[PoC]` |
| Usuario / contraseña | los de `secrets\weblogic-credentials` (ruta del fichero; **no copiar el valor a ningún sitio versionado**) |

La consola guarda la conexión en el propio equipo Windows (fuera del repo). Tras reiniciar el entorno (`owcs.ps1 -Action start`), la conexión guardada debe reconectar sin reconfigurar.

Antes de conectar, comprobar el estado: `scripts\owcs.ps1 -Action status`.

## 4. Qué debe verse

- Árbol del dominio `wcsitesinfra` con `adminserver` y el servidor gestionado (`wcsites-server1`, y `wcsites-server2` si hay 2 réplicas) en estado `RUNNING`.
- Configuración y monitorización con datos reales (no árbol vacío ni error de permiso).
- Dominio detenido (`owcs.ps1 -Action stop`): la consola informa de que no alcanza el servidor de administración, sin quedarse colgada.
- Credenciales incorrectas: aviso de autenticación; la conexión no queda a medias.

## 5. Qué se puede y qué no se puede hacer desde la consola

Lo que el operador regenera a partir del CR `Domain` lo revierte al reconciliar. Lo gobierna `scripts\owcs.ps1` o `kubectl`.

**Válido** (dentro del PoC):
- Consultar y editar configuración con confirmación (p. ej. la descripción de un servidor; persiste tras refrescar).
- Estado y métricas, logs.
- Despliegue y despliegue inverso de aplicaciones.

**No válido** (cambios que el operador regenera o ciclo de vida):
- Ciclo de vida de servidores (arrancar/parar/reiniciar desde la consola).
- `serverStartPolicy`, número de réplicas, puertos, número de servidores.

Usar para esto `scripts\owcs.ps1` o `kubectl`. Si se hace desde la consola, el operador **revierte** el cambio al reconciliar el `Domain`, y el cambio no persiste (`TODO(RCOPS)`: efecto real a medir y registrar en `docs/procedimiento.md`).

`[PoC]` JMX/T3 queda fuera de alcance: solo funciona la vía REST por el punto de entrada HTTP.

## 6. Límites conocidos

- `[PoC]` HTTP sin cifrar en `localhost`.
- `[PoC]` Filtro de origen: la ruta `/management` solo admite el origen que Traefik ve para el acceso local (ver `docs/procedimiento.md`, sección «Administración remota»). Un origen de la LAN recibe 403.
- `[PoC]` Con el dominio parado, Traefik responde 404 también a `/console` y `/sites/*` (retira las rutas sin endpoints). La consola muestra «no alcanza el servidor de administración».
- Ruta de administración y check: `scripts\verify\check-remote-console.ps1 -Port <n>`; también forma parte de `scripts\verify\check-all.ps1 -Port <n>` (checks 1-6).
