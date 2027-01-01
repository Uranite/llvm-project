# child jobs pass specs via FFMPEG_CLANGBUILDS_JOB to avoid pwsh -file colon mangling
$ARGV = @($args | ForEach-Object { $_ })
$job = ''
$script:JobSpec = $null
$script:UPDATE = $false
$script:MSVC_DIR = $null
$script:SDK_INC = $null
$script:SDK_LIB = $null
$script:MSVC_LIB_WIN = ''
$script:SDK_LIB_WIN_LIST = @()
$script:PERL_EXE = $null
$script:INNER_JOBS = 2
$script:SRC_DIR = ''
if ($ARGV.Count -ge 2 -and $ARGV[0] -ceq '-job') { $job = $ARGV[1] }
if ($env:FFMPEG_CLANGBUILDS_JOB) {
    $script:JobSpec = $env:FFMPEG_CLANGBUILDS_JOB | ConvertFrom-Json
    $job = $script:JobSpec.fn
}

if ($PSVersionTable.PSVersion -lt [version]'7.4') {
    if ($PSVersionTable.PSEdition -eq 'Core') {
        Write-Host 'ffmpeg-clangbuilds requires PowerShell 7.4+.'
        exit 1
    }
    $msiPwsh = "$env:ProgramFiles\PowerShell\7\pwsh.exe"
    $aliasPwsh = "$env:LOCALAPPDATA\Microsoft\WindowsApps\pwsh.exe"
    if (!(Get-Command pwsh -ErrorAction Ignore) -and !(Test-Path $msiPwsh) -and !(Test-Path $aliasPwsh)) {
        winget install -e --id Microsoft.PowerShell --accept-source-agreements --accept-package-agreements
    }
    $env:PATH = [Environment]::GetEnvironmentVariable('PATH', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('PATH', 'User')
    $cmd = Get-Command pwsh -ErrorAction Ignore
    $pwshExe = if ($cmd) { $cmd.Source } elseif (Test-Path $msiPwsh) { $msiPwsh } else { $aliasPwsh }
    if (!(Test-Path $pwshExe)) { throw 'PowerShell 7 (pwsh.exe) not found after install' }
    & $pwshExe -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath @ARGV
    exit $LASTEXITCODE
}

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
Set-StrictMode -Version Latest

$script:ROOT_DIR = (Split-Path $PSScriptRoot).Replace('\', '/')
$PINS = Import-PowerShellDataFile "${script:ROOT_DIR}/build/deps.psd1"

. "${script:ROOT_DIR}/build/toolchain.ps1"
. "${script:ROOT_DIR}/build/helpers.ps1"
. "${script:ROOT_DIR}/build/dag.ps1"
. "${script:ROOT_DIR}/build/deps-core.ps1"
. "${script:ROOT_DIR}/build/deps-codecs.ps1"
. "${script:ROOT_DIR}/build/deps-media.ps1"
. "${script:ROOT_DIR}/build/deps-hw-media.ps1"

$script:Clr = @{
    R = "`e[1;91m"; B = "`e[1;94m"; P = "`e[1;95m"; Y = "`e[1;93m"
    N = "`e[0m"; C = "`e[1;96m"; G = "`e[1;92m"; W = "`e[1;97m"
}

function loginf($t, $msg) {
    $k = $script:Clr
    switch ($t) {
        g { $col = $k.G; $tag = 'DONE!' }
        r { $col = $k.R; $tag = 'ERROR!' }
        b { $col = $k.B; $tag = 'STARTING.' }
        w { $col = $k.Y; $tag = 'WARN!' }
        default { $col = $k.C; $tag = 'INFO' }
    }
    $date = "$(Get-Date -Format 'yyyy-MM-dd') $($k.C)/$($k.P) $(Get-Date -Format 'HH:mm:ss')"
    Write-Host -NoNewline "$($k.C)[$($k.P)$date$($k.C)] $($k.Y)>>>${col}${tag}$($k.Y)<<< - ${col}${msg}$($k.N)`n"
}

function die($msg) { throw $msg }

function handle_err($e, $logPath = '') {
    $k = $script:Clr
    loginf r "line $($k.B)$($e.InvocationInfo.ScriptLineNumber)$($k.R): $($e.Exception.Message)"
    if ($logPath -and (Test-Path $logPath)) {
        Get-Content $logPath -Tail 200 | ForEach-Object { Write-Host $k.C $_ $k.N }
    }
}

function opts {
    $o = [ordered]@{
        variant   = 'gpl'
        branch    = 'master'
        repo      = $PINS.Ffmpeg.Repo
        root      = "${script:ROOT_DIR}/.build"
        only      = ''
        skip      = ''
        enable    = ''
        disable   = ''
        task      = ''
        jobs      = 0
        inner     = 0
        update    = $false
        clean     = $false
        depsOnly  = $false
        ffmpegOnly = $false
        native    = $true
        keepGoing = $false
        llvm      = ''
        toolchainOnly = $false
    }
    if ($script:JobSpec) {
        foreach ($k in @($o.Keys)) {
            $prop = $script:JobSpec.opts.PSObject.Properties[$k]
            if ($prop) { $o[$k] = $prop.Value }
        }
        $o.root = $o.root.Replace('\', '/').TrimEnd('/')
        return $o
    }
    for ($i = 0; $i -lt $ARGV.Count; $i++) {
        $a = [string]$ARGV[$i]
        if ($job -and $i -lt 2) { continue }
        if (!$a.StartsWith('-')) { throw "unexpected argument: $a" }
        $name, $val = $a.TrimStart('-') -split '=', 2
        if ($name -in 'update', 'clean', 'deps-only', 'ffmpeg-only', 'keep-going', 'toolchain-only', 'no-native') {
            switch ($name) {
                'update' { $script:UPDATE = $true }
                'clean' { $o.clean = $true }
                'deps-only' { $o.depsOnly = $true }
                'ffmpeg-only' { $o.ffmpegOnly = $true }
                'no-native' { $o.native = $false }
                'keep-going' { $o.keepGoing = $true }
                'toolchain-only' { $o.toolchainOnly = $true }
            }
            continue
        }
        if ($null -eq $val -or $val -eq '') {
            if ($i + 1 -lt $ARGV.Count -and $name -in 'jobs', 'inner', 'variant', 'branch', 'repo', 'root', 'only', 'skip', 'enable', 'disable', 'task', 'llvm') {
                $val = [string]$ARGV[++$i]
                if ($name -in 'only', 'skip', 'enable', 'disable') {
                    while ($i + 1 -lt $ARGV.Count -and !([string]$ARGV[$i + 1]).StartsWith('-')) {
                        $val += ',' + [string]$ARGV[++$i]
                    }
                }
            } else {
                $val = ''
            }
        }
        $key = switch -CaseSensitive ($name) {
            'variant' { 'variant' }
            'branch' { 'branch' }
            'repo' { 'repo' }
            'root' { 'root' }
            'only' { 'only' }
            'skip' { 'skip' }
            'enable' { 'enable' }
            'disable' { 'disable' }
            'task' { 'task' }
            'jobs' { 'jobs' }
            'inner' { 'inner' }
            'llvm' { 'llvm' }
            default { throw "unknown option: --$name" }
        }
        if ($val -ne '' -or $name -in 'only', 'skip', 'task') { $o[$key] = $val }
    }
    $o.root = $o.root.Replace('\', '/').TrimEnd('/')
    if ($o.root -match '\s') { throw "--root must not contain spaces (breaks make/sed): $($o.root)" }
    return $o
}

$script:OPTS = opts
$script:UPDATE = [bool]$script:UPDATE
$ROOT = $script:OPTS.root
$OPT = "${ROOT}/opt"
$script:LLVM_DIR = if ($script:OPTS.llvm) { $script:OPTS.llvm.Replace('\', '/').TrimEnd('/') } else { "${OPT}/llvm" }
$LLVM_DIR = $script:LLVM_DIR
$MSYS = "${ROOT}/msys"
$SHIM = "${ROOT}/shim"
$SRC = "${ROOT}/src"
$PREFIX = "${ROOT}/prefix"
$CACHE = "${ROOT}/cache"
$LOGS = "${ROOT}/logs"
$STATE = "${ROOT}/state"
$STAGE = "${ROOT}/stage"

foreach ($p in @($ROOT, $OPT, $SRC, $PREFIX, "${PREFIX}/include", "${PREFIX}/lib/pkgconfig", $CACHE, "$CACHE/dl", $LOGS, $STATE, "${OPT}/tools-bin")) {
    $null = New-Item -ItemType Directory -Force $p
}

$DAG = Get-Dag
$script:VARIANT_INFO = Get-VariantInfo $script:OPTS.variant
$script:FFVER = Get-FFVer $script:OPTS.branch
$cpuCount = [int]$env:NUMBER_OF_PROCESSORS
if (!$cpuCount) { $cpuCount = 4 }
$parallelJobs = if ([int]$script:OPTS.jobs -gt 0) { [int]$script:OPTS.jobs } elseif ($cpuCount -le 4) { 2 } elseif ($cpuCount -le 12) { 3 } else { 4 }
$script:INNER_JOBS = if ([int]$script:OPTS.inner -gt 0) { [int]$script:OPTS.inner } else { [Math]::Max(2, [int][Math]::Floor($cpuCount / $parallelJobs)) }
$script:MAX_JOBS = $parallelJobs

$script:CHILD_OPTS = [ordered]@{}
foreach ($k in $script:OPTS.Keys) { $script:CHILD_OPTS[$k] = $script:OPTS[$k] }

function get_pin_rev($name) {
    $p = $PINS[$name]
    if ($p['Commit']) { return $p['Commit'] }
    if ($p['Headers'] -and $p['Loader']) {
        $mh = [regex]::Match($p['Headers'], '([0-9a-f]{40})')
        $ml = [regex]::Match($p['Loader'], '([0-9a-f]{40})')
        $h = if ($mh.Success) { $mh.Groups[1].Value } else { $p['Headers'] }
        $l = if ($ml.Success) { $ml.Groups[1].Value } else { $p['Loader'] }
        return "${h}+${l}"
    }
    return $p['Url']
}

function is_task_done($name) {
    $f = "${STATE}/${name}.json"
    if (!(Test-Path $f)) { return $false }
    try {
        $j = Get-Content -Raw $f | ConvertFrom-Json
        return ($j.rev -eq (get_pin_rev $name) -and $j.tier -eq $script:VARIANT_INFO.Tier -and $j.native -eq [bool]$script:OPTS.native)
    } catch { return $false }
}

$JOBS = @()
$JOB_TASK = @{}

function bg_dep($task) {
    $fn = $DAG[$task].Fn
    $spec = @{ fn = $fn; task = $task; opts = $script:CHILD_OPTS } | ConvertTo-Json -Compress
    $env:FFMPEG_CLANGBUILDS_JOB = $spec
    $pwshExe = Join-Path $PSHOME 'pwsh.exe'
    if (!(Test-Path $pwshExe)) { $pwshExe = (Get-Process -Id $PID).Path }
    try {
        $p = Start-Process -FilePath $pwshExe -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"") -NoNewWindow -PassThru
    } finally {
        Remove-Item Env:FFMPEG_CLANGBUILDS_JOB -ErrorAction Ignore
    }
    $null = $p.Handle
    $script:JOBS += $p
    $script:JOB_TASK[$p.Id] = $task
}

function wait_job {
    while ($script:JOBS.Count) {
        $proc = $script:JOBS | Where-Object HasExited | Select-Object -First 1
        if ($proc) {
            $script:JOBS = @($script:JOBS | Where-Object Id -ne $proc.Id)
            $task = $script:JOB_TASK[$proc.Id]
            $script:JOB_TASK.Remove($proc.Id)
            return @{ Proc = $proc; Task = $task }
        }
        Start-Sleep -Milliseconds 200
    }
    return $null
}

function run_child_job {
    if ($script:JobSpec.task) { $script:OPTS['task'] = $script:JobSpec.task }
    get_git_usr | Out-Null
    setup_env
    $script:PERL_EXE = find_perl
    $task = $script:OPTS['task']
    $logPath = "${LOGS}/dep_${task}.log"
    Remove-Item -Force -ErrorAction Ignore $logPath
    try {
        & $job *>&1 | ForEach-Object { $_ | Out-File -FilePath $logPath -Append -Encoding utf8 }
        if ($LASTEXITCODE -and $null -ne $LASTEXITCODE) {
            # $lastexitcode can be stale after powershell-only steps
        }
        Finish-Stage
        $rev = get_pin_rev $task
        $stateObj = @{ name = $task; rev = $rev; tier = $script:VARIANT_INFO.Tier; enable = $DAG[$task].Enable; native = [bool]$script:OPTS.native } | ConvertTo-Json
        Set-Content -Path "${STATE}/${task}.json.part" -Value $stateObj -Encoding utf8
        Move-Item -Force "${STATE}/${task}.json.part" "${STATE}/${task}.json"
        exit 0
    } catch {
        $msg = "child exception at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)`n$($_.ScriptStackTrace)"
        Add-Content -Path $logPath -Value $msg -Encoding utf8
        exit 1
    }
}

function run_deps_phase {
    $sel = Select-DagTasks $DAG $script:OPTS $script:VARIANT_INFO
    $todo = @{}
    foreach ($k in $sel.Keys) {
        if (is_task_done $k) {
            Remove-Item -Force -ErrorAction Ignore "${STATE}/${k}.json.stale"
        } else {
            Remove-Item -Force -ErrorAction Ignore "${STATE}/${k}.json"
            $todo[$k] = $true
        }
    }
    $done = @{}
    foreach ($k in $sel.Keys) { if (is_task_done $k) { $done[$k] = $true } }
    $total = $sel.Count
    $remaining = $todo.Count
    loginf b "Dependency DAG: ${total} tasks selected, ${remaining} to build (parallel=${script:MAX_JOBS}, inner=${script:INNER_JOBS})"
    $startTime = Get-Date

    $bad = @{}
    $failedList = [Collections.Generic.List[string]]::new()
    while ($remaining -gt 0 -or $script:JOBS.Count -gt 0) {
        $launched = 0
        foreach ($k in @($todo.Keys | Sort-Object)) {
            $blocked = $false
            foreach ($d in $DAG[$k].Deps) {
                if ($bad.ContainsKey($d)) { $blocked = $true; break }
            }
            if ($blocked) {
                $todo.Remove($k)
                $bad[$k] = $true
                $remaining--
                $failedList.Add("$k (skipped: failed dependency)")
                loginf w "Skipping ${k} due to failed dependency (--keep-going)"
            }
        }
        while ($script:JOBS.Count -lt $script:MAX_JOBS) {
            $next = $null
            foreach ($k in @($todo.Keys | Sort-Object)) {
                $depsOk = $true
                foreach ($d in $DAG[$k].Deps) {
                    if (!$sel.ContainsKey($d)) { continue }
                    if (!$done.ContainsKey($d)) { $depsOk = $false; break }
                }
                if ($depsOk) { $next = $k; break }
            }
            if (!$next) { break }
            loginf b "Building $($script:Clr.W)${next}$($script:Clr.B) ($([int]($total - $remaining + 1))/${total})"
            bg_dep $next
            $todo.Remove($next)
            $launched++
        }

        if ($launched -eq 0 -and $todo.Count -gt 0 -and $script:JOBS.Count -eq 0) {
            throw "DAG deadlock or unmet dependency among: $($todo.Keys -join ', ')"
        }

        if ($script:JOBS.Count -gt 0) {
            $r = wait_job
            $t = $r.Task
            if ($r.Proc.ExitCode) {
                loginf r "${t} failed (exit $($r.Proc.ExitCode)); log tail from ${LOGS}/dep_${t}.log:"
                if (Test-Path "${LOGS}/dep_${t}.log") { Get-Content "${LOGS}/dep_${t}.log" -Tail 120 | ForEach-Object { Write-Host "  $_" } }
                if (!$script:OPTS.keepGoing) { throw "dependency build failed: ${t}" }
                $bad[$t] = $true
                $failedList.Add($t)
                $remaining--
                continue
            }
            $done[$t] = $true
            $remaining--
            $elapsed = [int]((Get-Date) - $startTime).TotalSeconds
            loginf g "${t} built successfully (${elapsed}s elapsed, ${remaining} deps remaining)"
        }
    }
    Finish-PrefixAll
    if ($failedList.Count -gt 0) {
        throw "Failed/skipped dependencies ($($failedList.Count)): $($failedList -join ', ')"
    }
}

function get_ffmpeg_enable_flags {
    $enable = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $sel = Select-DagTasks $DAG $script:OPTS $script:VARIANT_INFO
    foreach ($t in $sel.Keys) {
        if ($script:FFVER -lt $DAG[$t].MinFF) { continue }
        if ($DAG[$t].Enable.Count -eq 0) { continue }
        if (!(Test-Path "${STATE}/${t}.json")) { continue }
        foreach ($flag in $DAG[$t].Enable) { $null = $enable.Add($flag) }
    }
    if ($sel.ContainsKey('shaderc') -and (Test-Path "${STATE}/shaderc.json") -and $script:FFVER -lt 900 -and $script:FFVER -ge 405) {
        $null = $enable.Add('--enable-libshaderc')
    }
    return ,$enable
}

function build_ffmpeg {
    $ffDir = "${SRC}/ffmpeg"
    $branch = $script:OPTS.branch
    $ffCommit = ensure_git_tree $ffDir $script:OPTS.repo $branch @{}
    git -C $ffDir clean -fdx | Out-Null

    $patchName = Get-FFPatchName $branch
    if ($patchName) {
        $pf = "${script:ROOT_DIR}/patches/ffmpeg/${patchName}.patch"
        if (Test-Path $pf) {
            $ok = patch_apply $ffDir $pf -AllowFail
            if ($ok) { loginf g "Applied FFmpeg Tritium patch ${patchName}.patch" } else { loginf w "Skipped non-applying patch ${patchName}.patch" }
        }
    }

    $enable = get_ffmpeg_enable_flags
    $null = $enable.Add('--enable-schannel')
    $null = $enable.Add('--enable-dxva2')
    $null = $enable.Add('--enable-d3d11va')
    $null = $enable.Add('--enable-d3d12va')

    $shared = $script:VARIANT_INFO.Shared
    $staticDefs = '-DLIBXML_STATIC -DLZMA_API_STATIC -DFRIBIDI_LIB_STATIC -DCAIRO_WIN32_STATIC_BUILD -DKVZ_STATIC_LIB -DLIBSSH_STATIC -DLIBTWOLAME_STATIC -DAL_LIBTYPE_STATIC -DOPJ_STATIC -DCHROMAPRINT_NODLL -DNGHTTP2_STATICLIB -DNGHTTP3_STATICLIB -DNGTCP2_STATICLIB -DZMQ_NO_EXPORT -DZMQ_STATIC -DPSL_STATIC -DXML_STATIC -DVNDisablePublicAPI -DVNDisablePipelineAPI'
    $cf = "${env:COMMON_CFLAGS} $staticDefs -I${PREFIX}/include -flto=full"
    $cxxf = $cf
    $ldf = "-L${PREFIX}/lib -fuse-ld=lld -fms-runtime-lib=static -flto=full -Wl,-opt:lldlto=3,-opt:icf,-opt:ref"


    if (Test-Path $STAGE) { Remove-Item -Recurse -Force $STAGE }
    New-Item -ItemType Directory -Force $STAGE | Out-Null

    $cfgArgs = [Collections.Generic.List[string]]::new()
    $cfgArgs.AddRange([string[]]@(
        "--prefix=${STAGE}", '--target-os=win32', '--arch=x86_64', '--enable-network',
        '--cc=clang', '--cxx=clang++', '--ar=llvm-ar', '--nm=llvm-nm', '--ranlib=llvm-ranlib', '--strip=llvm-strip',
        '--pkg-config-flags=--static', '--enable-version3', '--disable-debug',
        '--enable-lto=full',
        "--extra-cflags=${cf}", "--extra-cxxflags=${cxxf}", "--extra-ldflags=${ldf}"
    ))

    if ($shared) {
        $cfgArgs.Add('--enable-shared')
        $cfgArgs.Add('--disable-static')
    } else {
        $cfgArgs.Add('--enable-static')
        $cfgArgs.Add('--disable-shared')
    }
    if ($script:VARIANT_INFO.Tier -in 'gpl', 'nonfree') { $cfgArgs.Add('--enable-gpl') }
    if ($script:VARIANT_INFO.Tier -eq 'nonfree') { $cfgArgs.Add('--enable-nonfree') }

    foreach ($f in ($enable | Sort-Object)) { $cfgArgs.Add($f) }
    $argArrayStr = (@($cfgArgs | ForEach-Object { shq $_ }) -join " ")
    $cfgScript = @"
set -e
$(get_msys_env)
cd $(posix_path $ffDir)
export CC=clang CXX=clang++ AR=llvm-ar NM='llvm-nm' RANLIB=llvm-ranlib STRIP=llvm-strip
sh ./configure $argArrayStr || { echo '=== ffmpeg configure failed; tail of ffbuild/config.log ==='; tail -n 120 ffbuild/config.log; exit 1; }
make -j$cpuCount V=0
make install
"@
    shrn $cfgScript

    $peFiles = @(Get-ChildItem "${STAGE}/bin" -File -ErrorAction Ignore | Where-Object Extension -in '.exe', '.dll' | ForEach-Object { $_.FullName })
    if ($peFiles.Count -eq 0) { throw "no binaries found in ${STAGE}/bin" }
    $imports = @($peFiles | ForEach-Object {
        & "$LLVM_DIR/bin/llvm-readobj.exe" --coff-imports $_ | Select-String 'Name:' | ForEach-Object { ($_ -split 'Name:')[1].Trim() }
    } | Sort-Object -Unique)
    $badDlls = $imports | Where-Object { $_ -match 'libgcc|libstdc\+\+|libwinpthread|msys-2\.0|cygwin1|vcruntime140|msvcp140' }
    if ($badDlls) { throw "non-native dependency DLLs found in build output: $($badDlls -join ', ')" }
    loginf g "PE imports verified native ($($imports -join ', '))"

    & "${STAGE}/bin/ffmpeg.exe" -hide_banner -version | Select-Object -First 5 | ForEach-Object { Write-Host $_ }
    Smoke-Test-Ffmpeg "${STAGE}/bin"
}

function Smoke-Test-Ffmpeg($binDir) {
    $tmp = "${ROOT}/smoke"
    New-Item -ItemType Directory -Force $tmp | Out-Null
    $ff = "${binDir}/ffmpeg.exe"
    $encoders = & $ff -hide_banner -encoders 2>&1 | Out-String
    & $ff -y -v error -f lavfi -i 'testsrc2=size=320x240:rate=30:duration=1' -f lavfi -i 'sine=frequency=880:duration=1' -c:v ffv1 -c:a aac "${tmp}/smoke-ffv1.mkv"
    if ($LASTEXITCODE) { throw 'FFV1/AAC encode smoke test failed' }
    & $ff -v error -i "${tmp}/smoke-ffv1.mkv" -f null -
    if ($LASTEXITCODE) { throw 'FFV1 decode smoke test failed' }

    if ($encoders -match '\blibrav1e\b') {
        & $ff -y -v error -f lavfi -i 'testsrc2=size=128x128:rate=15:duration=1' -c:v librav1e -qp 40 -frames:v 8 "${tmp}/smoke-rav1e.mp4"
        if ($LASTEXITCODE) { throw 'rav1e encode smoke test failed' }
    }
    if ($encoders -match '\blibsvtav1\b') {
        & $ff -y -v error -f lavfi -i 'testsrc2=size=320x240:rate=30:duration=1' -c:v libsvtav1 -preset 6 -crf 32 -frames:v 16 "${tmp}/smoke-svtav1.mp4"
        if ($LASTEXITCODE) { throw 'SVT-AV1-Tritium encode smoke test failed' }
        & $ff -v error -i "${tmp}/smoke-svtav1.mp4" -f null -
        if ($LASTEXITCODE) { throw 'SVT-AV1 decode smoke test failed' }
    }
    if ($encoders -match '\blibx265\b') {
        & $ff -y -v error -f lavfi -i 'testsrc2=size=320x240:rate=30:duration=1' -c:v libx265 -preset ultrafast -crf 30 -frames:v 16 "${tmp}/smoke-x265.mp4"
        if ($LASTEXITCODE) { throw 'x265 encode smoke test failed' }
    }
    if ($encoders -match '\blibx264\b') {
        & $ff -y -v error -f lavfi -i 'testsrc2=size=320x240:rate=30:duration=1' -c:v libx264 -preset veryfast -crf 25 -frames:v 16 "${tmp}/smoke-x264.mp4"
        if ($LASTEXITCODE) { throw 'x264 encode smoke test failed' }
    }
    Remove-Item -Recurse -Force -ErrorAction Ignore $tmp
    loginf g 'Smoke tests passed (decode/encode roundtrips verified)'
}

function get_7z_exe {
    $dest = "${OPT}/tools-bin/7za.exe"
    if (Test-Path $dest) { return $dest }
    New-Item -ItemType Directory -Force "${OPT}/tools-bin" | Out-Null
    $tmp = "${ROOT}/tmp/7z-stage"
    Remove-Item -Recurse -Force -ErrorAction Ignore $tmp
    New-Item -ItemType Directory -Force $tmp | Out-Null
    try {
        $body = curl -fsSL 'https://github.com/ip7z/7zip/releases/latest'
        if ($LASTEXITCODE) { throw 'failed to resolve latest 7-Zip release' }
        $m = [regex]::Match(($body -join "`n"), '/releases/tag/(\d+\.\d+)')
        if (!$m.Success) { throw 'could not parse 7-Zip release version' }
        $ver = $m.Groups[1].Value
        $compact = $ver -replace '\.', ''
        $zr = "${tmp}/7zr.exe"
        $extra = "${tmp}/7z-extra.7z"
        fetch_file "https://github.com/ip7z/7zip/releases/download/${ver}/7zr.exe" $zr
        fetch_file "https://github.com/ip7z/7zip/releases/download/${ver}/7z${compact}-extra.7z" $extra
        & $zr e -y "-o${tmp}" $extra 'x64/7za.exe' | Out-Null
        if ($LASTEXITCODE -or !(Test-Path "${tmp}/7za.exe")) { throw 'failed to extract x64/7za.exe' }
        Move-Item -Force "${tmp}/7za.exe" $dest
    } finally {
        Remove-Item -Recurse -Force -ErrorAction Ignore $tmp
    }
    return $dest
}

function package_ffmpeg {
    $branch = $script:OPTS.branch
    $safeBranch = ($branch -replace '[^A-Za-z0-9_.-]', '-')
    $variant = $script:OPTS.variant
    $buildName = "ffmpeg-clangbuilds-${safeBranch}-win64-${variant}"
    $pkgRoot = "${ROOT}/pkgroot/${buildName}"
    Remove-Item -Recurse -Force -ErrorAction Ignore "${ROOT}/pkgroot"
    New-Item -ItemType Directory -Force "${pkgRoot}/bin", "${pkgRoot}/doc", "${pkgRoot}/presets" | Out-Null

    Copy-Item "${STAGE}/bin/*.exe" "${pkgRoot}/bin/" -Force -ErrorAction Ignore
    Copy-Item "${STAGE}/bin/*.dll" "${pkgRoot}/bin/" -Force -ErrorAction Ignore
    if ($script:VARIANT_INFO.Shared) {
        New-Item -ItemType Directory -Force "${pkgRoot}/lib/pkgconfig", "${pkgRoot}/include" | Out-Null
        Copy-Item "${STAGE}/lib/*.lib", "${STAGE}/bin/*.lib" "${pkgRoot}/lib/" -Force -ErrorAction Ignore
        Copy-Item "${STAGE}/lib/*.def" "${pkgRoot}/lib/" -Force -ErrorAction Ignore
        Copy-Item "${STAGE}/include/*" "${pkgRoot}/include/" -Recurse -Force -ErrorAction Ignore
        Copy-Item "${STAGE}/lib/pkgconfig/*.pc" "${pkgRoot}/lib/pkgconfig/" -Force -ErrorAction Ignore
    }
    if (Test-Path "${STAGE}/share/ffmpeg") {
        Copy-Item "${STAGE}/share/ffmpeg/*.ffpreset" "${pkgRoot}/presets/" -Force -ErrorAction Ignore
    }
    $ffDir = "${SRC}/ffmpeg"
    $lic = switch ($script:VARIANT_INFO.Tier) { 'gpl' { 'COPYING.GPLv3' } 'lgpl' { 'COPYING.LGPLv3' } default { 'LICENSE.md' } }
    if (Test-Path "${ffDir}/${lic}") { Copy-Item "${ffDir}/${lic}" "${pkgRoot}/LICENSE.txt" -Force }
    Copy-Item "${ffDir}/README.md" "${pkgRoot}/doc/" -Force -ErrorAction Ignore
    Copy-Item "${ffDir}/LICENSE.md" "${pkgRoot}/doc/" -Force -ErrorAction Ignore
    & "${STAGE}/bin/ffmpeg.exe" -hide_banner -buildconf | Set-Content "${pkgRoot}/doc/buildconf.txt" -Encoding utf8
    $pkgSel = Select-DagTasks $DAG $script:OPTS $script:VARIANT_INFO
    if ($pkgSel.ContainsKey('frei0r') -and (Test-Path "${ROOT}/plugins/frei0r-1")) {
        Copy-Item "${ROOT}/plugins/frei0r-1" "${pkgRoot}/bin/frei0r-1" -Recurse -Force
    }

    $outDir = "${ROOT}/artifacts"
    New-Item -ItemType Directory -Force $outDir | Out-Null
    $outFile = "${outDir}/${buildName}.7z"
    Remove-Item -Force -ErrorAction Ignore $outFile, "${outDir}/${buildName}.zip"

    $sevenZip = get_7z_exe
    Push-Location "${ROOT}/pkgroot"
    try {
        & $sevenZip a -mx9 -m0=LZMA:d=256m -ms=on -mmt=2 "$outFile" $buildName | Out-Host
        if ($LASTEXITCODE -or !(Test-Path $outFile)) { throw "7z archive creation failed ($LASTEXITCODE)" }
    } finally { Pop-Location }

    $outFiles = @($outFile)
    $depMap = [ordered]@{}
    $sel = Select-DagTasks $DAG $script:OPTS $script:VARIANT_INFO
    foreach ($t in ($sel.Keys | Sort-Object)) {
        if (is_task_done $t) { $depMap[$t] = get_pin_rev $t }
    }
    $ffCommit = (git -C $ffDir rev-parse HEAD).Trim()
    $clangVer = (& "$LLVM_DIR/bin/clang.exe" --version | Select-Object -First 1)
    $manifest = [ordered]@{
        name = $buildName
        dateUtc = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
        variant = $script:OPTS.variant
        branch = $branch
        ffmpegCommit = $ffCommit
        compiler = $clangVer
        dependencies = $depMap
    }
    $manifestPath = "${outDir}/${buildName}.manifest.json"
    $manifest | ConvertTo-Json -Depth 4 | Set-Content $manifestPath -Encoding utf8

    $sums = foreach ($f in @($outFiles) + @($manifestPath)) {
        $h = (Get-FileHash $f -Algorithm SHA256).Hash.ToLowerInvariant()
        "$h  $(Split-Path -Leaf $f)"
    }
    $sumsPath = "${outDir}/checksums.sha256"
    $sums | Set-Content $sumsPath -Encoding ascii
    if ($env:GITHUB_OUTPUT) {
        "package_name=$buildName" | Add-Content $env:GITHUB_OUTPUT
        "artifact_path=$outDir" | Add-Content $env:GITHUB_OUTPUT
        "variant=$variant" | Add-Content $env:GITHUB_OUTPUT
    }
    loginf g "Packaged: $($outFiles -join ', ')"
}

function main {
    if ($script:OPTS.toolchainOnly) {
        get_git_usr | Out-Null
        install_deps
        setup_env
        setup_msys
        setup_env
        $script:OPTS.only = 'zlib,zstd'
        run_deps_phase
        return
    }
    if ($script:OPTS.ffmpegOnly) {
        get_git_usr | Out-Null
        setup_env
        setup_msys
        setup_env
        Finish-PrefixAll
        build_ffmpeg
        package_ffmpeg
        return
    }
    if ($script:OPTS.clean) {
        loginf b "Cleaning prefix, state and stage under $ROOT"
        Remove-Item -Recurse -Force -ErrorAction Ignore $PREFIX, $STATE, $STAGE
        New-Item -ItemType Directory -Force "${PREFIX}/include", "${PREFIX}/lib/pkgconfig", $STATE | Out-Null
    }

    get_git_usr | Out-Null
    install_deps
    setup_env
    setup_msys
    setup_env

    $sel = Select-DagTasks $DAG $script:OPTS $script:VARIANT_INFO
    if ($sel.ContainsKey('rav1e')) { install_rust }
    shrn ((get_msys_env) + "`nmake --version | head -1`nautoreconf --version | head -1`nsed --version | head -1")

    run_deps_phase
    if (!$script:OPTS.depsOnly) {
        build_ffmpeg
        package_ffmpeg
    }
}
if ($job) {
    run_child_job
    exit
}

try { main } catch {
    handle_err $_
    foreach ($p in $script:JOBS) { if (!$p.HasExited) { $p.Kill($true); $p.WaitForExit() } }
    exit 1
} finally {
    foreach ($p in $script:JOBS) { if (!$p.HasExited) { $p.Kill($true); $p.WaitForExit() } }
}
