param(
    [string]$CmsisDir = $env:CMSIS_DIR,
    [string]$Distro = "Ubuntu",
    [uint32]$SysclkHz = 27000000,
    [switch]$Clean
)

$ErrorActionPreference = "Stop"
$sourceDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = Split-Path -Parent (Split-Path -Parent $sourceDir)

if ([string]::IsNullOrWhiteSpace($CmsisDir)) {
    throw "Set CMSIS_DIR or pass -CmsisDir with the CMSIS Include directory."
}
if (-not (Test-Path -LiteralPath $CmsisDir -PathType Container)) {
    throw "CMSIS Include directory was not found."
}
if (-not (Get-Command wsl.exe -ErrorAction SilentlyContinue)) {
    throw "WSL is required to run the SDK build."
}

function ConvertTo-WslPath([string]$Path) {
    $nativePath = $Path.Replace('\', '/')
    $result = & wsl.exe -d $Distro -- wslpath -a $nativePath
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to translate a path into WSL form."
    }
    return ($result | Out-String).Trim()
}

$repoWsl = ConvertTo-WslPath $repoRoot
$cmsisWsl = ConvertTo-WslPath $CmsisDir

$buildDir = "$repoWsl/build/tang20k_hello"
$firmwareHex = "$repoWsl/synth/tang-20k/src/firmware.hex"
$firmwareBytesHex =
    "$repoWsl/synth/tang-20k/impl/firmware_bytes.hex"
$sysclkHzMake = "${SysclkHz}UL"

if ($Clean) {
    & wsl.exe -d $Distro -- make -C "$repoWsl/sdk" clean `
        "CMSIS_DIR=$cmsisWsl" `
        "BUILD_DIR=$buildDir"
    if ($LASTEXITCODE -ne 0) { throw "SDK clean failed." }
}

& wsl.exe -d $Distro -- make -C "$repoWsl/sdk" `
    "CMSIS_DIR=$cmsisWsl" `
    "BUILD_DIR=$buildDir" `
    "SYSCLK_HZ=$sysclkHzMake" `
    "FIRMWARE_HEX=$firmwareHex" `
    "FIRMWARE_BYTES_HEX=$firmwareBytesHex"
if ($LASTEXITCODE -ne 0) { throw "SDK firmware build failed." }

Write-Output "Built C firmware for examples/hello_world."
