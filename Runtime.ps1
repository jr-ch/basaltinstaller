# Basalt Portable 2.5.1 - runtime supervision (Windows PowerShell 5.1)
# Dot-sourced by Installer.ps1. No external modules, no elevation.
function Get-RuntimeNames([string]$root) {
    $path = [IO.Path]::GetFullPath($root).TrimEnd('\').ToUpperInvariant()
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $key = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($sid + '|' + $path))).Replace('-','') }
    finally { $sha.Dispose() }
    $prefix = 'Local\BasaltPortable-' + $key
    return @{ Launch=$prefix+'-Launch'; Run=$prefix+'-Run'; Ready=$prefix+'-Ready'; Stop=$prefix+'-Stop' }
}
function Open-RuntimeEvent([string]$name) {
    try { return [Threading.EventWaitHandle]::OpenExisting($name) }
    catch [Threading.WaitHandleCannotBeOpenedException] { return $null }
}
function Enter-RuntimeMutex($mutex) {
    try { return $mutex.WaitOne(0) }
    catch [Threading.AbandonedMutexException] { return $true }
}
function Write-RuntimeLog([string]$file,[string]$message) {
    $line = '{0:yyyy-MM-dd HH:mm:ss} {1}' -f (Get-Date),$message
    Add-Content -LiteralPath $file -Value $line -Encoding UTF8
    Write-Host $line
}
function Get-RuntimeListeners {
    # Check only the fixed ports of this installation. Do not stop other listeners.
    @(Get-NetTCPConnection -State Listen -ErrorAction Stop | Where-Object { $_.LocalPort -in @($script:ApiPort,$script:WebPort) })
}
# Match only the exact server executable and command line of this installation.
# Unknown or inaccessible owners are never eligible for termination.
function Get-RuntimeBasePython([string]$root,[string]$engine) {
    $cfgFile = Join-Path $engine '.venv\pyvenv.cfg'
    if (!(Test-Path -LiteralPath $cfgFile -PathType Leaf)) { throw 'Missing Python environment configuration.' }
    $homeLine = Get-Content -LiteralPath $cfgFile | Where-Object { $_ -match '^\s*home\s*=' } | Select-Object -First 1
    if (!$homeLine) { throw 'Python home missing in pyvenv.cfg.' }
    $base = [IO.Path]::GetFullPath((Join-Path (($homeLine -split '=',2)[1].Trim()) 'python.exe'))
    $prefix = [IO.Path]::GetFullPath((Join-Path $root 'runtime\python')).TrimEnd('\') + '\'
    if (!$base.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -or !(Test-Path -LiteralPath $base -PathType Leaf)) {
        throw 'Python home is not a local managed Python installation. Run Setup to repair it.'
    }
    return $base
}
function Get-RuntimeOwner([string]$root,$listener) {
    $ownerId = [int]$listener.OwningProcess
    $info = Get-CimInstance Win32_Process -Filter "ProcessId=$ownerId" -ErrorAction SilentlyContinue
    $own = $false
    if ($info -and $info.ExecutablePath -and $info.CommandLine -and $listener.LocalAddress -eq '127.0.0.1' -and $listener.LocalPort -eq $script:WebPort) {
        try {
            $cfg = Get-Content -LiteralPath (Join-Path $root 'config.json') -Raw | ConvertFrom-Json
            $engine = Join-Path $root $cfg.engine
            $base = Get-RuntimeBasePython $root $engine
            $venv = Join-Path $engine '.venv\Scripts\python.exe'
            $path = [IO.Path]::GetFullPath($info.ExecutablePath)
            if ($path -ieq $base -or $path -ieq $venv) {
                $escaped = [regex]::Escape($path)
                # Accept only exact historical or current web-server arguments.
                $own = $info.CommandLine -match ('^\s*(?:"'+$escaped+'"|'+$escaped+')\s+(?:-u\s+)?-m\s+http\.server\s+'+$script:WebPort+'\s+--bind\s+127\.0\.0\.1\s*$')
                if (!$own) {
                    $webScript = [regex]::Escape((Join-Path $root 'WebServer.py'))
                    $own = $info.CommandLine -match ('^\s*(?:"'+$escaped+'"|'+$escaped+')\s+-u\s+(?:"'+$webScript+'"|'+$webScript+')\s+'+$script:WebPort+'\s*$')
                }
            }
        } catch { $own = $false }
    }
    return [pscustomobject]@{Port=$listener.LocalPort; Address=$listener.LocalAddress; Id=$ownerId; Info=$info; Own=$own}
}
function Show-RuntimeOwner($owner) {
    $name = if ($owner.Info) { $owner.Info.Name } else { '(unknown)' }
    $path = if ($owner.Info -and $owner.Info.ExecutablePath) { $owner.Info.ExecutablePath } else { '(unavailable)' }
    Write-Host ('Port {0} ({1}): PID {2}, {3}' -f $owner.Port,$owner.Address,$owner.Id,$name) -ForegroundColor Yellow
    Write-Host "  Path: $path"
    if ($owner.Own) { Write-Host '  Matches this installation''s Python web server.' }
    else { Write-Host '  Not eligible for automatic cleanup.' }
}
function Resolve-RuntimeConflicts([string]$root,[switch]$OfferCleanup) {
    $listeners = @(Get-RuntimeListeners)
    foreach ($listener in $listeners) {
        $owner = Get-RuntimeOwner $root $listener
        Show-RuntimeOwner $owner
        if (!$OfferCleanup -or !$owner.Own) { continue }
        if ((Read-Host 'Stop this orphaned local web server? [y/N]') -notin @('y','yes','j','ja')) { continue }
        $proc = $null
        try {
            # Keep a handle to the original process; recheck creation time,
            # listener and exact executable/arguments after user confirmation.
            $proc = [Diagnostics.Process]::GetProcessById($owner.Id)
            $null = $proc.Handle
            $current = @(Get-RuntimeListeners | Where-Object { $_.OwningProcess -eq $owner.Id -and $_.LocalPort -eq $script:WebPort -and $_.LocalAddress -eq '127.0.0.1' })
            if ($current.Count -ne 1) { throw 'Listener changed; no process stopped.' }
            $fresh = Get-RuntimeOwner $root $current[0]
            if (!$fresh.Own -or $fresh.Info.CreationDate -ne $owner.Info.CreationDate -or $proc.HasExited) { throw 'Process identity changed; no process stopped.' }
            $proc.Kill()
            if (!$proc.WaitForExit(5000)) { throw 'Web server has not exited yet.' }
            Write-Host "Stopped web server PID $($owner.Id)." -ForegroundColor Green
        } catch { Write-Host "Cleanup not completed: $_" -ForegroundColor Yellow }
        finally { if ($proc) { $proc.Dispose() } }
    }
    return (@(Get-RuntimeListeners).Count -eq 0)
}
function Quote-RuntimeArg([string]$value) {
    # Windows argv quoting: double backslashes before quotes and the closing quote.
    return '"' + (($value -replace '(\\*)"','$1$1\"') -replace '(\\+)$','$1$1') + '"'
}
function Get-RuntimeArguments([string[]]$values) {
    return (($values | ForEach-Object { Quote-RuntimeArg $_ }) -join ' ')
}
function Initialize-RuntimeJob {
    if (-not ('BasaltPortable.RuntimeJob' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
namespace BasaltPortable {
    public static class RuntimeJob {
        [StructLayout(LayoutKind.Sequential)]
        private struct BasicLimits {
            public long PerProcessUserTimeLimit, PerJobUserTimeLimit;
            public uint LimitFlags;
            public UIntPtr MinimumWorkingSetSize, MaximumWorkingSetSize;
            public uint ActiveProcessLimit;
            public UIntPtr Affinity;
            public uint PriorityClass, SchedulingClass;
        }
        [StructLayout(LayoutKind.Sequential)]
        private struct IoCounters {
            public ulong ReadOperationCount, WriteOperationCount, OtherOperationCount;
            public ulong ReadTransferCount, WriteTransferCount, OtherTransferCount;
        }
        [StructLayout(LayoutKind.Sequential)]
        private struct ExtendedLimits {
            public BasicLimits BasicLimitInformation;
            public IoCounters IoInfo;
            public UIntPtr ProcessMemoryLimit, JobMemoryLimit, PeakProcessMemoryUsed, PeakJobMemoryUsed;
        }
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
        private static extern IntPtr CreateJobObject(IntPtr attributes, string name);
        [DllImport("kernel32.dll", SetLastError=true)]
        private static extern bool SetInformationJobObject(IntPtr job, int infoClass, ref ExtendedLimits info, uint length);
        [DllImport("kernel32.dll", SetLastError=true)]
        private static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
        [DllImport("kernel32.dll")]
        private static extern IntPtr GetCurrentProcess();
        [DllImport("kernel32.dll", SetLastError=true)]
        private static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);
        [DllImport("kernel32.dll", SetLastError=true)]
        private static extern bool IsProcessInJob(IntPtr process, IntPtr job, out bool result);
        [DllImport("kernel32.dll", SetLastError=true)]
        private static extern bool CloseHandle(IntPtr handle);
        // Only the dedicated supervisor owns this non-inheritable handle.
        // Do not close it while the supervisor is running: the job includes it.
        private static IntPtr job = IntPtr.Zero;
        private delegate bool ConsoleHandler(uint kind);
        [DllImport("kernel32.dll", SetLastError=true)]
        private static extern bool SetConsoleCtrlHandler(ConsoleHandler handler, bool add);
        private static ConsoleHandler handler;
        public static void WatchCancel(System.Threading.EventWaitHandle stop) {
            handler = delegate(uint kind) {
                if (kind == 0 || kind == 1) { try { stop.Set(); } catch {} return true; }
                return false; // console close uses normal Windows job cleanup
            };
            if (!SetConsoleCtrlHandler(handler, true)) throw new Win32Exception(Marshal.GetLastWin32Error());
        }
        public static void Enter() {
            if (job != IntPtr.Zero) throw new InvalidOperationException("Job already initialized.");
            IntPtr h = CreateJobObject(IntPtr.Zero, null);
            if (h == IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error());
            try {
                ExtendedLimits info = new ExtendedLimits();
                info.BasicLimitInformation.LimitFlags = 0x00002000; // KILL_ON_JOB_CLOSE
                if (!SetInformationJobObject(h, 9, ref info, (uint)Marshal.SizeOf(typeof(ExtendedLimits))))
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                if (!AssignProcessToJobObject(h, GetCurrentProcess()))
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                job = h;
            } catch { CloseHandle(h); throw; }
        }
        public static bool Contains(uint pid) {
            IntPtr p = OpenProcess(0x1000, false, pid); // QUERY_LIMITED_INFORMATION
            if (p == IntPtr.Zero) return false;
            try { bool result; return IsProcessInJob(p, job, out result) && result; }
            finally { CloseHandle(p); }
        }
    }
}
'@
    }
    [BasaltPortable.RuntimeJob]::Enter()
}
function Test-RuntimeReady {
    $listeners = @(Get-RuntimeListeners)
    foreach ($port in @($script:ApiPort,$script:WebPort)) {
        $own = @($listeners | Where-Object { $_.LocalPort -eq $port -and $_.LocalAddress -eq '127.0.0.1' -and [BasaltPortable.RuntimeJob]::Contains([uint32]$_.OwningProcess) })
        if ($own.Count -eq 0) { return $false }
    }
    try {
        $null = Invoke-WebRequest -UseBasicParsing -TimeoutSec 2 -Uri "http://127.0.0.1:$script:ApiPort/v1/models"
        $null = Invoke-WebRequest -UseBasicParsing -TimeoutSec 2 -Uri "http://127.0.0.1:$script:WebPort/"
        return $true
    } catch { return $false }
}
function Start-RuntimeSupervisor([string]$root,$cfg,[string]$engine,[string]$exe,[string]$python) {
    $names = Get-RuntimeNames $root
    $mutex = [Threading.Mutex]::new($false,$names.Run)
    $held = $false; $stop = $null; $ready = $null
    $logDir = Join-Path $root 'logs'
    $log = Join-Path $logDir 'runtime.log'
    try {
        $held = Enter-RuntimeMutex $mutex
        if (!$held) { throw 'This installation is already running.' }
        $null = New-Item -ItemType Directory -Force -Path $logDir
        $Host.UI.RawUI.WindowTitle = 'Basalt Engine - ' + $root
        $stop = [Threading.EventWaitHandle]::new($false,[Threading.EventResetMode]::ManualReset,$names.Stop)
        $ready = [Threading.EventWaitHandle]::new($false,[Threading.EventResetMode]::ManualReset,$names.Ready)
        $null = $stop.Reset(); $null = $ready.Reset()
        if (@(Get-RuntimeListeners).Count -ne 0) { throw "Port $script:ApiPort or $script:WebPort is occupied. No existing process was stopped." }
        # The dedicated supervisor joins its own job before starting either child.
        # Children inherit the job. On supervisor exit/console close, Windows
        # terminates the entire job, including any Python launcher descendants.
        Initialize-RuntimeJob
        [BasaltPortable.RuntimeJob]::WatchCancel($stop)
        $python = Get-RuntimeBasePython $root $engine
        Write-RuntimeLog $log 'Starting Basalt and hidden web server.'
        $stamp = (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '-' + $PID
        $webOut = Join-Path $logDir "web-$stamp.stdout.log"
        $webErr = Join-Path $logDir "web-$stamp.stderr.log"
        $webScript = Join-Path $root 'WebServer.py'
        if (!(Test-Path -LiteralPath $webScript -PathType Leaf)) { throw 'Missing WebServer.py; copy the complete update package.' }
        $webArgs = Get-RuntimeArguments @('-u',$webScript,"$script:WebPort")
        $web = Start-Process -FilePath $python -WorkingDirectory (Join-Path $root 'web') -ArgumentList $webArgs -WindowStyle Hidden -RedirectStandardOutput $webOut -RedirectStandardError $webErr -PassThru
        Write-RuntimeLog $log "Web launcher PID $($web.Id); logs: $webOut / $webErr"
        $engineArgs = @('serve',$cfg.model,'--host','127.0.0.1','--port',"$script:ApiPort",'--kv',$cfg.kv,'--max-context',"$($cfg.context)",'--ple-io',$cfg.pleIo,'--script-filter',$cfg.scriptFilter,'--cors-origin',"http://127.0.0.1:$script:WebPort")
        if ($cfg.expertCache) { $engineArgs += @('--expert-cache',$cfg.expertCache) }
        if ($cfg.drafter) { $engineArgs += @('--drafter',$cfg.drafter) }
        $nativeEngine = Start-Process -FilePath $exe -WorkingDirectory $engine -ArgumentList (Get-RuntimeArguments $engineArgs) -NoNewWindow -PassThru
        Write-RuntimeLog $log "Basalt PID $($nativeEngine.Id). Ctrl+C or Stop.cmd ends this runtime."
        $timer = [Diagnostics.Stopwatch]::StartNew()
        while (!$stop.WaitOne(0)) {
            if ($nativeEngine.HasExited) { throw "Basalt exited during startup (code $($nativeEngine.ExitCode))." }
            if ($web.HasExited) { throw "Web server exited during startup (code $($web.ExitCode)). See $webErr" }
            if (Test-RuntimeReady) { $null = $ready.Set(); Write-RuntimeLog $log 'Both local servers ready.'; break }
            if ($timer.Elapsed.TotalSeconds -ge 600) { throw 'Servers did not become ready within 600 seconds.' }
            if ($stop.WaitOne(500)) { break }
        }
        while (!$stop.WaitOne(500)) {
            if ($nativeEngine.HasExited) {
                if ($nativeEngine.ExitCode -ne 0) { throw "Basalt exited with code $($nativeEngine.ExitCode)." }
                Write-RuntimeLog $log 'Basalt exited; stopping web server.'
                break
            }
            if ($web.HasExited) { throw "Web server exited (code $($web.ExitCode)). See $webErr" }
        }
        Write-RuntimeLog $log 'Runtime stopping.'
    } catch {
        try { Write-RuntimeLog $log "ERROR: $_" } catch { Write-Host "ERROR: $_" -ForegroundColor Red }
        throw
    } finally {
        if ($ready) { $null = $ready.Reset(); $ready.Dispose() }
        if ($stop) { $stop.Dispose() }
        # Keep the run mutex owned until the dedicated process exits. Windows
        # abandons it on thread termination. The job's only handle closes then.
        if (!$held) { $mutex.Dispose() }
        else { $script:RuntimeLifetimeMutex = $mutex }
    }
}
function Get-RuntimeWebUrl([string]$root) {
    $manifest = Get-Content -LiteralPath (Join-Path $root 'sources.json') -Raw | ConvertFrom-Json
    $version = [uri]::EscapeDataString([string]$manifest.installerVersion)
    return "http://127.0.0.1:$script:WebPort/index.html?v=$version"
}
function Start-Runtime([string]$root) {
    $names = Get-RuntimeNames $root
    $launch = [Threading.Mutex]::new($false,$names.Launch)
    $held = $false; $child = $null; $started = $false
    try {
        $held = Enter-RuntimeMutex $launch
        if (!$held) { Write-Host 'Startup is already in progress.' -ForegroundColor Yellow; return }
        $existing = Open-RuntimeEvent $names.Stop
        if ($existing) {
            $existing.Dispose()
            $r = Open-RuntimeEvent $names.Ready
            try {
                if ($r -and $r.WaitOne(0)) { Write-Host 'Already running; opening web interface.'; Start-Process (Get-RuntimeWebUrl $root) }
                else { Write-Host 'Already starting or stopping. No duplicate started.' -ForegroundColor Yellow }
            } finally { if ($r) { $r.Dispose() } }
            return
        }
        if (!(Resolve-RuntimeConflicts $root -OfferCleanup)) { throw "Port $script:ApiPort or $script:WebPort still occupied. Startup cancelled; unrelated processes were not stopped." }
        $scriptFile = Join-Path $root 'Installer.ps1'
        $argsLine = Get-RuntimeArguments @('-NoProfile','-ExecutionPolicy','Bypass','-File',$scriptFile,'-Mode','Engine')
        $child = Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -WorkingDirectory $root -ArgumentList $argsLine -PassThru
        Write-Host 'Waiting for Basalt and web server. See the Basalt terminal for live output...'
        $timer = [Diagnostics.Stopwatch]::StartNew()
        while ($timer.Elapsed.TotalSeconds -lt 620) {
            if ($child.HasExited) {
                $log = Join-Path $root 'logs\runtime.log'
                if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log -Tail 8 | ForEach-Object { Write-Host $_ } }
                throw "Runtime stopped before it became ready (code $($child.ExitCode)). See logs\runtime.log."
            }
            $r = Open-RuntimeEvent $names.Ready
            if ($r) {
                try { $isReady = $r.WaitOne(0) } finally { $r.Dispose() }
                if ($isReady -and !$child.HasExited) {
                    # Browser is launched by this OUTSIDE controller, not the job.
                    Start-Process (Get-RuntimeWebUrl $root)
                    Write-Host 'Ready. This startup window will close.' -ForegroundColor Green
                    $started = $true
                    return
                }
            }
            Start-Sleep -Milliseconds 400
        }
        # Request stop only of this installation, never by executable name.
        $s = Open-RuntimeEvent $names.Stop
        if ($s) { try { $null = $s.Set() } finally { $s.Dispose() } }
        throw 'Startup timed out. See logs\runtime.log.'
    } finally {
        if ($child -and !$started -and !$child.HasExited) {
            # Cancellation during the readiness wait: only terminate the child
            # supervisor we just created. Its job owns the server descendants.
            try { $child.Kill(); $null = $child.WaitForExit(5000) } catch { Write-Host "Supervisor cleanup: $_" -ForegroundColor Yellow }
        }
        if ($child) { $child.Dispose() }
        if ($held) { $launch.ReleaseMutex() }
        $launch.Dispose()
    }
}
function Stop-Runtime([string]$root) {
    $names = Get-RuntimeNames $root
    $stop = Open-RuntimeEvent $names.Stop
    if (!$stop) {
        Write-Host 'No managed runtime is running for this installation.'
        if (!(Resolve-RuntimeConflicts $root -OfferCleanup)) { Write-Host 'One or more ports remain occupied. See owner information above.' -ForegroundColor Yellow }
        else { Write-Host "Ports $script:ApiPort and $script:WebPort are free." -ForegroundColor Green }
        return
    }
    try {
        $run = $null
        try { $run = [Threading.Mutex]::OpenExisting($names.Run) } catch [Threading.WaitHandleCannotBeOpenedException] {}
        $null = $stop.Set()
        Write-Host 'Stop requested for this installation.'
        if ($run) {
            $acquired = $false
            try {
                try { $acquired = $run.WaitOne(20000) } catch [Threading.AbandonedMutexException] { $acquired = $true }
                if ($acquired) { Write-Host 'Supervisor shutdown acknowledged; Windows cleans up its process group on exit.' -ForegroundColor Green }
                else { throw 'Shutdown is still in progress. Check the Basalt terminal.' }
            } finally { if ($acquired) { $run.ReleaseMutex() }; $run.Dispose() }
        }
    } finally { $stop.Dispose() }
    # Job termination can lag the supervisor's mutex release briefly.
    for ($i=0; $i -lt 20; $i++) {
        if (@(Get-RuntimeListeners).Count -eq 0) { Write-Host "Ports $script:ApiPort and $script:WebPort are free." -ForegroundColor Green; return }
        Start-Sleep -Milliseconds 250
    }
    Write-Host 'Some listeners remain after shutdown:' -ForegroundColor Yellow
    if (!(Resolve-RuntimeConflicts $root -OfferCleanup)) { Write-Host 'Ports still occupied; no unrelated process was stopped.' -ForegroundColor Yellow }
}
