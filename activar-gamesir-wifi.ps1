#requires -Version 5.1

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RemoteScript = '/sdcard/Android/data/com.xiaoji.xtouch.google/files/xiaoji.bash'
$RemoteLog = '/data/local/tmp/com.xiaoji.xtouch.google_log.txt'
$PairCode = $null

function Invoke-Adb {
    param(
        [Parameter(Mandatory = $true)]
        [string[]] $Arguments
    )

    $output = @(& $script:AdbPath @Arguments 2>&1)
    $exitCode = $LASTEXITCODE

    [pscustomobject]@{
        ExitCode = $exitCode
        Output   = ($output -join [Environment]::NewLine).Trim()
    }
}

function ConvertTo-Endpoint {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Value,
        [Parameter(Mandatory = $true)]
        [string] $Label
    )

    $match = [regex]::Match(
        $Value.Trim(),
        '^(?<ip>(?:[0-9]{1,3}\.){3}[0-9]{1,3}):(?<port>[0-9]{1,5})$'
    )
    if (-not $match.Success) {
        throw "$Label debe tener formato IPv4:puerto."
    }

    foreach ($octet in $match.Groups['ip'].Value.Split('.')) {
        if ([int]$octet -gt 255) {
            throw "$Label no contiene una dirección IPv4 válida."
        }
    }

    $port = [int]$match.Groups['port'].Value
    if ($port -lt 1 -or $port -gt 65535) {
        throw "$Label debe usar un puerto entre 1 y 65535."
    }

    '{0}:{1}' -f $match.Groups['ip'].Value, $port
}

function Add-UniqueCandidate {
    param(
        [Parameter(Mandatory = $true)]
        [System.Collections.Generic.List[string]] $Candidates,
        [string] $Value
    )

    if (-not [string]::IsNullOrWhiteSpace($Value) -and -not $Candidates.Contains($Value)) {
        $Candidates.Add($Value)
    }
}

function Find-MdnsEndpoint {
    param(
        [string] $Listing,
        [string] $Service,
        [string] $PhoneIp
    )

    foreach ($line in ($Listing -split '\r?\n')) {
        $fields = $line.Trim() -split '\s+'
        if (
            $fields.Count -ge 3 -and
            $fields[1] -eq $Service -and
            $fields[2].StartsWith(($PhoneIp + ':'), [StringComparison]::Ordinal)
        ) {
            return $fields[2]
        }
    }

    $null
}

function Get-MdnsListing {
    $result = Invoke-Adb -Arguments @('mdns', 'services')
    $result.Output
}

function Test-AdbConnection {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Endpoint
    )

    $null = Invoke-Adb -Arguments @('connect', $Endpoint)
    $state = Invoke-Adb -Arguments @('-s', $Endpoint, 'get-state')
    $state.ExitCode -eq 0 -and $state.Output -eq 'device'
}

