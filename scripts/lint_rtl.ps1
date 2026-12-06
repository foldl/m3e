[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot
try {
    $rtlFiles = @(
        Get-ChildItem -LiteralPath (Join-Path $repoRoot "rtl") `
            -Recurse -Filter "*.v" |
            Sort-Object FullName |
            ForEach-Object { $_.FullName }
    )
    if ($rtlFiles.Count -eq 0) {
        Write-Error "No synthesizable RTL files were found under rtl/."
    }

    $verilator = Get-Command verilator -ErrorAction SilentlyContinue
    if ($null -ne $verilator) {
        Write-Host "Running Verilator lint..."
        & $verilator.Source --lint-only -Wall -Wno-DECLFILENAME `
            --top-module cortex_m3_core `
            -I (Join-Path $repoRoot "rtl") `
            -I (Join-Path $repoRoot "sim") @rtlFiles
        if ($LASTEXITCODE -ne 0) {
            throw "Verilator lint failed with exit code $LASTEXITCODE."
        }
        Write-Host "PASS: Verilator lint"
        exit 0
    }

    $iverilog = Get-Command iverilog -ErrorAction SilentlyContinue
    if ($null -ne $iverilog) {
        Write-Host "Verilator not found; running Icarus syntax/elaboration check..."
        & $iverilog.Source -g2005 -Wall -tnull `
            -I (Join-Path $repoRoot "rtl") `
            -I (Join-Path $repoRoot "sim") `
            -s cortex_m3_core @rtlFiles
        if ($LASTEXITCODE -ne 0) {
            throw "Icarus elaboration failed with exit code $LASTEXITCODE."
        }
        Write-Host "PASS: Icarus elaboration"
        exit 0
    }

    $wsl = Get-Command wsl.exe -ErrorAction SilentlyContinue
    if ($null -ne $wsl) {
        $wslRoot = (& $wsl.Source -e bash -lc "wslpath -a '$repoRoot'").Trim()
        if ($LASTEXITCODE -ne 0) {
            throw "Unable to translate the repository path for WSL."
        }
        Write-Host "Running Icarus elaboration in WSL..."
        & $wsl.Source -e bash -lc "cd '$wslRoot' && iverilog -g2005 -Wall -I rtl -I sim -s cortex_m3_core -tnull `$(find rtl -name '*.v' -print)"
        if ($LASTEXITCODE -ne 0) {
            throw "Icarus elaboration failed with exit code $LASTEXITCODE."
        }
        Write-Host "PASS: Icarus elaboration"
        exit 0
    }

    Write-Error @"
No RTL lint tool was found.

Install Verilator for lint checks, or Icarus Verilog for the fallback
elaboration check. Nothing was installed automatically.
"@
}
finally {
    Pop-Location
}

