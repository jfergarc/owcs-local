# owcs-local — WebCenter Sites 14c sobre Kubernetes local (PoC)

Procedimiento reproducible para desplegar **Oracle WebCenter Sites 14.1.2 (14c)** en un Kubernetes local (Rancher Desktop / k3s sobre WSL2, Windows 11), con el WebLogic Kubernetes Operator 4.2.9 y Oracle DB 23ai Free en un StatefulSet. Todo son scripts PowerShell 5.1 + YAML + documentación; no hay build ni tests unitarios.

- Procedimiento, hallazgos y registro de compatibilidad: [`docs/procedimiento.md`](docs/procedimiento.md).
- Validación end-to-end paso a paso: [`specs/001-owcs-14c-k8s-local/quickstart.md`](specs/001-owcs-14c-k8s-local/quickstart.md).
- Contratos de la CLI de los scripts: [`contracts/scripts-cli.md`](specs/001-owcs-14c-k8s-local/contracts/scripts-cli.md) y [`contracts/phase-checks.md`](specs/001-owcs-14c-k8s-local/contracts/phase-checks.md).
- Estado de las tareas (T0xx): [`tasks.md`](specs/001-owcs-14c-k8s-local/tasks.md).

`[PoC]` = desviación de la documentación oficial de Oracle, con su justificación. "Clarificación" = valor que se decide con negocio; no se inventa.

---

## 1. Requisitos de la máquina

- Windows 11, **32 GB de RAM**.
- WSL2 con **16–20 GB** asignados en `%USERPROFILE%\.wslconfig` (`memory=20GB`, luego `wsl --shutdown`). Detalle en [`config/rancher-desktop.md`](config/rancher-desktop.md).
- Rancher Desktop con Kubernetes **1.29.x ≥ 1.29.1** (el patch fijado es `K3S_VERSION=v1.29.15+k3s1`), `kubectl`, `helm` ≥ 3.10.2, `git`.
- **Cuenta Oracle propia** con la licencia de las imágenes *WebCenter Sites* y *Database Free* aceptada, y `docker login container-registry.oracle.com` (o `nerdctl login …`) hecho en la máquina.

Sin estos requisitos el despliegue falla; no hay atajo.

## 2. Cómo pasar la instalación a un compañero

### 2.1 Lo que viaja por Git (todo lo demás)

```powershell
git clone https://github.com/jfergarc/owcs-local.git
cd owcs-local
```

Este repositorio contiene únicamente el procedimiento PoC de WebCenter Sites 14.1.2 sobre Kubernetes local.

### 2.2 Lo que NO viaja por Git y hay que pasar aparte

| Elemento | Por qué no está en Git | Cómo pasarlo |
|----------|------------------------|--------------|
| `secrets/` (4 ficheros: `weblogic-credentials`, `rcu-credentials`, `db-sys`, `registry-credentials`) | Está en `.gitignore` (SC-006: ningún secreto se versiona) | **Canal seguro**: Teams cifrado o gestor de secretos (Key Vault, 1Password…). Nunca email en claro, chat sin cifrar ni ticket. |
| `config/workdir.local` | Preferencia local (`.gitignore`) | **No transferir**: es una línea con la ruta Linux dentro de WSL2 (p. ej. `/root/wcs`); `00-prereqs.ps1` la pide y la guarda solo. |

Las contraseñas del receptor no tienen por qué ser las mismas: basta con que rellene las plantillas de [`config/secrets.example/`](config/secrets.example/README.md).

**Credenciales del registro Oracle: no se comparten.** Cada persona necesita su propia cuenta Oracle con la licencia aceptada; las `registry-credentials` son de quien las creó. Lo único que hay que comunicar son los tags ya fijados en [`config/versions.env`](config/versions.env):

- `container-registry.oracle.com/middleware/webcentersites:14.1.2.0-jdk17-ol8-241205`
- `container-registry.oracle.com/database/free:23.6.0.0`

### 2.3 Alternativa si no se pueden descargar las imágenes

Las imágenes son varios GB. Si el receptor no puede bajarlas del registro, hay dos vías, ambas **más frágiles** que la reconstrucción y **no verificadas** en este procedimiento:

- Exportarlas ya descargadas y pasarlas como ficheros:
  ```powershell
  wsl -d rancher-desktop -- nerdctl -n k8s.io save <imagen>:<tag> -o /tmp/imagen.tar
  # en destino: nerdctl -n k8s.io load -i imagen.tar
  ```
- Snapshot del disco de WSL2 o export de la distro. **Desaconsejado**: arrastra *tus* secretos, tu base de datos y tu IP, y mezcla credenciales de dos personas.

