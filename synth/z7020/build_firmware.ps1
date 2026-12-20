param(
    [string]$CmsisDir = $env:CMSIS_DIR,
    [string]$Distro = $env:WSL_DISTRO_NAME,
    [string]$AppDir = "",
    [uint32]$SysclkHz = 20000000,
    [switch]$Clean
)

$ErrorActionPreference = "Stop"
$sourceDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = Split-Path -Parent (Split-Path -Parent $sourceDir)

if ([string]::IsNullOrWhiteSpace($AppDir)) {
    $AppDir = Join-Path $repoRoot "examples\hello_world"
}
if ([string]::IsNullOrWhiteSpace($CmsisDir)) {
    throw "Set CMSIS_DIR or pass -CmsisDir with the CMSIS Include directory."
}
if (-not (Test-Path -LiteralPath $CmsisDir -PathType Container)) {
    throw "CMSIS Include directory was not found."
}
if (-not (Test-Path -LiteralPath $AppDir -PathType Container)) {
    throw "Application directory was not found."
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
$appWsl = ConvertTo-WslPath $AppDir
$flashImage = $repoWsl + "/synth/z7020/impl/w25q64.bin"
$simBuildDir = "$repoWsl/build/z7020_sim"
$flashBuildDir = "$repoWsl/build/z7020_flash"
$bootBuildDir = "$repoWsl/build/z7020_boot"
$bootloaderMem = $repoWsl + "/synth/z7020/src/bootloader.mem"
$sysclkHzMake = "${SysclkHz}UL"

if ($Clean) {
    foreach ($cleanDir in @($simBuildDir, $flashBuildDir, $bootBuildDir)) {
        & wsl.exe -d $Distro -- make -C "$repoWsl/sdk" clean `
            "CMSIS_DIR=$cmsisWsl" `
            "BUILD_DIR=$cleanDir"
        if ($LASTEXITCODE -ne 0) { throw "SDK clean failed." }
    }
}

# Keep a RAM-linked hello image for register-level simulations.
& wsl.exe -d $Distro -- make -C "$repoWsl/sdk" `
    "CMSIS_DIR=$cmsisWsl" `
    "APP_DIR=$appWsl" `
    "BUILD_DIR=$simBuildDir" `
    "SYSCLK_HZ=$sysclkHzMake" `
    "OUT_STEM=$simBuildDir/firmware" `
    "FIRMWARE_HEX=$simBuildDir/firmware.hex" `
    "FIRMWARE_BYTES_HEX=$simBuildDir/firmware_bytes.hex"
if ($LASTEXITCODE -ne 0) { throw "SDK simulation firmware build failed." }

# The deployable application is linked for the W25Q64 XIP window at
# 0x00010000. This binary is what the DAP programming tool writes to flash.
& wsl.exe -d $Distro -- make -C "$repoWsl/sdk" `
    "CMSIS_DIR=$cmsisWsl" `
    "APP_DIR=$appWsl" `
    "BUILD_DIR=$flashBuildDir" `
    "SYSCLK_HZ=$sysclkHzMake" `
    "LDSCRIPT=linker/m3e_flash.ld" `
    "OUT_STEM=$flashBuildDir/firmware" `
    "FIRMWARE_HEX=$flashBuildDir/firmware.hex" `
    "FIRMWARE_BYTES_HEX=$flashBuildDir/firmware_bytes.hex"
if ($LASTEXITCODE -ne 0) { throw "SDK flash firmware build failed." }

# Compile the reset/ICache/jump handler into the fixed-size initialization file
# for the writable 4 KiB boot RAM and keep a binary image for DAP updates. The
# application image is copied separately for Flash programming.
$buildBootAndImage = "mkdir -p '$bootBuildDir' '$repoWsl/synth/z7020/impl' && " +
    "arm-none-eabi-gcc -mcpu=cortex-m3 -mthumb -nostdlib -nostartfiles " +
    "-T '$repoWsl/sdk/linker/m3e_boot.ld' " +
    "'$repoWsl/examples/flash_boot/boot.S' " +
    "-o '$bootBuildDir/boot.elf' && " +
    "arm-none-eabi-objcopy -O binary " +
    "'$bootBuildDir/boot.elf' '$bootBuildDir/boot.bin' && " +
    "python3 '$repoWsl/sdk/tools/bin_to_init_hex.py' " +
    "'$bootBuildDir/boot.bin' '$bootloaderMem' --words 1024 --fill 1 && " +
    "cp '$bootBuildDir/boot.bin' '$repoWsl/synth/z7020/impl/bootloader.bin' && " +
    "cp '$flashBuildDir/firmware.bin' '$flashImage'"

& wsl.exe -d $Distro -- bash -lc $buildBootAndImage
if ($LASTEXITCODE -ne 0) { throw "Boot RAM and flash image build failed." }

$flashImageNative = Join-Path $sourceDir "impl\w25q64.bin"
if (-not (Test-Path -LiteralPath $flashImageNative -PathType Leaf)) {
    throw "The generated flash image was not found."
}

Write-Output "Built bootloader images and W25Q64 application."
Write-Output "Application: $AppDir"
Write-Output "Boot RAM init data: synth/z7020/src/bootloader.mem"
Write-Output "DAP bootloader image: synth/z7020/impl/bootloader.bin"
Write-Output "DAP flash image: synth/z7020/impl/w25q64.bin"
