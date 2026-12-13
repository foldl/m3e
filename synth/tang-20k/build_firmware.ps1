param(
    [string]$CmsisDir = $env:CMSIS_DIR,
    [string]$Distro = $env:WSL_DISTRO_NAME,
    [uint32]$SysclkHz = 13500000,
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
if ([string]::IsNullOrWhiteSpace($Distro)) {
    throw "Set WSL_DISTRO_NAME or pass -Distro with the WSL distribution name."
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

$simBuildDir = "$repoWsl/build/tang20k_sim"
$flashBuildDir = "$repoWsl/build/tang20k_flash"
$bootBuildDir = "$repoWsl/build/tang20k_boot"
$firmwareHex = "$repoWsl/synth/tang-20k/src/firmware.hex"
$firmwareBytesHex =
    "$repoWsl/synth/tang-20k/impl/firmware_bytes.hex"
$flashImage = "$repoWsl/synth/tang-20k/impl/w25q64.bin"
$sysclkHzMake = "${SysclkHz}UL"

if ($Clean) {
    foreach ($cleanDir in @($simBuildDir, $flashBuildDir, $bootBuildDir)) {
        & wsl.exe -d $Distro -- make -C "$repoWsl/sdk" clean `
            "CMSIS_DIR=$cmsisWsl" `
            "BUILD_DIR=$cleanDir"
        if ($LASTEXITCODE -ne 0) { throw "SDK clean failed." }
    }
}

# Keep a RAM-linked hello image for the cacheless simulation bench.
& wsl.exe -d $Distro -- make -C "$repoWsl/sdk" `
    "CMSIS_DIR=$cmsisWsl" `
    "BUILD_DIR=$simBuildDir" `
    "SYSCLK_HZ=$sysclkHzMake" `
    "OUT_STEM=$simBuildDir/firmware" `
    "FIRMWARE_HEX=$simBuildDir/firmware.hex" `
    "FIRMWARE_BYTES_HEX=$simBuildDir/firmware_bytes.hex"
if ($LASTEXITCODE -ne 0) { throw "SDK simulation firmware build failed." }

# The deployable application is linked for the W25Q64 XIP window.
& wsl.exe -d $Distro -- make -C "$repoWsl/sdk" `
    "CMSIS_DIR=$cmsisWsl" `
    "BUILD_DIR=$flashBuildDir" `
    "SYSCLK_HZ=$sysclkHzMake" `
    "LDSCRIPT=linker/m3e_flash.ld" `
    "OUT_STEM=$flashBuildDir/firmware" `
    "FIRMWARE_HEX=$flashBuildDir/firmware.hex" `
    "FIRMWARE_BYTES_HEX=$flashBuildDir/firmware_bytes.hex"
if ($LASTEXITCODE -ne 0) { throw "SDK flash firmware build failed." }

$bootScript = "mkdir -p '$bootBuildDir' && " +
    "arm-none-eabi-gcc -mcpu=cortex-m3 -mthumb -nostdlib -nostartfiles " +
    "-T '$repoWsl/sdk/linker/m3e_boot.ld' " +
    "'$repoWsl/examples/flash_boot/boot.S' " +
    "-o '$bootBuildDir/boot.elf' && " +
    "arm-none-eabi-objcopy -O binary " +
    "'$bootBuildDir/boot.elf' '$bootBuildDir/boot.bin' && " +
    "cp '$flashBuildDir/firmware.bin' '$flashImage' && " +
    "python3 '$repoWsl/sdk/tools/bin_to_hex.py' " +
    "'$bootBuildDir/boot.bin' '$firmwareHex' '$firmwareBytesHex'"

& wsl.exe -d $Distro -- bash -lc $bootScript
if ($LASTEXITCODE -ne 0) { throw "Flash boot image build failed." }

Write-Output "Built RAM simulation image, W25Q64 application, and boot stub."
Write-Output "DAP flash image: synth/tang-20k/impl/w25q64.bin"
