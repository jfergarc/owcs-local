# Funciones comunes de los scripts. Uso: . (Join-Path $PSScriptRoot 'lib\common.ps1')  (o '..\lib\common.ps1' desde verify/)
# PowerShell 5.1. Ningún helper imprime contraseñas.

$script:RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path

function Get-RepoRoot { return $script:RepoRoot }

function Read-VersionsEnv {
    <# Carga config/versions.env. Falla si algún valor contiene 'latest' o si falta un valor de -Require. #>
    param([string[]]$Require = @())
    $path = Join-Path $script:RepoRoot 'config\versions.env'
    if (-not (Test-Path $path)) { throw "No existe $path" }
    $v = @{}
    foreach ($line in Get-Content $path) {
        $l = $line.Trim()
        if ($l -eq '' -or $l.StartsWith('#')) { continue }
        $i = $l.IndexOf('=')
        if ($i -lt 1) { continue }
        $key = $l.Substring(0, $i).Trim()
        $v[$key] = $l.Substring($i + 1).Trim()
    }
    foreach ($key in @($v.Keys)) {
        if ($v[$key] -match 'latest') { throw "versions.env: '$key' contiene 'latest' (prohibido por la constitución, principio II)" }
    }
    foreach ($key in $Require) {
        if (-not $v.ContainsKey($key) -or [string]::IsNullOrWhiteSpace($v[$key])) {
            throw "versions.env: falta valor para '$key'. Se fija en su tarea de cierre (K3S_VERSION=T010, DB_IMAGE_TAG=T017); no se inventa."
        }
    }
    return $v
}

function Get-WorkDir {
    <# WORKDIR (ruta Linux en WSL2): variable de entorno > versions.env > config/workdir.local. Devuelve $null si no hay. #>
    if ($env:WORKDIR) { return $env:WORKDIR }
    $v = Read-VersionsEnv
    if ($v.ContainsKey('WORKDIR') -and $v['WORKDIR']) { return $v['WORKDIR'] }
    $local = Join-Path $script:RepoRoot 'config\workdir.local'
    if (Test-Path $local) {
        $w = (Get-Content $local -TotalCount 1).Trim()
        if ($w) { return $w }
    }
    return $null
}

function Initialize-WorkDir {
    <# Exige WORKDIR resuelto y lo deja en $env:WORKDIR. #>
    $w = Get-WorkDir
    if (-not $w) { throw "WORKDIR no definido. Ejecute scripts\00-prereqs.ps1 (lo pide y lo guarda en config\workdir.local)." }
    $env:WORKDIR = $w
    return $w
}

function Write-CheckResult {
    <# Emite 'PASS|FAIL <fase>: <detalle>' y sale con 0/1 (salvo -NoExit). #>
    param(
        [Parameter(Mandatory)][string]$Phase,
        [Parameter(Mandatory)][ValidateSet('PASS', 'FAIL')][string]$Status,
        [string]$Detail = '',
        [switch]$NoExit
    )
    Write-Host ("{0} {1}: {2}" -f $Status, $Phase, $Detail)
    if (-not $NoExit) {
        if ($Status -eq 'PASS') { exit 0 } else { exit 1 }
    }
}

function Assert-Secret {
    <# Verifica que existe secrets/<Name> con contenido, sin mostrarlo. #>
    param([Parameter(Mandatory)][string]$Name)
    $p = Join-Path $script:RepoRoot "secrets\$Name"
    if (-not (Test-Path $p) -or (Get-Item $p).Length -eq 0) {
        throw "Falta secrets\$Name. Copie config\secrets.example\$Name.example a secrets\$Name y rellénelo."
    }
}