try {
    $adbCommand = Get-Command adb -CommandType Application -ErrorAction SilentlyContinue
    if ($null -eq $adbCommand) {
        throw 'No encuentro adb. Instala Android SDK Platform-Tools y agrega adb al PATH.'
    }
    $script:AdbPath = $adbCommand.Source

    Write-Host '=== Activar GameSir / V-Touch por Wi-Fi (PowerShell) ==='
    Write-Host 'La PC y el celular deben estar en la misma Wi-Fi.'
    Write-Host 'Ingresa los dos IP:puerto en cualquier orden.'
    Write-Host ''

    $endpoint1 = ConvertTo-Endpoint (Read-Host 'Primer IP:puerto') 'El primer dato'
    $endpoint2 = ConvertTo-Endpoint (Read-Host 'Segundo IP:puerto') 'El segundo dato'

    if ($endpoint1 -eq $endpoint2) {
        throw 'Ingresa dos puertos distintos.'
    }

    $phoneIp = $endpoint1.Substring(0, $endpoint1.LastIndexOf(':'))
    $secondPhoneIp = $endpoint2.Substring(0, $endpoint2.LastIndexOf(':'))
    if ($phoneIp -ne $secondPhoneIp) {
        throw 'Los dos puertos deben pertenecer a la misma IP del celular.'
    }

    $startResult = Invoke-Adb -Arguments @('start-server')
    if ($startResult.ExitCode -ne 0) {
        throw "No pude iniciar adb. $($startResult.Output)"
    }

    $mdnsListing = Get-MdnsListing
    $mdnsConnect = Find-MdnsEndpoint $mdnsListing '_adb-tls-connect._tcp' $phoneIp

    $connectCandidates = [System.Collections.Generic.List[string]]::new()
    Add-UniqueCandidate $connectCandidates $mdnsConnect
    Add-UniqueCandidate $connectCandidates $endpoint1
    Add-UniqueCandidate $connectCandidates $endpoint2

    $device = $null
    foreach ($endpoint in $connectCandidates) {
        if (Test-AdbConnection $endpoint) {
            $device = $endpoint
            break
        }
    }

    if ([string]::IsNullOrWhiteSpace($device)) {
        $secureCode = Read-Host 'Código temporal de seis dígitos (no se muestra)' -AsSecureString
        $codePointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureCode)
        try {
            $PairCode = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($codePointer)
        }
        finally {
            [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($codePointer)
            $secureCode.Dispose()
        }

        if ($PairCode -notmatch '^[0-9]{6}$') {
            throw 'El código debe tener seis dígitos. Abre de nuevo el diálogo de emparejamiento para obtener uno vigente.'
        }

        $mdnsPair = Find-MdnsEndpoint $mdnsListing '_adb-tls-pairing._tcp' $phoneIp
        $pairCandidates = [System.Collections.Generic.List[string]]::new()
        Add-UniqueCandidate $pairCandidates $mdnsPair
        Add-UniqueCandidate $pairCandidates $endpoint1
        Add-UniqueCandidate $pairCandidates $endpoint2

        $pairedEndpoint = $null
        foreach ($endpoint in $pairCandidates) {
            $pairResult = Invoke-Adb -Arguments @('pair', $endpoint, $PairCode)
            if ($pairResult.ExitCode -eq 0) {
                if (-not [string]::IsNullOrWhiteSpace($pairResult.Output)) {
                    Write-Host $pairResult.Output
                }
                $pairedEndpoint = $endpoint
                break
            }

            Write-Host "No era el puerto de emparejamiento: $endpoint"
        }
        $PairCode = $null

        if ([string]::IsNullOrWhiteSpace($pairedEndpoint)) {
            throw 'No pude emparejar. Abre de nuevo la ventana de emparejamiento y usa el código vigente.'
        }

        $mdnsListing = Get-MdnsListing
        $mdnsConnect = Find-MdnsEndpoint $mdnsListing '_adb-tls-connect._tcp' $phoneIp
        $connectCandidates = [System.Collections.Generic.List[string]]::new()
        Add-UniqueCandidate $connectCandidates $mdnsConnect
        Add-UniqueCandidate $connectCandidates $endpoint1
        Add-UniqueCandidate $connectCandidates $endpoint2

        foreach ($endpoint in $connectCandidates) {
            if ($endpoint -eq $pairedEndpoint) {
                continue
            }
            if (Test-AdbConnection $endpoint) {
                $device = $endpoint
                break
            }
        }
    }

    if ([string]::IsNullOrWhiteSpace($device)) {
        throw 'No pude conectar ADB. Revisa que Depuración inalámbrica siga activa y que ambos estén en la misma Wi-Fi.'
    }

    Write-Host "ADB conectado a $device"
    $scriptCheck = Invoke-Adb -Arguments @('-s', $device, 'shell', 'test', '-r', $RemoteScript)
    if ($scriptCheck.ExitCode -ne 0) {
        throw 'No encuentro el activador de GameSir en el celular.'
    }

    Write-Host '[1/2] Activando GameSir / V-Touch...'
    $activation = Invoke-Adb -Arguments @(
        '-s', $device, 'shell', 'sh', $RemoteScript, 'pc', 'pc', '1.2.3'
    )
    if ($activation.ExitCode -ne 0) {
        throw "Falló el activador remoto. $($activation.Output)"
    }
    if (-not [string]::IsNullOrWhiteSpace($activation.Output)) {
        Write-Host $activation.Output
    }

    Start-Sleep -Seconds 1
    $logResult = Invoke-Adb -Arguments @('-s', $device, 'shell', 'tail', '-n', '10', $RemoteLog)
    $log = $logResult.Output
    Write-Host '[2/2] Registro del teléfono:'
    Write-Host $log

    if ($log -match '(?i)xiaoji server start success') {
        Write-Host 'OK. El servidor GameSir/V-Touch está activo; prueba el joystick en GameSir.'
        Write-Host 'Si reinicias el celular, vuelve a ejecutar este script.'
    }
    else {
        throw "No pude confirmar 'xiaoji server start success' en el registro."
    }
}
catch {
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
finally {
    $PairCode = $null
}
