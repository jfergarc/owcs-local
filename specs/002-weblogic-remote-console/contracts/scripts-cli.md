# Contrato: interfaz de scripts (feature 002)

Todos en `scripts/`, PowerShell 5.1 desde la raíz del repo. Leen versiones de `config/versions.env` y secretos de `secrets/` (ignorado por git). Salida: exit 0 = OK, ≠0 = fallo, mensajes en español. Idempotentes siempre que sea posible. Ningún script imprime credenciales (FR-006/SC-005).

## Nuevo: `scripts/55-remote-console.ps1`

```powershell
scripts\55-remote-console.ps1 -Port <n> [-ExtraSourceRange <cidr>] [-SkipOriginFilter]
```

| Aspecto | Contrato |
|---------|----------|
| Precondición | `scripts\verify\check-ingress.ps1 -Port <n>` en PASS (el chart `ingress-per-domain` y su middleware `custom-header` ya existen); si falla, aborta con mensaje y exit ≠0. Lee el nombre real del Middleware del chart con `kubectl -n wcsites-ns get middleware -o name` y aborta si no existe (no inventar el nombre) |
| Efecto | Renderiza `config/wcsites/remote-console.yaml` (tokens `__WCSITES_NS__`, `__DOMAIN_UID__`, `__ADMIN_SERVER_NAME__`, `__ADMIN_PORT__`, `__ALLOWED_SOURCES__`) y lo aplica con `kubectl apply -f -` en `wcsites-ns` |
| Orígenes admitidos | `127.0.0.1/32` ∪ dirección medida del enlace host↔WSL2 (R-03), más `-ExtraSourceRange` si se pasa. **Nunca** un rango de red (p. ej. `0.0.0.0/0`, `/24` de la LAN). `-SkipOriginFilter` = **no aplicar el `Middleware`** (ruta publicada sin filtro, aviso `[PoC]`), solo diagnóstico manual |
| Medida del origen | Lee `X-Forwarded-For` de `GET http://localhost:<Port>/console` (ruta pública ya existente, sin tocar la nueva). Si no se puede interpretar, aplica solo `127.0.0.1/32` y avisa |
| Render | El script falla si queda algún `__TOKEN__` (`Get-RenderedYaml` solo sustituye; el guard `-match '__[A-Z][A-Z0-9_]*__'` lo pone quien renderiza); nunca parchea a medias |
| Salida | Mensajes en español + `[PoC]` en las desviaciones; termina invocando `verify\check-remote-console.ps1 -Port <n>` y propaga su exit code; si el check aún no existe (antes de T059), avisa y sale 0 |
| Idempotencia | Repetir el script MUST dejar el mismo par de objetos (`kubectl apply`), sin duplicados ni cambios de nombre (FR-011) |
| Secretos | No lee ni imprime credenciales: la fase no necesita autenticarse |

## Nuevo: `scripts/verify/check-remote-console.ps1`

Semántica completa en [phase-checks.md](phase-checks.md). Resumen: `-Port <n>` obligatorio, `-SkipOriginFilter` opcional (diagnóstico, avisa `[PoC]`); una línea `PASS|FAIL remote-console: <detalle>`; exit 0/1; sin credenciales.

## Modificado: `scripts/verify/check-all.ps1`

- Añade el check 6 (`check-remote-console.ps1 -Port <n>`) después del check de ingress y antes del resumen.
- El texto final pasa a `checks 1-6 en PASS` cuando se pasa `-Port`.
- Sin `-Port` mantiene el aviso y no comprueba ni ingress ni remote-console.

## Modificado: `scripts/clean.ps1`

- En el bloque común (nivel `Partial` y `Total`), antes de desinstalar el chart: borra el `Ingress` `$uid-remote-console` y el `Middleware` `$uid-remote-console-allow-local` de `$ns` (`--ignore-not-found`).
- Motivo: el Ingress referencia un middleware que crea el chart; si se desinstala el chart antes y el Ingress queda, Traefik deja el router en error (FR-011, no dejar restos).
- Orden esperado: borrar nuestros objetos → `helm uninstall $uid-ingress` (ya existente) → resto igual que hoy.

## Modificado: `config/versions.env`

```
REMOTE_CONSOLE_VERSION=3.0.7
REMOTE_CONSOLE_TAG=v3.0.7
```

Fijadas y comentadas con su procedencia (release oficial del repo `oracle/weblogic-remote-console`). Nada de `latest` (constitución II).

## Sin cambios

`00-prereqs.ps1` … `50-ingress.ps1`, `owcs.ps1`, `60-sites-config.md` y el resto de checks. `owcs.ps1` no cambia: la ruta publicada sobrevive a `stop`/`start` del dominio (el objeto K8s es independiente del `Domain`).
