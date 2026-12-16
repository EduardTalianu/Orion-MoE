# Warms the Windows OS file cache for the Qwen4 PLE shard in the background
# when system RAM is at least 40 GiB (mirrors Project Maya's MAYA_Q4_PLE_PREFAULT=auto).
$ErrorActionPreference = 'Stop'

$plePath = Join-Path $PSScriptRoot 'models\UD-Q4_K_M\Qwen4-35B-A3B-abliterated-UD-Q4_K_M-00002-of-00002.gguf'
if (-not (Test-Path -LiteralPath $plePath)) {
    exit 0
}

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public struct MEMORYSTATUSEX {
    public uint dwLength;
    public uint dwMemoryLoad;
    public ulong ullTotalPhys;
    public ulong ullAvailPhys;
    public ulong ullTotalPageFile;
    public ulong ullAvailPageFile;
    public ulong ullTotalVirtual;
    public ulong ullAvailVirtual;
    public ulong ullAvailExtendedVirtual;
}

public static class BetelgeuseMemInfo {
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool GlobalMemoryStatusEx(ref MEMORYSTATUSEX lpBuffer);

    public static ulong GetTotalPhysBytes() {
        var m = new MEMORYSTATUSEX();
        m.dwLength = (uint)Marshal.SizeOf(typeof(MEMORYSTATUSEX));
        return GlobalMemoryStatusEx(ref m) ? m.ullTotalPhys : 0UL;
    }
}
'@

$minTotalBytes = [uint64]40 * 1024 * 1024 * 1024
if ([BetelgeuseMemInfo]::GetTotalPhysBytes() -lt $minTotalBytes) {
    exit 0
}

[System.Diagnostics.Process]::GetCurrentProcess().PriorityClass = [System.Diagnostics.ProcessPriorityClass]::BelowNormal

$buf = New-Object byte[] (4 * 1024 * 1024)
$fs = [System.IO.FileStream]::new(
    $plePath,
    [System.IO.FileMode]::Open,
    [System.IO.FileAccess]::Read,
    [System.IO.FileShare]::ReadWrite,
    $buf.Length,
    [System.IO.FileOptions]::SequentialScan
)
try {
    while ($fs.Read($buf, 0, $buf.Length) -gt 0) { }
}
finally {
    $fs.Dispose()
}
exit 0
