$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\lib\common.ps1')
# Higiene (SC-006/SC-007): sin secretos en git, sin tags flotantes, desviaciones marcadas [PoC].
$phase = 'hygiene'
try {
    $root = Get-RepoRoot
    Push-Location $root
    $fail = @()

    if (& git ls-files secrets/) { $fail += 'git ls-files secrets/ no está vacío' }

    # Patrón de contraseña en ficheros tracked (excluye plantillas, docs/specs y este propio script)
    $pwdRegex = '(?i)password\s*[:=]\s*[^\s<$''"{(]{3,}'
    $tracked = & git ls-files | Where-Object { $_ -notmatch '^(config/secrets\.example/|specs/|\.specify/|\.claude/)' -and $_ -ne 'scripts/verify/check-hygiene.ps1' }
    foreach ($f in $tracked) {
        if (Test-Path $f -PathType Leaf) {
            $m = Select-String -Path $f -Pattern $pwdRegex -ErrorAction SilentlyContinue
            foreach ($x in $m) { $fail += "posible contraseña en ${f}:$($x.LineNumber)" }
        }
    }

    try { Read-VersionsEnv | Out-Null } catch { $fail += $_.Exception.Message }

    # Ficheros de config con desviación deben llevar [PoC]
    foreach ($f in 'config\db\10-pvc.yaml', 'config\db\30-statefulset.yaml', 'config\wcsites\create-wcsites-pv-pvc-inputs.yaml',
                   'config\wcsites\create-domain-inputs.yaml', 'config\wcsites\ingress-values.yaml', 'config\rancher-desktop.md',
                   'config\wcsites\domain-initcontainer-patch.yaml.tmpl') {
        if (-not (Test-Path $f)) { $fail += "falta $f"; continue }
        if (-not (Select-String -Path $f -Pattern '\[PoC\]' -Quiet)) { $fail += "$f sin marca [PoC]" }
    }

    Pop-Location
    if ($fail.Count -gt 0) { Write-CheckResult $phase FAIL ($fail -join '; ') }
    Write-CheckResult $phase PASS 'sin secretos en git, sin tags flotantes, desviaciones con [PoC]'
} catch {
    Write-CheckResult $phase FAIL $_.Exception.Message
}
