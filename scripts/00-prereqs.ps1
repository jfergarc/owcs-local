#Requires -Version 5.1
<#
.SYNOPSIS
  Valida prerrequisitos y clona oracle/fmw-kubernetes en WSL2 ($WORKDIR).
.PARAMETER Proxy
  URL del proxy corporativo (opcional). Aplica HTTP(S)_PROXY/NO_PROXY a la sesión (config/rancher-desktop.md, R-10).
#>
param([string]$Proxy)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib\common.ps1')

function Fail([string]$msg) { Write-Host "ERROR: $msg" -ForegroundColor Red; exit 1 }

$v = Read-VersionsEnv -Require @('HELM_MIN', 'FMW_K8S_REF')

# --- Proxy (R-10) ---
if ($Proxy) {
    $noProxy = 'localhost,127.0.0.1,.svc,.cluster.local,10.42.0.0/16,10.43.0.0/16'
    $env:HTTP_PROXY = $Proxy; $env:HTTPS_PROXY = $Proxy; $env:NO_PROXY = $noProxy
    $env:http_proxy = $Proxy; $env:https_proxy = $Proxy; $env:no_proxy = $noProxy
    Write-PocNote "Proxy aplicado a la sesión; NO_PROXY incluye .svc, .cluster.local y rangos pod/service por defecto de k3s" 'config/rancher-desktop.md, R-10'
}

# --- Herramientas ---
foreach ($tool in 'kubectl', 'helm', 'git', 'wsl') {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) { Fail "No se encuentra '$tool' en PATH." }
}
Write-Host "OK herramientas: kubectl, helm, git, wsl"

# helm >= HELM_MIN
$helmOut = (& helm version --short) -join ' '
$helmVer = ConvertTo-VersionObject $helmOut
if (-not $helmVer) { Fail "No se pudo leer la versión de helm ('$helmOut')." }
if ($helmVer -lt [version]$v['HELM_MIN']) { Fail "helm $helmVer < mínimo $($v['HELM_MIN'])." }
Write-Host "OK helm $helmVer (mínimo $($v['HELM_MIN']))"

# --- RAM y WSL2 ---
$ramGb = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 1)
# Un equipo de 32 GB reporta ~31.x GB físicos; se tolera hasta 30 GB.
if ($ramGb -lt 30) { Fail "RAM física $ramGb GB < 32 GB requeridos." }
Write-Host "OK RAM física $ramGb GB"

$memLine = (& wsl.exe -e cat /proc/meminfo | Where-Object { $_ -match '^MemTotal:' } | Select-Object -First 1)
if (-not $memLine -or -not ($memLine -match '(\d+)')) { Fail "No se pudo leer la memoria de WSL2 (¿distro WSL instalada y arrancada?)." }
$wslMb = [int]([long]$Matches[1] / 1024)
if ($wslMb -lt 16000) {
    Fail "WSL2 tiene $wslMb MB; se requieren >= 16 GB (ver config\rancher-desktop.md, .wslconfig)."
}
Write-Host "OK WSL2 con $wslMb MB asignados"

# --- Utilidades dentro de la distro WSL2 (bash + GNU coreutils) y DNS ---
# [PoC] La distro de Rancher Desktop es Alpine con BusyBox: no trae bash (los scripts oficiales de
# fmw-kubernetes lo exigen) y su mktemp no acepta plantillas con sufijo (los scripts oficiales usan
# 'mktemp /tmp/x-XXXXXXXXX.sh'). Rancher Desktop no documenta esto; se instala el paquete si falta.
$pkgCheck = (& wsl.exe -e sh -c 'if command -v apk >/dev/null 2>&1; then echo apk; elif command -v apt-get >/dev/null 2>&1; then echo apt; else echo no; fi') | Select-Object -First 1
$hasBash = (& wsl.exe -e sh -c 'command -v bash >/dev/null 2>&1 && echo yes || echo no') | Select-Object -First 1
$hasCoreutils = (& wsl.exe -e bash -c 'mktemp /tmp/wcs-check-XXXXXXXXX.sh >/dev/null 2>&1 && echo yes || echo no') | Select-Object -First 1
if ($hasBash.Trim() -ne 'yes' -or $hasCoreutils.Trim() -ne 'yes') {
    switch ($pkgCheck.Trim()) {
        'apk' { & wsl.exe -e sh -c 'apk add --no-cache bash coreutils' | Out-Null }
        'apt' { & wsl.exe -e sh -c 'apt-get update -qq && apt-get install -y -qq bash coreutils' | Out-Null }
        default { Fail "No se pudo instalar bash/coreutils en la distro WSL2 (gestor de paquetes no reconocido). Instale bash y coreutils a mano." }
    }
    Write-PocNote 'bash + coreutils instalados en la distro WSL2 (BusyBox no los cubre)' 'config/rancher-desktop.md'
}
Write-Host "OK WSL2 con bash y coreutils"

