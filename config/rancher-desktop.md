# Ajustes de Rancher Desktop

> `[PoC]` Oracle no documenta k3s/Rancher Desktop como plataforma Kubernetes para WebCenter Sites 14.1.2. Soporta Kubernetes 1.25.0+ … 1.29.1+ (doc oficial "WebCenter Sites on Kubernetes", requisitos). Esta configuración es una adaptación local.

## Kubernetes

- Motor de contenedores: el que traiga Rancher Desktop (moby/containerd); WSL2 como backend.
- Versión de Kubernetes: **1.29.x, ≥ 1.29.1** (la más alta soportada por Oracle). El patch exacto se fija en `config/versions.env` (`K3S_VERSION`, tarea T010). No usar versiones fuera de 1.25–1.29.
- Verificar: `kubectl version` y `kubectl get nodes` (nodo `Ready`).

## Recursos de WSL2 (R-08)

Equipo de 32 GB. Crear/editar `%USERPROFILE%\.wslconfig`:

```ini
[wsl2]
memory=20GB   # [PoC] rango 16–20 GB; dejar margen a Windows. Ajustar en T029.
```

Aplicar con `wsl --shutdown` y reiniciar Rancher Desktop. Síntoma de memoria insuficiente: pods `OOMKilled`/`Evicted`, managed server que no arranca → ver `docs/procedimiento.md`, sección Dominio.

## Paquetes dentro de la distro WSL2 `[PoC]`

La distro de Rancher Desktop es Alpine con BusyBox. Los scripts oficiales de `fmw-kubernetes` exigen `bash` y GNU `coreutils` (usan `mktemp` con plantilla con sufijo, p. ej. `mktemp /tmp/x-XXXXXXXXX.sh`, que el `mktemp` de BusyBox rechaza). Rancher Desktop no documenta esto. `scripts/00-prereqs.ps1` lo comprueba e instala (`apk add bash coreutils`) y, si el DNS de la distro no resuelve, fija `1.1.1.1` en `/etc/resolv.conf`. Si se pierden al reiniciar WSL:

```powershell
wsl -e sh -c 'apk add --no-cache bash coreutils'
wsl -e sh -c 'echo "nameserver 1.1.1.1" > /etc/resolv.conf'
```

## Proxy corporativo (R-10)

1. En Rancher Desktop → Preferences → WSL → Proxy: configurar el proxy.
2. En WSL2 y en la sesión de PowerShell, exportar `HTTP_PROXY`, `HTTPS_PROXY` y `NO_PROXY`. `NO_PROXY` **debe** incluir: `localhost,127.0.0.1,.svc,.cluster.local` y los rangos de pod/service (por defecto en k3s: `10.42.0.0/16,10.43.0.0/16`; confirmar con `kubectl cluster-info dump`).
3. `scripts/00-prereqs.ps1 -Proxy <url>` aplica estas variables a la sesión actual.

## Registro Oracle

Imágenes en `container-registry.oracle.com` (WebCenter Sites y Database Free): requieren cuenta y aceptar la licencia de cada imagen. Hacer `docker login container-registry.oracle.com` (o `nerdctl login`) antes de `00-prereqs.ps1`.

## Traefik de k3s

Rancher Desktop puede traer Traefik activo. La decisión (usar el de k3s o instalar el chart oficial) se toma en `50-ingress.ps1` (R-07, tarea T034).
