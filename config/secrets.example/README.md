# Plantillas de secretos

Estas plantillas **no contienen valores reales**. Para usarlas:

1. Crear la carpeta `secrets/` en la raíz del repo (está en `.gitignore`).
2. Copiar cada `*.example` a `secrets/<nombre>` (sin la extensión `.example`) y rellenar los valores.
3. Formato `clave=valor`, una por línea. Líneas con `#` son comentarios.

| Plantilla | Destino | Lo consume |
|-----------|---------|------------|
| `weblogic-credentials.example` | `secrets/weblogic-credentials` | `40-domain.ps1` |
| `rcu-credentials.example` | `secrets/rcu-credentials` | `30-database.ps1`, `40-domain.ps1` |
| `db-sys.example` | `secrets/db-sys` | `30-database.ps1` |
| `registry-credentials.example` | `secrets/registry-credentials` | `30-database.ps1` (pull-secrets) |

Los scripts nunca imprimen estos valores. **No commitear `secrets/`.**
