param(
    [string]$PortName = $env:M3E_Z7020_UART_PORT,
    [int]$BaudRate = 115200,
    [int]$TimeoutSeconds = 30,
    [string]$ExpectedText = "Hello world"
)

$ErrorActionPreference = "Stop"
if (-not $PortName) {
    throw "Specify -PortName or set M3E_Z7020_UART_PORT."
}
$port = New-Object System.IO.Ports.SerialPort
$port.PortName = $PortName
$port.BaudRate = $BaudRate
$port.Parity = [System.IO.Ports.Parity]::None
$port.DataBits = 8
$port.StopBits = [System.IO.Ports.StopBits]::One
$port.Handshake = [System.IO.Ports.Handshake]::None
$port.DtrEnable = $false
$port.RtsEnable = $false
$port.ReadTimeout = 250

$bytes = New-Object System.Collections.Generic.List[byte]
try {
    $port.Open()
    $port.DiscardInBuffer()
    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    while ($stopwatch.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
        $available = $port.BytesToRead
        if ($available -gt 0) {
            $chunk = New-Object byte[] $available
            $read = $port.Read($chunk, 0, $available)
            for ($i = 0; $i -lt $read; $i++) {
                $bytes.Add($chunk[$i])
            }
            $text = [System.Text.Encoding]::ASCII.GetString($bytes.ToArray())
            if ($text.Contains($ExpectedText)) {
                break
            }
        }
        Start-Sleep -Milliseconds 20
    }
} finally {
    if ($port.IsOpen) {
        $port.Close()
    }
    $port.Dispose()
}

$received = [System.Text.Encoding]::ASCII.GetString($bytes.ToArray())
$raw = ($bytes | ForEach-Object { $_.ToString("X2") }) -join " "
Write-Output "M3E_Z7020_UART_PORT=$PortName BAUD=$BaudRate BYTES=$($bytes.Count)"
Write-Output "M3E_Z7020_UART_RAW=$raw"
Write-Output "M3E_Z7020_UART_TEXT=$received"
if (-not $received.Contains($ExpectedText)) {
    Write-Error "$PortName did not contain the expected text: $ExpectedText"
    exit 1
}
Write-Output "M3E_Z7020_UART_PASS=1"