# DNS dentro de WSL2: sin resolución, git/apk fallan. Solo se toca si ya falla.
$dnsOk = (& wsl.exe -e sh -c 'nslookup github.com >/dev/null 2>&1 && echo yes || echo no') | Select-Object -First 1
if ($dnsOk.Trim() -ne 'yes') {
    Write-PocNote 'DNS de la distro WSL2 no resolvía; se fija 1.1.1.1 en /etc/resolv.conf' 'config/rancher-desktop.md'
    & wsl.exe -e sh -c 'echo "nameserver 1.1.1.1" > /etc/resolv.conf' | Out-Null
    $dnsOk = (& wsl.exe -e sh -c 'nslookup github.com >/dev/null 2>&1 && echo yes || echo no') | Select-Object -First 1
    if ($dnsOk.Trim() -ne 'yes') { Fail "Sin DNS en WSL2; ajuste el proxy/DNS (ver config\rancher-desktop.md)." }
}
Write-Host "OK DNS en WSL2"

# --- Login registro Oracle (FR-014) ---
$registry = 'container-registry.oracle.com'
$loggedIn = $false
foreach ($cfg in @((Join-Path $env:USERPROFILE '.docker\config.json'), (Join-Path $env:USERPROFILE '.config\containers\auth.json'))) {
    if ((Test-Path $cfg) -and ((Get-Content $cfg -Raw) -match [regex]::Escape($registry))) { $loggedIn = $true }
}
if (-not $loggedIn) {
    Fail "Sin login a $registry. Ejecute 'docker login $registry' (o nerdctl) con una cuenta que haya aceptado la licencia de WebCenter Sites y Database Free."
}
Write-Host "OK login a $registry"

# --- WORKDIR (ruta Linux en WSL2; no se asume valor) ---
$work = Get-WorkDir
if (-not $work) {
    $work = Read-Host "Ruta Linux en WSL2 para WORKDIR (p. ej. /home/<usuario>/wcs)"
    if (-not $work) { Fail "WORKDIR requerido." }
    Set-Content -Path (Join-Path (Get-RepoRoot) 'config\workdir.local') -Value $work -Encoding ASCII
}
if (-not $work.StartsWith('/')) { Fail "WORKDIR debe ser una ruta Linux (empieza por '/'): '$work'." }
$env:WORKDIR = $work
Write-Host "OK WORKDIR=$work"

# --- Clonar fmw-kubernetes en WSL2 (fuera del repo) ---
$ref = $v['FMW_K8S_REF']
$repoUrl = 'https://github.com/oracle/fmw-kubernetes.git'
$refCheck = (& wsl.exe bash -lc "git ls-remote --exit-code $repoUrl '$ref' >/dev/null 2>&1; echo `$?") | Select-Object -First 1
if ($refCheck.Trim() -ne '0') {
    Fail "La ref '$ref' no existe en $repoUrl (o no hay acceso/proxy). Corrija FMW_K8S_REF en config\versions.env citando la doc oficial."
}
Invoke-Wsl "if [ -d fmw-kubernetes/.git ]; then echo 'fmw-kubernetes ya clonado'; else git -c core.autocrlf=false clone --branch '$ref' --depth 1 $repoUrl fmw-kubernetes; fi"

$wcsDir = "$work/fmw-kubernetes/OracleWebCenterSites/kubernetes"
$exists = (& wsl.exe bash -lc "test -d '$wcsDir' && echo yes || echo no") | Select-Object -First 1
if ($exists.Trim() -ne 'yes') { Fail "No existe $wcsDir tras clonar (ref '$ref')." }
Write-Host "OK $wcsDir"

Write-Host "PASS prereqs: herramientas, recursos, login, WORKDIR y fmw-kubernetes listos"
exit 0