## 3. Puesta en marcha

Desde `owcs-local`, en PowerShell 5.1:

```powershell
# 0) Prerrequisitos: herramientas, RAM/WSL2, login al registro y clon de oracle/fmw-kubernetes en $WORKDIR
scripts\00-prereqs.ps1                 # -Proxy http://host:puerto si la red lo exige

# 1) Plataforma base (US1)
scripts\10-cluster.ps1
scripts\20-operator.ps1
scripts\30-database.ps1

# 2) Dominio (US2)
scripts\40-domain.ps1

# 3) Acceso (US3)
scripts\50-ingress.ps1 -Port 80 -UseK3sTraefik

# 3b) Administración remota (feature 002): ruta /management con filtro de origen [PoC]
scripts\55-remote-console.ps1 -Port 80
# Consola de escritorio WebLogic Remote Console 3.0.7: ver docs/remote-console.md

# 4) Configuración de Sites (manual, objetivo < 10 min)
#    Seguir scripts\60-sites-config.md y validar con:
scripts\verify\check-sites-config.ps1 -Port 80
```

Cada script imprime `PASS|FAIL <fase>: <detalle>`, devuelve exit 0/1 y ejecuta su check al terminar. Son idempotentes siempre que se pueda.

Acceso desde Windows: **`http://localhost/console`** y `http://localhost/sites/sitesconfigsetup`. El puerto 80 lo publica el Traefik de k3s (`-UseK3sTraefik` reutiliza el que Rancher Desktop ya trae; sin ese flag el script se detiene para no duplicar CRDs). El NodePort del Service **no** es alcanzable desde Windows.

> `30-database.ps1` valida también los esquemas RCU contra la BD. Si se quiere ir por partes: `-SkipRcuValidation` → confirmar el servicio/PDB (`FREEPDB1`) → repetir sin el flag.

## 4. Verificación de la entrega

```powershell
scripts\verify\check-all.ps1 -Port 80      # checks 1–6 (cluster, operator, database, domain, ingress, remote-console)
```

Criterios de aceptación:

- **6 checks en PASS** (SC-002), incluido `check-sites-config.ps1 -Port 80`.
- `git ls-files secrets/` debe salir **vacío** (SC-006) antes de compartir o commitear nada.
- Login en `http://localhost/sites/` funciona **sin** `ERR_TOO_MANY_REDIRECTS`: si entra en bucle, revisar que el initContainer `server-config-update` se inyectó (lo hace `40-domain.ps1`) y que el CAS interno apunta al propio pod — ver T049 en [`docs/procedimiento.md`](docs/procedimiento.md).

Persistencia tras reinicio del equipo/WSL2:

```powershell
scripts\verify\check-all.ps1 -Seed        # antes de reiniciar
# reiniciar y esperar a que los pods estén Ready (primero la BD)
scripts\verify\check-all.ps1 -VerifySeed  # el registro debe seguir ahí
```

## 5. Limitaciones conocidas (a fecha 2026-12-01)

- **Remote Console (feature 002)**: T056 (instalacion y conexion manual de la consola de escritorio) y T058 (efecto real de operaciones de ciclo de vida desde la consola) **pendientes de ejecucion manual**. HTTP sin cifrar y filtro de origen en el punto de entrada: `[PoC]`, ver `docs/remote-console.md`.
- **T043 pendiente**: la limpieza total + reinstalación completa desde cero no está ejecutada, así que la reproducibilidad end-to-end (SC-005) y el tiempo objetivo ≤ 4 h sin descargas (SC-001) **no están medidos**. Es la prueba natural para quien reciba la instalación.
- **T039 pendiente**: tras `clean.ps1 -Level Partial`, recrear el dominio choca con los esquemas RCU y el `domainHome` existentes; el comportamiento requiere decisión del usuario.
- **Sites (paso 4) es manual**: `60-sites-config.md` no es script y `check-sites-config.ps1` pide confirmaciones interactivas.
- **Base de datos**: 23ai Free `23.6.0.0`, no 26ai — el RCU de la imagen WCS 14.1.2 rechazó `23.26.4.0` (fallback FR-005, con enmienda de la constitución). Ver el registro de compatibilidad en `docs/procedimiento.md`.
- **Alcance**: entorno mono-inquilino, `[PoC]` sobre k3s, PV `local-path` y dimensionado reducido; no es una configuración de producción.

## 6. Seguridad

- Los scripts nunca imprimen contraseñas. `secrets/`, `config/*.local`, `out/`, `domain.yaml` y `*.log` están en `.gitignore`.
- No commitear secretos ni capturas/logs con credenciales. Antes de cualquier push: `git ls-files secrets/`.
