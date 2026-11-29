param([switch]$SetupOnly)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$version = 'rclone-v1.76.0-windows-amd64'
$archive = Join-Path $env:RUNNER_TEMP "$version.zip"
Invoke-WebRequest "https://github.com/rclone/rclone/releases/download/v1.76.0/$version.zip" -OutFile $archive
if ((Get-FileHash $archive).Hash -ine '8b4fd2737ade4e70c057ef4a49deb7cffe94b0fb9d7587c189d149823f21a1dc') { throw 'rclone digest mismatch' }
Expand-Archive $archive $env:RUNNER_TEMP
if ($SetupOnly) { return }
$rclone = Join-Path $env:RUNNER_TEMP "$version\rclone.exe"
$curl = Join-Path $env:SystemRoot 'System32\curl.exe'
& $rclone version
& $curl --version
Get-ChildItem Env: | Where-Object Name -Match '^(RCLONE_|LISTEN_)' | ForEach-Object {
    Remove-Item "Env:$($_.Name)"
}

Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class SocketEntry {
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, ExactSpelling=true, SetLastError=true)]
    static extern IntPtr CreateFileW(string path, uint access, uint share, IntPtr security, uint disposition, uint flags, IntPtr template);
    [DllImport("kernel32.dll", SetLastError=true)]
    static extern bool CloseHandle(IntPtr handle);
    public static int Open(string path, bool noFollow) {
        var handle = CreateFileW(path, 0x80000000, 7, IntPtr.Zero, 3, noFollow ? 0x02200000u : 0x02000000u, IntPtr.Zero);
        if (handle == new IntPtr(-1)) return Marshal.GetLastWin32Error();
        CloseHandle(handle);
        return 0;
    }
}
'@

function Probe($label, $config) {
    $temp = Join-Path ([IO.Path]::GetTempPath()) ('arcane-rc-' + [guid]::NewGuid().ToString().Substring(0, 6))
    [void][IO.Directory]::CreateDirectory($temp)
    $socket = Join-Path $temp 's'
    $log = Join-Path $temp 'rcd.log'
    $argsStart = @('rcd', '--rc-addr', "unix://$socket", '--rc-no-auth', '--config', $config)
    if ($config -ne 'NUL') { $argsStart += '--ask-password=false' }
    $argsStart += @('-vv', '--log-file', $log)
    $start = [Diagnostics.ProcessStartInfo]::new($rclone)
    $start.UseShellExecute = $false
    $start.RedirectStandardInput = $true
    foreach ($argument in $argsStart) { $start.ArgumentList.Add($argument) }
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $process = [Diagnostics.Process]::Start($start)
    try {
        $process.StandardInput.Close()
        $clientArgs = @('-q', '--silent', '--show-error', '--noproxy', '*', '--unix-socket', $socket,
            '--connect-timeout', '1', '--max-time', '2', '--header', 'Content-Type: application/json')
        do {
            $response = & $curl @clientArgs --data-binary '{"fixture":"windows"}' --write-out '\n%{http_code}' http://localhost/rc/noop 2>&1
            $clientExit = $LASTEXITCODE
            if (($clientExit -eq 0) -or $process.HasExited) { break }
            Start-Sleep -Milliseconds 100
        } while ($clock.Elapsed.TotalSeconds -lt 8)
        $status = if ($process.HasExited) { "exited/$($process.ExitCode)" } else { 'running' }
        "CASE=$label addr=unix://$socket bytes=$([Text.Encoding]::UTF8.GetByteCount($socket)) pid=$($process.Id) status=$status elapsed_ms=$($clock.ElapsedMilliseconds)"
        "WIN32_OPEN: follow=$([SocketEntry]::Open($socket, $false)) no_follow=$([SocketEntry]::Open($socket, $true))"
        "CURL_EXIT=$clientExit RESPONSE=$($response -join ' ')"
        if (!$process.HasExited) {
            & $rclone rc --config NUL --timeout 2s --contimeout 1s --unix-socket $socket rc/noop fixture=rclone-cli
            "RCLONE_RC_EXIT=$LASTEXITCODE"
        }
        if (($clientExit -eq 0) -and ($label -eq 'local')) {
            & $curl @clientArgs --data-binary '{}' --write-out '\n%{http_code}\n' http://localhost/config/listremotes
            "LOCAL_LIST_EXIT=$LASTEXITCODE"
        }
    } finally {
        if (!$process.HasExited) { $process.Kill(); $process.WaitForExit() }
        $process.Dispose()
        if (Test-Path $log) { Get-Content $log } else { 'No rclone log created' }
    }
}

$empty = Join-Path $env:RUNNER_TEMP 'rclone-study-empty.conf'
$local = Join-Path $env:RUNNER_TEMP 'rclone-study-local.conf'
[IO.File]::WriteAllText($empty, '')
[IO.File]::WriteAllText($local, "[local-fixture]`ntype = local`n")
Probe 'original NUL' 'NUL'
Probe 'empty' $empty
Probe 'local' $local
