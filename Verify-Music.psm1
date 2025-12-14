function Invoke-VerifyMusic {
    [CmdletBinding()]
    param(
        [string]$PathBase = ([Environment]::GetFolderPath('Music')),
        [int]$ProgressEvery = 200,
        [switch]$Details
    )

    $Index = Join-Path $PathBase ".index"
    $Snap  = Join-Path $PathBase ".snapshots"
    $HashFile = Join-Path $Index "musica.sha256"

    New-Item -ItemType Directory -Force -Path $Index | Out-Null
    New-Item -ItemType Directory -Force -Path $Snap  | Out-Null

    if (!(Test-Path -LiteralPath $HashFile)) {
        Write-Error "musica.sha256 not found at $HashFile"
        return
    }

    Set-Location $PathBase

    Write-Host "==> Verifying integrity against musica.sha256..."

    $swVerify = [System.Diagnostics.Stopwatch]::StartNew()

    $errors = 0
    $ok = 0
    $missing = 0
    $corrupt = 0
    $parseSkipped = 0
    $count = 0
    $total = (Get-Content -LiteralPath $HashFile | Measure-Object -Line).Lines

    Get-Content -LiteralPath $HashFile | ForEach-Object {
        $count++

        if ($_ -match '^([a-f0-9]{64})\s+(.*)$') {
            $hash = $matches[1]
            $file = $matches[2]

            if (Test-Path -LiteralPath $file) {
                $calc = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLower()
                if ($calc -ne $hash) {
                    Write-Host "CORRUPT ON PC:" $file -ForegroundColor Red
                    $errors++
                    $corrupt++
                }
                else {
                    $ok++
                    if ($Details) {
                        Write-Host "OK:" $file
                    }
                }
            }
            else {
                Write-Host "MISSING ON PC:" $file -ForegroundColor Yellow
                $errors++
                $missing++
            }
        }
        else {
            $parseSkipped++
        }

        if ($ProgressEvery -gt 0 -and ($count % $ProgressEvery -eq 0)) {
            Write-Host "[..] Verify progress: $count/$total (ok=$ok corrupt=$corrupt missing=$missing skipped=$parseSkipped)"
        }
    }

    $swVerify.Stop()
    Write-Host "==> Verify summary: total=$total ok=$ok corrupt=$corrupt missing=$missing skipped=$parseSkipped time=$($swVerify.Elapsed.ToString())"

    Write-Host "==> Writing snapshot of current hashes..."

    $Date = Get-Date -Format "yyyy-MM-dd_HH-mm"
    $SnapFile = Join-Path $Snap "$Date.hashes"

    $baseLen = $PathBase.TrimEnd('\').Length + 1

    $swSnap = [System.Diagnostics.Stopwatch]::StartNew()
    $snapCount = 0

    Get-ChildItem -Recurse -File |
        Where-Object {
            $_.FullName -notlike "$Index\*" -and
            $_.FullName -notlike "$Snap\*"
        } |
        ForEach-Object {
            $snapCount++

            $full = $_.FullName
            if ($full.Length -ge $baseLen) {
                $rel = ".\" + $full.Substring($baseLen)
                $h = Get-FileHash -LiteralPath $full -Algorithm SHA256
                "{0}  {1}" -f $h.Hash.ToLower(), $rel
            }

            if ($ProgressEvery -gt 0 -and ($snapCount % $ProgressEvery -eq 0)) {
                Write-Host "[..] Snapshot progress: $snapCount files (time=$($swSnap.Elapsed.ToString()))"
            }
        } |
        Out-File -Encoding UTF8 $SnapFile

    $swSnap.Stop()
    Write-Host "==> Snapshot summary: files=$snapCount time=$($swSnap.Elapsed.ToString())"

    Write-Host "✔ Verification completed ($errors issues)"
}

Export-ModuleMember -Function Invoke-VerifyMusic
