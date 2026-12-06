[CmdletBinding()]
param(
    [string]$MemFile = "scripts/smoke.hex",
    [string]$ExpectedFetchAddress = "8",
    [int]$MaxCycles = 2000
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot
try {
    $iverilog = Get-Command iverilog -ErrorAction SilentlyContinue
    $vvp = Get-Command vvp -ErrorAction SilentlyContinue
    if ($null -eq $iverilog -or $null -eq $vvp) {
        $wsl = Get-Command wsl.exe -ErrorAction SilentlyContinue
        if ($null -eq $wsl) {
            Write-Error @"
Icarus Verilog was not found and WSL is unavailable.

Install 'iverilog' plus 'vvp', or install an Ubuntu WSL distribution and run:
  sudo apt-get update && sudo apt-get install iverilog
"@
        }

        $wslInputPath = $repoRoot -replace '\\', '/'
        $LASTEXITCODE = 0
        $wslRootLines = & $wsl.Source wslpath -a -u $wslInputPath 2>$null
        $translateExit = $LASTEXITCODE
        $wslRoot = $wslRootLines | Select-Object -First 1
        if ($translateExit -ne 0 -or [string]::IsNullOrWhiteSpace($wslRoot)) {
            throw "Unable to translate the repository path for WSL."
        }
        $wslRoot = $wslRoot.Trim()
        & $wsl.Source -e bash -lc "cd '$wslRoot' && make test"
        if ($LASTEXITCODE -ne 0) {
            throw "WSL regression failed with exit code $LASTEXITCODE."
        }
        exit 0
    }

    $coreFile = Join-Path $repoRoot "rtl/cortex_m3_core.v"
    if (-not (Test-Path -LiteralPath $coreFile)) {
        Write-Error "RTL integration is not ready: missing $coreFile"
    }

    $rtlFiles = @(
        Get-ChildItem -LiteralPath (Join-Path $repoRoot "rtl") `
            -Recurse -Filter "*.v" |
            Sort-Object FullName |
            ForEach-Object { $_.FullName }
    )
    $simFiles = @(
        (Join-Path $repoRoot "sim/m3_memory_model.v"),
        (Join-Path $repoRoot "sim/tb_cortex_m3_core.v")
    )
    $missing = $simFiles | Where-Object { -not (Test-Path -LiteralPath $_) }
    if ($missing.Count -ne 0) {
        Write-Error "Missing simulation source(s): $($missing -join ', ')"
    }

    $outDir = Join-Path $repoRoot "sim/out"
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null
    $output = Join-Path $outDir "m3_smoke.vvp"
    $includeDir = Join-Path $repoRoot "rtl"
    $simIncludeDir = Join-Path $repoRoot "sim"

    & $iverilog.Source -g2005 -Wall -I $includeDir -I $simIncludeDir `
        -s tb_cortex_m3_core -o $output @rtlFiles @simFiles
    if ($LASTEXITCODE -ne 0) {
        throw "Icarus Verilog compilation failed with exit code $LASTEXITCODE."
    }

    $resolvedMemFile = $MemFile
    if (-not [System.IO.Path]::IsPathRooted($resolvedMemFile)) {
        $resolvedMemFile = Join-Path $repoRoot $resolvedMemFile
    }
    if (-not (Test-Path -LiteralPath $resolvedMemFile)) {
        throw "Memory image not found: $resolvedMemFile"
    }

    & $vvp.Source $output `
        "+MEMFILE=$resolvedMemFile" `
        "+EXPECT_FETCH_ADDR=$ExpectedFetchAddress" `
        "+MAX_CYCLES=$MaxCycles" `
        "+FAIL_ON_LOCKUP=1"
    if ($LASTEXITCODE -ne 0) {
        throw "Simulation failed with exit code $LASTEXITCODE."
    }
}
finally {
    Pop-Location
}

