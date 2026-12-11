param(
    [Parameter(Mandatory)][ValidateSet('start', 'stop', 'status')][string]$Action,
    [ValidateRange(1, 2)][int]$Replicas = 1,
    [switch]$WithDb,
    [int]$TimeoutMinutes = 20
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib\common.ps1')
# Arranque/parada rápidos de OWCS sin borrar nada (datos, PV/PVC y BD se conservan).
# Mecanismo: spec.serverStartPolicy del Domain (Never/IfNeeded), gestionado por el operador.
# ref: https://oracle.github.io/weblogic-kubernetes-operator/managing-domains/domain-lifecycle/startup/
#   start  : arranca la BD si está parada, fija el cluster a -Replicas (por defecto 1), pone IfNeeded y espera
#            Admin + managed 1/1. [PoC] 1 managed por defecto: con 2 la máquina de 32 GB se satura (requests ~90 %).
#            -Replicas 2 solo bajo petición expresa.
#   stop   : pone Never y espera a que no quede ningún pod de servidor. -WithDb además para la BD (libera RAM).
#   status : muestra política, réplicas, pods y BD (solo lectura).
# [PoC] El operador tarda 1-2 min en reaccionar a cada cambio; el script solo espera, no reintenta parches.
$phase = 'owcs'

function Get-ServerPods {
    param([string]$Ns, [string]$Uid)
    $items = (Invoke-Kubectl -n $Ns get pods -o json | ConvertFrom-Json).items
    return @($items | Where-Object { $_.metadata.labels.'weblogic.domainUID' -eq $Uid -and $_.metadata.labels.'weblogic.serverName' })
}

function Test-PodReady {
    param($Pod)
    $notReady = @($Pod.status.containerStatuses | Where-Object { -not $_.ready }).Count
    return ($Pod.status.phase -eq 'Running' -and $notReady -eq 0)
}

function Set-StartPolicy {
    <# [PoC] Parche desde fichero: PS 5.1 elimina las comillas dobles del JSON pasado como argumento nativo. Sin BOM. #>
    param([string]$Ns, [string]$Uid, [string]$Policy)
    $tmp = Join-Path ([IO.Path]::GetTempPath()) "owcs-policy-$([guid]::NewGuid().ToString('N')).json"
    try {
        [IO.File]::WriteAllText($tmp, ('{{"spec":{{"serverStartPolicy":"{0}"}}}}' -f $Policy), (New-Object Text.UTF8Encoding($false)))
        Invoke-Kubectl -n $Ns patch domain $Uid --type merge --patch-file $tmp | Out-Null
    } finally {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
    }
}

function Get-DbReady {
    param([string]$Ns)
    $r = Invoke-Kubectl -n $Ns get statefulset oracle-db -o jsonpath='{.status.readyReplicas}'
    return ([int]($(if ($r) { $r } else { 0 })) -ge 1)
}

function Wait-Until {
    param([scriptblock]$Condition, [string]$What, [int]$Minutes)
    $deadline = (Get-Date).AddMinutes($Minutes)
    $last = ''
    while ($true) {
        $state = & $Condition
        if ($state.Done) { return }
        if ($state.Text -ne $last) { Write-Host "  ... $($state.Text)"; $last = $state.Text }
        if ((Get-Date) -gt $deadline) { throw "tiempo agotado ($Minutes min) esperando: $What. Último estado: $($state.Text)" }
        Start-Sleep -Seconds 10
    }
}

try {
    $v = Read-VersionsEnv -Require @('WCSITES_NS', 'DB_NS', 'DOMAIN_UID')
    $ns = $v['WCSITES_NS']; $dbNs = $v['DB_NS']; $uid = $v['DOMAIN_UID']
    $cluster = "$uid-wcsites-cluster"

    switch ($Action) {
        'status' {
            $policy = Invoke-Kubectl -n $ns get domain $uid -o jsonpath='{.spec.serverStartPolicy}'
            $reps = Invoke-Kubectl -n $ns get cluster $cluster -o jsonpath='{.spec.replicas}'
            $pods = Get-ServerPods -Ns $ns -Uid $uid
            $ready = @($pods | Where-Object { Test-PodReady $_ }).Count
            $db = if (Get-DbReady -Ns $dbNs) { 'arriba' } else { 'parada' }
            Write-Host "Política del dominio: $policy | réplicas del cluster: $reps | BD: $db"
            Invoke-Kubectl -n $ns get pods --no-headers | Write-Host
            Write-CheckResult $phase PASS "status: $ready/$(@($pods).Count) servidores 1/1, política $policy, réplicas $reps, BD $db"
        }

        'stop' {
            Write-Host "Parando OWCS (serverStartPolicy=Never)..."
            Set-StartPolicy -Ns $ns -Uid $uid -Policy 'Never'
            Wait-Until -What 'que no queden pods de servidor' -Minutes $TimeoutMinutes -Condition {
                $p = Get-ServerPods -Ns $ns -Uid $uid
                @{ Done = (@($p).Count -eq 0); Text = "quedan $(@($p).Count) pod(s): $((@($p) | ForEach-Object { $_.metadata.name }) -join ', ')" }
            }
            if ($WithDb) {
                Write-Host "Parando la BD (oracle-db a 0 réplicas)..."
                Invoke-Kubectl -n $dbNs scale statefulset oracle-db --replicas=0 | Out-Null
            }
            $dbMsg = if ($WithDb) { 'BD parada' } else { 'BD sigue arriba' }
            Write-CheckResult $phase PASS "stop: dominio parado, $dbMsg. Datos y volúmenes intactos"
        }

        'start' {
            if (-not (Get-DbReady -Ns $dbNs)) {
                Write-Host "Arrancando la BD (oracle-db a 1 réplica)..."
                Invoke-Kubectl -n $dbNs scale statefulset oracle-db --replicas=1 | Out-Null
                Wait-Until -What 'BD Ready' -Minutes $TimeoutMinutes -Condition {
                    @{ Done = (Get-DbReady -Ns $dbNs); Text = 'BD arrancando' }
                }
            }
            # Siempre se fija el cluster a $Replicas (1 por defecto): si antes se escaló a 2, el arranque
            # no debe heredarlo y saturar la máquina.
            if ($Replicas -gt 1) {
                Write-Warning "Arrancando con $Replicas managed: los requests del nodo rondan el 90 % y la máquina puede saturarse. CAS con N>1 sin validar (ver docs/procedimiento.md)."
            }
            $current = Invoke-Kubectl -n $ns get cluster $cluster -o jsonpath='{.spec.replicas}'
            if ("$current" -ne "$Replicas") {
                Write-Host "Ajustando el cluster de $current a $Replicas réplica(s)..."
                Invoke-Kubectl -n $ns scale cluster $cluster --replicas=$Replicas | Out-Null
            }
            $target = [int](Invoke-Kubectl -n $ns get cluster $cluster -o jsonpath='{.spec.replicas}')
            Write-Host "Arrancando OWCS (serverStartPolicy=IfNeeded, $target managed)..."
            Set-StartPolicy -Ns $ns -Uid $uid -Policy 'IfNeeded'
            Wait-Until -What "Admin y $target managed 1/1" -Minutes $TimeoutMinutes -Condition {
                $p = Get-ServerPods -Ns $ns -Uid $uid
                $adm = @($p | Where-Object { $_.metadata.name -like '*adminserver' -and (Test-PodReady $_) }).Count
                $mng = @($p | Where-Object { $_.metadata.name -like '*wcsites-server*' -and (Test-PodReady $_) }).Count
                @{ Done = ($adm -ge 1 -and $mng -ge $target); Text = "Admin listo: $adm/1, managed listos: $mng/$target" }
            }
            Write-CheckResult $phase PASS "start: Admin y $target managed 1/1. Compruebe con scripts\verify\check-domain.ps1"
        }
    }
} catch {
    Write-CheckResult $phase FAIL $_.Exception.Message
}