function Read-SecretFile {
    <# Lee secrets/<Name> (clave=valor) a hashtable. No imprimir el resultado. #>
    param([Parameter(Mandatory)][string]$Name)
    Assert-Secret -Name $Name
    $h = @{}
    foreach ($line in Get-Content (Join-Path $script:RepoRoot "secrets\$Name")) {
        $l = $line.Trim()
        if ($l -eq '' -or $l.StartsWith('#')) { continue }
        $i = $l.IndexOf('=')
        if ($i -lt 1) { continue }
        $h[$l.Substring(0, $i).Trim()] = $l.Substring($i + 1)
    }
    return $h
}

function Get-SecretValue {
    param([hashtable]$Secret, [string]$Key, [string]$File)
    if (-not $Secret.ContainsKey($Key) -or [string]::IsNullOrEmpty($Secret[$Key])) {
        throw "secrets${File}: falta la clave '$Key'."
    }
    return $Secret[$Key]
}

function ConvertTo-WslPath {
    param([Parameter(Mandatory)][string]$Path)
    $out = & wsl.exe wslpath -a ($Path -replace '\\', '/')
    if ($LASTEXITCODE -ne 0) { throw "wslpath falló para $Path" }
    return ($out | Select-Object -First 1).Trim()
}

function Invoke-Wsl {
    <# Ejecuta un comando sh en WSL2 dentro de $env:WORKDIR (ruta Linux). -Sensitive oculta el comando en errores. #>
    param(
        [Parameter(Mandatory)][string]$Command,
        [string]$WorkDir,
        [switch]$Sensitive
    )
    $wd = if ($WorkDir) { $WorkDir } else { $env:WORKDIR }
    if (-not $wd) { throw "WORKDIR no definido (llame antes a Initialize-WorkDir)." }
    & wsl.exe bash -lc "mkdir -p '$wd' && cd '$wd' && $Command"
    if ($LASTEXITCODE -ne 0) {
        $shown = if ($Sensitive) { '(comando oculto: contiene datos sensibles)' } else { $Command }
        throw "Fallo en WSL (código $LASTEXITCODE): $shown"
    }
}

function Invoke-Kubectl {
    <# kubectl con comprobación de código de salida; devuelve la salida como texto. #>
    # Funcion simple (sin CmdletBinding): asi -o, -n, etc. llegan a kubectl y no a parametros comunes de PowerShell.
    $Arguments = $args
    $out = & kubectl @Arguments
    if ($LASTEXITCODE -ne 0) { throw "kubectl $($Arguments -join ' ') falló (código $LASTEXITCODE)" }
    return ($out -join "`n")
}

function Invoke-DbSql {
    <#
    Ejecuta SQL en el pod de la BD y devuelve la salida de sqlplus como texto.
    La contraseña se expande DENTRO del pod ($ORACLE_PWD): nunca pasa por esta sesión ni se imprime.
    [PoC] PS 5.1 elimina las comillas dobles al pasar argumentos a ejecutables nativos, lo que rompía
    las consultas (sh recibía 'echo select ...' sin comillas). El SQL viaja codificado en base64 y se
    decodifica dentro del pod, así no hay que escapar comillas ni '$'. Las dobles se envían como \".
    #>
    param(
        [Parameter(Mandatory)][string]$Sql,
        [string]$Namespace,
        [string]$Service,
        [string]$Pod = 'oracle-db-0',
        [string]$Container = 'oracle-db'
    )
    $v = Read-VersionsEnv -Require @('DB_NS', 'DB_SERVICE')
    if (-not $Namespace) { $Namespace = $v['DB_NS'] }
    if (-not $Service) { $Service = $v['DB_SERVICE'] }
    # sqlplus ejecuta el buffer solo al ver el terminador: sin ';' y con EOF no llega a ejecutar nada.
    $Sql = $Sql.TrimEnd()
    if (-not $Sql.EndsWith(';')) { $Sql += ';' }
    $b64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Sql + "`n"))
    $cmd = 'echo \"{0}\" | base64 -d | sqlplus -s -L -S \"sys/$ORACLE_PWD@//localhost:1521/{1} as sysdba\"' -f $b64, $Service
    $out = & kubectl -n $Namespace exec $Pod -c $Container -- sh -c $cmd
    if ($LASTEXITCODE -ne 0) { throw "consulta SQL en la BD falló (código $LASTEXITCODE): $out" }
    return ($out -join "`n")
}

function Get-WslKubeConfig {
    <#
    Ruta del kubeconfig DENTRO de WSL2. [PoC] En la distro de Rancher Desktop 'kubectl' es un enlace al
    binario de k3s, que usa /etc/rancher/k3s/k3s.yaml; 'helm' no lo adivina y falla con
    'dial tcp 127.0.0.1:8080: connect: connection refused'. Helm necesita KUBECONFIG explícito.
    #>
    # Sin comillas dobles directas: PS 5.1 las elimina al pasar argumentos a ejecutables nativos y
    # '[' -n ]' seria verdadero con KUBECONFIG vacio (devolveria cadena vacia en vez de la ruta).
    $p = (& wsl.exe bash -lc 'if [ -n \"$KUBECONFIG\" ]; then echo \"$KUBECONFIG\"; elif [ -f /etc/rancher/k3s/k3s.yaml ]; then echo /etc/rancher/k3s/k3s.yaml; elif [ -f \"$HOME/.kube/config\" ]; then echo \"$HOME/.kube/config\"; fi') | Select-Object -First 1
    if (-not $p) { throw "No se encontró kubeconfig dentro de WSL2; helm lo necesita (ver config\rancher-desktop.md)." }
    return $p.Trim()
}

function Test-ChildCheck {
    <# Ejecuta un script de check (hijo) y devuelve $true si salió con 0. #>
    param([Parameter(Mandatory)][string]$Script, [string[]]$Arguments = @())
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Script @Arguments
    return ($LASTEXITCODE -eq 0)
}

function Write-PocNote {
    <# Marca una desviación [PoC] con su cita oficial. #>
    param([Parameter(Mandatory)][string]$Text, [string]$Source = '')
    if ($Source) { Write-Host "[PoC] $Text (ref: $Source)" } else { Write-Host "[PoC] $Text" }
}

function ConvertTo-VersionObject {
    param([string]$Text)
    $m = [regex]::Match($Text, '\d+(\.\d+){1,3}')
    if (-not $m.Success) { return $null }
    return [version]$m.Value
}

function ConvertTo-ShSingle {
    <# Escapa un valor para ponerlo entre comillas simples en sh. #>
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Value)
    return "'" + ($Value -replace "'", "'\''") + "'"
}

function Find-WcsScript {
    <# Localiza un script oficial dentro del clon de fmw-kubernetes (ruta Linux en WSL2). #>
    param([Parameter(Mandatory)][string]$Name)
    $base = "$env:WORKDIR/fmw-kubernetes/OracleWebCenterSites/kubernetes"
    $p = (& wsl.exe bash -lc "find '$base' -name '$Name' | head -n 1") | Select-Object -First 1
    if (-not $p) { throw "No se encontró $Name en $base (¿00-prereqs.ps1 ejecutado?)" }
    return $p.Trim()
}

function Get-RenderedYaml {
    <# Lee un YAML del repo y sustituye __CLAVE__ por valores. #>
    param([Parameter(Mandatory)][string]$Path, [hashtable]$Tokens = @{})
    $t = Get-Content $Path -Raw
    foreach ($k in $Tokens.Keys) { $t = $t.Replace("__${k}__", [string]$Tokens[$k]) }
    return $t
}

function Invoke-Quiet {
    <# Ejecuta un comando nativo descartando stderr sin que $ErrorActionPreference='Stop' (PS 5.1) lo convierta en excepcion. #>
    $ErrorActionPreference = 'Continue'
    $cmd = $args[0]
    $rest = if ($args.Count -gt 1) { $args[1..($args.Count - 1)] } else { @() }
    & $cmd @rest 2>$null
}
