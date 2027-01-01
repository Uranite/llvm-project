[CmdletBinding()]
param(
    [string]$SourceDir = '',
    [string]$Root = '',
    [string]$WorkDir = '',
    [int]$Jobs = 0,
    [string]$Targets = 'Native;NVPTX',
    [string]$Projects = 'clang;lld',
    [string]$TrainOnly = '',
    [switch]$KeepStages,
    [switch]$SkipPackage,
    [ValidateSet('all', 'stages', 'train', 'final')]
    [string]$Phase = 'all',
    [string]$Stage1Dir = '',
    [string]$Stage2Dir = '',
    [string]$ProfileFile = ''
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

$repoRoot = $PSScriptRoot.Replace('\', '/')
if (!$Root) { $Root = "${repoRoot}/.build" }
$Root = $Root.Replace('\', '/').TrimEnd('/')
if ($Root -match '\s') { throw "Root path must not contain spaces: $Root" }
if (!$WorkDir) { $WorkDir = "${Root}/llvm-pgo-work" }
$WorkDir = $WorkDir.Replace('\', '/').TrimEnd('/')
if (!$Jobs -or $Jobs -lt 1) { $Jobs = [int]$env:NUMBER_OF_PROCESSORS }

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
function log($msg) { loginf i $msg }
trap { loginf r $_.Exception.Message; exit 1 }

if ($Phase -eq 'final') {
    if (!$Stage1Dir) { throw 'Phase final requires -Stage1Dir' }
    if (!$ProfileFile) { throw 'Phase final requires -ProfileFile' }
    if (!(Test-Path $Stage1Dir)) { throw "Stage 1 directory not found: $Stage1Dir" }
    if (!(Test-Path $ProfileFile)) { throw "PGO profile not found: $ProfileFile" }
}
if ($Phase -eq 'train') {
    if (!$Stage2Dir) { throw 'Phase train requires -Stage2Dir' }
    if (!(Test-Path $Stage2Dir)) { throw "Stage 2 directory not found: $Stage2Dir" }
}

if (!$SourceDir) { $SourceDir = Split-Path $PSScriptRoot -Parent }
$SourceDir = (Resolve-Path $SourceDir).Path.Replace('\', '/').TrimEnd('/')
if (!(Test-Path "${SourceDir}/llvm/CMakeLists.txt")) { throw "LLVM source not found under ${SourceDir}/llvm" }
if (!(Test-Path "${SourceDir}/clang/CMakeLists.txt")) { throw "clang source not found under ${SourceDir}/clang" }

$verFile = "${SourceDir}/cmake/Modules/LLVMVersion.cmake"
$verText = [IO.File]::ReadAllText($verFile)
$vmaj = [regex]::Match($verText, 'set\(LLVM_VERSION_MAJOR\s+(\d+)\)').Groups[1].Value
$vmin = [regex]::Match($verText, 'set\(LLVM_VERSION_MINOR\s+(\d+)\)').Groups[1].Value
$vpat = [regex]::Match($verText, 'set\(LLVM_VERSION_PATCH\s+(\d+)\)').Groups[1].Value
if (!$vmaj -or !$vmin -or !$vpat) { throw "could not read LLVM version from $verFile" }
$Version = "${vmaj}.${vmin}.${vpat}"
$branch = if ($env:GITHUB_REF_NAME) { $env:GITHUB_REF_NAME } else { '' }
$commit = if ($env:GITHUB_SHA) { $env:GITHUB_SHA } else { (& git -C $SourceDir rev-parse HEAD | Select-Object -First 1).Trim() }
if (!$branch) { $branch = (& git -C $SourceDir rev-parse --abbrev-ref HEAD | Select-Object -First 1).Trim() }
$ref = $commit
loginf b "LLVM main PGO build version $Version commit $commit (targets: $Targets, projects: $Projects, jobs: $Jobs)"

# stage host tools (LLVM stage-0, MSVC CRT headers/libs, Windows SDK, CMake, Ninja, Python, NASM) and zlib/zstd
$oldEAP = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
$oldLto = $env:FFMPEG_CLANGBUILDS_LTO
$env:FFMPEG_CLANGBUILDS_LTO = 'thin'
& pwsh -NoProfile -ExecutionPolicy Bypass -File "${repoRoot}/build/build.ps1" --root $Root --toolchain-only --no-native --inner $Jobs --jobs 1
$stagingExit = $LASTEXITCODE
if ($null -eq $oldLto) { Remove-Item Env:FFMPEG_CLANGBUILDS_LTO -ErrorAction Ignore } else { $env:FFMPEG_CLANGBUILDS_LTO = $oldLto }
$ErrorActionPreference = $oldEAP
if ($stagingExit) { throw "toolchain staging failed ($stagingExit)" }

$OPT = "${Root}/opt"
$PREFIX = "${Root}/prefix"
$LLVM0 = "${OPT}/llvm"
foreach ($req in @("$LLVM0/bin/clang.exe", "$LLVM0/bin/clang++.exe", "$LLVM0/bin/lld-link.exe", "$LLVM0/bin/llvm-lib.exe", "$LLVM0/bin/llvm-ar.exe", "$LLVM0/bin/llvm-profdata.exe", "${OPT}/cmake/bin/cmake.exe", "${OPT}/ninja/ninja.exe", "${PREFIX}/lib/z.lib", "${PREFIX}/lib/zstd.lib")) {
    if (!(Test-Path $req)) { throw "required staging file missing: $req" }
}


$srcDir = $SourceDir

$env:INCLUDE = @("${OPT}/msvc/include", "${OPT}/winsdk/include/ucrt", "${OPT}/winsdk/include/um", "${OPT}/winsdk/include/shared", "${PREFIX}/include") -join ';'
$env:LIB = @("${OPT}/msvc/lib/x64", "${OPT}/winsdk/lib/ucrt/x64", "${OPT}/winsdk/lib/um/x64") -join ';'
$basePath = $env:PATH
$env:PATH = "${LLVM0}/bin;${OPT}/cmake/bin;${OPT}/ninja;${OPT}/python;${OPT}/nasm;${PREFIX}/bin;$basePath"

$cmakeExe = "${OPT}/cmake/bin/cmake.exe"
$llvmSrc = "${srcDir}/llvm"

# Minimal static libxml2 (no iconv/lzma/zlib) for llvm-mt only
$xml2Inst = "${WorkDir}/xml2-min"
$xml2Pin = (Import-PowerShellDataFile "${repoRoot}/build/deps.psd1").libxml2
$xml2Commit = if ($xml2Pin.Commit) { $xml2Pin.Commit } else { throw 'libxml2 pin missing Commit' }
if (!(Test-Path "${xml2Inst}/lib/libxml2.lib")) {
    $xSrcDir = "${WorkDir}/xml2-src"
    $xTar = "${WorkDir}/xml2-src.tar.gz"
    loginf b "Building minimal static libxml2 for llvm-mt ($xml2Commit)"
    if (Test-Path $xSrcDir) { Remove-Item -Recurse -Force $xSrcDir }
    New-Item -ItemType Directory -Force $xSrcDir | Out-Null
    & curl.exe -fL --retry 4 --connect-timeout 30 -sS "https://codeload.github.com/GNOME/libxml2/tar.gz/$xml2Commit" -o $xTar
    if ($LASTEXITCODE) { throw "failed to download libxml2 source" }
    & "$env:SystemRoot/System32/tar.exe" -xzf $xTar -C $xSrcDir --strip-components 1
    if ($LASTEXITCODE) { throw "failed to extract libxml2 source" }
    $xBuild = "${WorkDir}/xml2-build"
    $xml2Inst = $xml2Inst.Replace('\', '/')
    & $cmakeExe -G Ninja -S $xSrcDir -B $xBuild -DCMAKE_BUILD_TYPE=Release `
        "-DCMAKE_C_COMPILER=$LLVM0/bin/clang.exe" '-DCMAKE_C_COMPILER_TARGET=x86_64-pc-windows-msvc' `
        '-DCMAKE_C_FLAGS=-O3 -flto=thin -fms-runtime-lib=static' '-DCMAKE_EXE_LINKER_FLAGS=-fuse-ld=lld -flto=thin -fms-runtime-lib=static' `
        "-DCMAKE_LINKER=$LLVM0/bin/lld-link.exe" "-DCMAKE_AR=$LLVM0/bin/llvm-ar.exe" `
        "-DCMAKE_RANLIB=$LLVM0/bin/llvm-ranlib.exe" "-DCMAKE_RC_COMPILER=$LLVM0/bin/llvm-rc.exe" "-DCMAKE_MT=$LLVM0/bin/llvm-mt.exe" `
        '-DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded' "-DCMAKE_INSTALL_PREFIX=$xml2Inst" `
        '-DBUILD_SHARED_LIBS=OFF' '-DLIBXML2_WITH_PYTHON=OFF' '-DLIBXML2_WITH_TESTS=OFF' '-DLIBXML2_WITH_PROGRAMS=OFF' `
        '-DLIBXML2_WITH_ICONV=OFF' '-DLIBXML2_WITH_LZMA=OFF' '-DLIBXML2_WITH_ZLIB=OFF' '-DLIBXML2_WITH_HTTP=OFF' `
        '-DLIBXML2_WITH_MODULES=OFF' '-DLIBXML2_WITH_CATALOG=OFF' '-DLIBXML2_WITH_DEBUG=OFF' '-DLIBXML2_WITH_ICU=OFF' '-DLIBXML2_WITH_HISTORY=OFF' `
        > "${WorkDir}/configure-libxml2.log" 2>&1
    if ($LASTEXITCODE) { Get-Content "${WorkDir}/configure-libxml2.log" -Tail 30 | ForEach-Object { Write-Host $_ }; throw 'libxml2 cmake configure failed' }
    & $cmakeExe --build $xBuild --parallel $Jobs > "${WorkDir}/build-libxml2.log" 2>&1
    if ($LASTEXITCODE) { Get-Content "${WorkDir}/build-libxml2.log" -Tail 30 | ForEach-Object { Write-Host $_ }; throw 'libxml2 build failed' }
    & $cmakeExe --install $xBuild >> "${WorkDir}/build-libxml2.log" 2>&1
    if ($LASTEXITCODE -or !(Test-Path "${xml2Inst}/lib/libxml2.lib")) { throw 'libxml2 install failed' }
    Remove-Item -Recurse -Force -ErrorAction Ignore $xSrcDir, $xBuild, $xTar
}

function Invoke-CMakeBuild($name, $dir, $extraArgs, $buildTargets, $toolBin = "$LLVM0/bin") {
    if (Test-Path $dir) { Remove-Item -Recurse -Force $dir }
    New-Item -ItemType Directory -Force $dir | Out-Null
    loginf b "[$name] configuring in $dir"
    $base = @(
        '-G', 'Ninja',
        '-S', $llvmSrc, '-B', $dir,
        '-DCMAKE_BUILD_TYPE=Release',
        "-DCMAKE_LINKER=${toolBin}/lld-link.exe",
        "-DCMAKE_AR=${toolBin}/llvm-ar.exe",
        "-DCMAKE_RANLIB=${toolBin}/llvm-ranlib.exe",
        "-DCMAKE_RC_COMPILER=${toolBin}/llvm-rc.exe",
        "-DCMAKE_MT=${toolBin}/llvm-mt.exe",
        '-DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded',
        '-DCMAKE_CXX_SCAN_FOR_MODULES=OFF',
        '-DCMAKE_DISABLE_PRECOMPILE_HEADERS=ON',
        "-DLLVM_ENABLE_PROJECTS=$Projects",
        "-DLLVM_TARGETS_TO_BUILD=$Targets",
        '-DLLVM_ENABLE_ASSERTIONS=OFF',
        '-DLLVM_INCLUDE_TESTS=OFF',
        '-DLLVM_INCLUDE_EXAMPLES=OFF',
        '-DLLVM_INCLUDE_BENCHMARKS=OFF',
        '-DLLVM_INCLUDE_DOCS=OFF',
        '-DCLANG_ENABLE_CIR=OFF',
        '-DLLVM_ENABLE_LIBXML2=FORCE_ON',
        '-DLLVM_USE_STATIC_LIBXML2=ON',
        "-DLIBXML2_INCLUDE_DIR=${xml2Inst}/include/libxml2",
        "-DLIBXML2_LIBRARY=${xml2Inst}/lib/libxml2.lib",
        "-DLIBXML2_STATIC_LIBRARY=${xml2Inst}/lib/libxml2.lib",
        '-DCMAKE_DISABLE_FIND_PACKAGE_PkgConfig=TRUE',
        '-DLLVM_ENABLE_ZLIB=FORCE_ON',
        "-DZLIB_INCLUDE_DIR=${PREFIX}/include",
        "-DZLIB_LIBRARY_RELEASE=${PREFIX}/lib/z.lib",
        "-DZLIB_LIBRARY_DEBUG=${PREFIX}/lib/z.lib",
        '-DLLVM_ENABLE_ZSTD=FORCE_ON',
        "-Dzstd_INCLUDE_DIR=${PREFIX}/include",
        "-Dzstd_LIBRARY=${PREFIX}/lib/zstd.lib",
        '-DLLVM_ENABLE_RPMALLOC=ON',
        '-DLLVM_INSTALL_TOOLCHAIN_ONLY=ON',
        '-DCLANG_DEFAULT_LINKER=lld',
        '-DCOMPILER_RT_BUILD_BUILTINS=OFF',
        '-DCOMPILER_RT_BUILD_PROFILE=OFF',
        "-DCMAKE_INSTALL_PREFIX=${WorkDir}/out-$name"
    )
    $allArgs = @($base + $extraArgs)
    $hasCF = $false; $hasLD = $false
    for ($i = 0; $i -lt $allArgs.Count; $i++) {
        if ($allArgs[$i].StartsWith('-DCMAKE_C_FLAGS=') -or $allArgs[$i].StartsWith('-DCMAKE_CXX_FLAGS=')) { $allArgs[$i] += ' -DLIBXML_STATIC'; $hasCF = $true }
        if ($allArgs[$i].StartsWith('-DCMAKE_EXE_LINKER_FLAGS=')) { $allArgs[$i] += ' -lbcrypt -Wl,/stack:33554432'; $hasLD = $true }
    }
    if (!$hasCF) { $allArgs += '-DCMAKE_C_FLAGS=-DLIBXML_STATIC', '-DCMAKE_CXX_FLAGS=-DLIBXML_STATIC' }
    if (!$hasLD) { $allArgs += "-DCMAKE_EXE_LINKER_FLAGS=-L${PREFIX}/lib -fuse-ld=lld -fms-runtime-lib=static -lbcrypt -Wl,/stack:33554432" }
    $logFile = "${WorkDir}/configure-$name.log"
    & $cmakeExe @allArgs > $logFile 2>&1
    if ($LASTEXITCODE) {
        $cfgLogOut = "${Root}/artifacts/logs"
        New-Item -ItemType Directory -Force $cfgLogOut | Out-Null
        Copy-Item -Force $logFile "$cfgLogOut/configure-$name.log"
        Get-Content $logFile -Tail 200 | ForEach-Object { Write-Host $_ }
        throw "[$name] cmake configure failed"
    }

    if ($buildTargets -and $buildTargets.Count) {
        loginf b "[$name] building targets: $($buildTargets -join ' ')"
        $btLog = "${WorkDir}/build-$name.log"
        & $cmakeExe --build $dir --parallel $Jobs --target @buildTargets > $btLog 2>&1
        if ($LASTEXITCODE) {
            $btLogOut = "${Root}/artifacts/logs"
            New-Item -ItemType Directory -Force $btLogOut | Out-Null
            Copy-Item -Force $btLog "$btLogOut/build-$name.log"
            Get-Content $btLog -Tail 300 | ForEach-Object { Write-Host $_ }
            throw "[$name] build failed (see $btLog)"
        }
    }
}

$expectedExes = @('clang', 'clang++', 'lld-link', 'llvm-ar', 'llvm-lib', 'llvm-nm', 'llvm-ranlib', 'llvm-strip', 'llvm-rc', 'llvm-mt', 'llvm-profdata', 'llvm-strings', 'llvm-objcopy', 'llvm-objdump', 'llvm-dlltool', 'llvm-readobj', 'llvm-link', 'opt')
$finalTools = @('clang', 'lld', 'llvm-ar', 'llvm-lib', 'llvm-nm', 'llvm-ranlib', 'llvm-strip', 'llvm-rc', 'llvm-mt', 'llvm-profdata', 'llvm-strings', 'llvm-objcopy', 'llvm-objdump', 'llvm-dlltool', 'llvm-readobj', 'llvm-link', 'opt', 'llvm-config', 'llvm-tblgen', 'clang-tblgen')
function Copy-ToolchainExtras($buildDir, $toDir) {
    New-Item -ItemType Directory -Force "${toDir}/bin" | Out-Null
    foreach ($exe in Get-ChildItem "${buildDir}/bin" -Filter '*.exe' -File -ErrorAction Ignore) {
        Copy-Item -Force $exe.FullName "${toDir}/bin"
    }
    foreach ($dll in Get-ChildItem "${buildDir}/bin" -Filter '*.dll' -File -ErrorAction Ignore) {
        Copy-Item -Force $dll.FullName "${toDir}/bin"
    }
    foreach ($alias in 'clang++', 'clang-cl') {
        if (!(Test-Path "${toDir}/bin/$alias.exe")) { Copy-Item -Force "${toDir}/bin/clang.exe" "${toDir}/bin/$alias.exe" }
    }
    foreach ($tool in $expectedExes) {
        if (!(Test-Path "${toDir}/bin/$tool.exe")) { throw "stage did not build expected tool: $tool.exe" }
    }
    if ((Test-Path "${buildDir}/lib/clang") -and ($buildDir -ne $toDir)) {
        New-Item -ItemType Directory -Force "${toDir}/lib" | Out-Null
        Copy-Item -Recurse -Force "${buildDir}/lib/clang" "${toDir}/lib/"
    }
}

function Build-CompilerRT($compilerBin, $targetBin, $name) {
    $crtBuild = "${WorkDir}/crt-$name-build"
    $crtOut = "${WorkDir}/crt-$name-out"
    if (Test-Path $crtBuild) { Remove-Item -Recurse -Force $crtBuild }
    if (Test-Path $crtOut) { Remove-Item -Recurse -Force $crtOut }
    loginf b "Building compiler-rt builtins and profile runtime for $name with $compilerBin/clang.exe"
    & $cmakeExe -G Ninja -S "${srcDir}/compiler-rt" -B $crtBuild `
        -DCMAKE_BUILD_TYPE=Release `
        "-DCMAKE_C_COMPILER=${compilerBin}/clang.exe" "-DCMAKE_CXX_COMPILER=${compilerBin}/clang++.exe" `
        '-DCMAKE_C_COMPILER_TARGET=x86_64-pc-windows-msvc' '-DCMAKE_CXX_COMPILER_TARGET=x86_64-pc-windows-msvc' `
        "-DCMAKE_LINKER=${compilerBin}/ld.lld.exe" "-DCMAKE_AR=${compilerBin}/llvm-ar.exe" `
        "-DCMAKE_RANLIB=${compilerBin}/llvm-ranlib.exe" "-DCMAKE_RC_COMPILER=${compilerBin}/llvm-rc.exe" "-DCMAKE_MT=${compilerBin}/llvm-mt.exe" `
        "-DLLVM_COMMON_CMAKE_UTILS=${srcDir}/cmake" -DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded `
        '-DCMAKE_C_FLAGS=-O3 -flto=thin -fms-runtime-lib=static' '-DCMAKE_CXX_FLAGS=-O3 -flto=thin -fms-runtime-lib=static' `
        '-DCMAKE_EXE_LINKER_FLAGS=-fuse-ld=lld -flto=thin -fms-runtime-lib=static' '-DCMAKE_SHARED_LINKER_FLAGS=-fuse-ld=lld -flto=thin -fms-runtime-lib=static' '-DCMAKE_MODULE_LINKER_FLAGS=-fuse-ld=lld -flto=thin -fms-runtime-lib=static' `
        "-DCMAKE_INSTALL_PREFIX=${crtOut}" `
        '-DCOMPILER_RT_BUILD_BUILTINS=ON' '-DCOMPILER_RT_BUILD_PROFILE=ON' `
        '-DCOMPILER_RT_BUILD_SANITIZERS=OFF' '-DCOMPILER_RT_BUILD_XRAY=OFF' `
        '-DCOMPILER_RT_BUILD_LIBFUZZER=OFF' '-DCOMPILER_RT_BUILD_MEMPROF=OFF' `
        '-DCOMPILER_RT_BUILD_ORC=OFF' '-DCOMPILER_RT_BUILD_GWP_ASAN=OFF' '-DCOMPILER_RT_BUILD_CTX_PROFILE=OFF' `
        > "${WorkDir}/configure-crt-$name.log" 2>&1
    if ($LASTEXITCODE) { Get-Content "${WorkDir}/configure-crt-$name.log" -Tail 30 | ForEach-Object { Write-Host $_ }; throw "[$name] compiler-rt cmake configure failed" }
    & $cmakeExe --build $crtBuild --parallel $Jobs > "${WorkDir}/build-crt-$name.log" 2>&1
    if ($LASTEXITCODE) { Get-Content "${WorkDir}/build-crt-$name.log" -Tail 30 | ForEach-Object { Write-Host $_ }; throw "[$name] compiler-rt build failed" }
    & $cmakeExe --install $crtBuild >> "${WorkDir}/build-crt-$name.log" 2>&1
    $crtLib = "${crtOut}/lib/windows"
    if ($LASTEXITCODE -or !(Test-Path "$crtLib/clang_rt.builtins-x86_64.lib") -or !(Test-Path "$crtLib/clang_rt.profile-x86_64.lib")) { throw "[$name] compiler-rt install failed" }
    $instRoot = Split-Path $targetBin -Parent
    $rtDir = (Get-ChildItem "${instRoot}/lib/clang" -Directory | Sort-Object Name -Descending | Select-Object -First 1).FullName
    foreach ($sub in 'lib/windows', 'lib/x86_64-pc-windows-msvc') { New-Item -ItemType Directory -Force "${rtDir}/${sub}" | Out-Null }
    Copy-Item -Force "$crtLib/clang_rt.builtins-x86_64.lib" "${rtDir}/lib/windows/clang_rt.builtins-x86_64.lib"
    Copy-Item -Force "$crtLib/clang_rt.profile-x86_64.lib" "${rtDir}/lib/windows/clang_rt.profile-x86_64.lib"
    Copy-Item -Force "$crtLib/clang_rt.builtins-x86_64.lib" "${rtDir}/lib/x86_64-pc-windows-msvc/clang_rt.builtins.lib"
    Copy-Item -Force "$crtLib/clang_rt.profile-x86_64.lib" "${rtDir}/lib/x86_64-pc-windows-msvc/clang_rt.profile.lib"
    if (!$KeepStages) { Remove-Item -Recurse -Force -ErrorAction Ignore $crtBuild, $crtOut }
}

# Stage 1: bootstrap release compiler built by the stage-0 host clang
$s1Dir = "${WorkDir}/stage1"
$s1Inst = "${WorkDir}/out-stage1"
$s1Bin = "${s1Inst}/bin"
$profData = "${WorkDir}/llvm.profdata"
if ($Phase -eq 'final') {
    $s1Inst = (Resolve-Path $Stage1Dir -ErrorAction Stop).Path.Replace('\', '/').TrimEnd('/')
    $s1Bin = "${s1Inst}/bin"
    foreach ($tool in @('clang.exe', 'clang++.exe', 'lld-link.exe', 'llvm-profdata.exe')) {
        if (!(Test-Path "${s1Bin}/${tool}")) { throw "Stage 1 toolchain missing ${tool}: ${s1Bin}" }
    }
    $profData = (Resolve-Path $ProfileFile -ErrorAction Stop).Path.Replace('\', '/')
    loginf i "Using Stage 1 toolchain from $s1Inst and profile $profData ($((Get-Item $profData).Length) bytes)"
} elseif ($Phase -in 'all', 'stages') {
    $stage1Flags = @(
        "-DCMAKE_C_COMPILER=$LLVM0/bin/clang.exe",
        "-DCMAKE_CXX_COMPILER=$LLVM0/bin/clang++.exe",
        '-DCMAKE_C_COMPILER_TARGET=x86_64-pc-windows-msvc',
        '-DCMAKE_CXX_COMPILER_TARGET=x86_64-pc-windows-msvc',
        '-DCMAKE_C_FLAGS=-O3 -fms-runtime-lib=static -D_CRT_SECURE_NO_WARNINGS',
        '-DCMAKE_CXX_FLAGS=-O3 -fms-runtime-lib=static -D_CRT_SECURE_NO_WARNINGS',
        "-DCMAKE_EXE_LINKER_FLAGS=-L${PREFIX}/lib -fuse-ld=lld -fms-runtime-lib=static",
        "-DCMAKE_SHARED_LINKER_FLAGS=-fuse-ld=lld -fms-runtime-lib=static"
    )
    Invoke-CMakeBuild 'stage1' $s1Dir $stage1Flags $finalTools "$LLVM0/bin"
    Copy-ToolchainExtras $s1Dir $s1Inst
    if (!$KeepStages) { Remove-Item -Recurse -Force -ErrorAction Ignore $s1Dir }
    Build-CompilerRT $s1Bin $s1Bin 'stage1'
}
if ($Phase -in 'all', 'stages', 'final') {
    $env:PATH = "${s1Bin};${OPT}/cmake/bin;${OPT}/ninja;${OPT}/python;${OPT}/nasm;${PREFIX}/bin;$basePath"
    $commonProf = @(
        "-DCMAKE_C_COMPILER=${s1Bin}/clang.exe",
        "-DCMAKE_CXX_COMPILER=${s1Bin}/clang++.exe",
        '-DCMAKE_C_COMPILER_TARGET=x86_64-pc-windows-msvc',
        '-DCMAKE_CXX_COMPILER_TARGET=x86_64-pc-windows-msvc',
        "-DLLVM_NATIVE_TOOL_DIR=${s1Bin}"
    )
    $profdataExe = "${s1Bin}/llvm-profdata.exe"
}

$profDir = "${WorkDir}/profiles"
if ($Phase -in 'all', 'stages') {
    # Stage 2: IR-instrumented compiler built by stage-1 clang
    $s2Dir = "${WorkDir}/stage2-instrumented"
    New-Item -ItemType Directory -Force $profDir | Out-Null
    $stage2Flags = $commonProf + @(
        '-DLLVM_BUILD_INSTRUMENTED=IR',
        "-DLLVM_PROFILE_DATA_DIR=$profDir",
        '-DLLVM_PARALLEL_LINK_JOBS=2',
        '-DCMAKE_C_FLAGS=-O3 -flto=thin -fms-runtime-lib=static -D_CRT_SECURE_NO_WARNINGS -Wno-everything',
        '-DCMAKE_CXX_FLAGS=-O3 -flto=thin -fms-runtime-lib=static -D_CRT_SECURE_NO_WARNINGS -Wno-everything',
        "-DCMAKE_EXE_LINKER_FLAGS=-L${PREFIX}/lib -fuse-ld=lld -flto=thin -fms-runtime-lib=static",
        "-DCMAKE_SHARED_LINKER_FLAGS=-fuse-ld=lld -flto=thin -fms-runtime-lib=static"
    )
    Invoke-CMakeBuild 'stage2' $s2Dir $stage2Flags $finalTools $s1Bin

    $s2Inst = "${WorkDir}/out-stage2"
    Copy-ToolchainExtras $s2Dir "${s2Inst}"
    Build-CompilerRT "${s2Inst}/bin" "${s2Inst}/bin" 'stage2'
    if (!$KeepStages) { Remove-Item -Recurse -Force -ErrorAction Ignore $s2Dir }

    if ($Phase -eq 'stages') {
        $stateDir = "${Root}/pgo-state"
        if (Test-Path $stateDir) { Remove-Item -Recurse -Force $stateDir }
        New-Item -ItemType Directory -Force $stateDir | Out-Null
        Copy-Item -Recurse -Force $s1Inst "${stateDir}/out-stage1"
        Copy-Item -Recurse -Force $s2Inst "${stateDir}/out-stage2"
        if (!$KeepStages) { Remove-Item -Recurse -Force -ErrorAction Ignore $s1Inst, $s2Inst }
        loginf g "Stage 1 and Stage 2 toolchains staged in $stateDir"
        exit 0
    }
} elseif ($Phase -eq 'train') {
    $s2Inst = (Resolve-Path $Stage2Dir -ErrorAction Stop).Path.Replace('\', '/').TrimEnd('/')
    foreach ($tool in @('clang.exe', 'clang++.exe', 'llvm-profdata.exe')) {
        if (!(Test-Path "${s2Inst}/bin/${tool}")) { throw "Stage 2 toolchain missing ${tool}: ${s2Inst}" }
    }
    loginf i "Using Stage 2 toolchain from $s2Inst"
    $profdataExe = "${s2Inst}/bin/llvm-profdata.exe"
}

if ($Phase -in 'all', 'train') {
    if (Test-Path $profDir) { Remove-Item -Recurse -Force $profDir }
    New-Item -ItemType Directory -Force $profDir | Out-Null

    $trainRoot = "${WorkDir}/training-root"
    if (Test-Path "${trainRoot}/state") { Remove-Item -Recurse -Force "${trainRoot}/state" }

    # Pre-seed tool staging from host opt to avoid re-downloading compilers/tools inside training root
    New-Item -ItemType Directory -Force "${trainRoot}/opt" | Out-Null
    foreach ($item in Get-ChildItem "${OPT}" -Directory -ErrorAction Ignore | Where-Object { $_.Name -ne 'llvm' }) {
        $dst = "${trainRoot}/opt/$($item.Name)"
        if (!(Test-Path $dst)) {
            New-Item -ItemType Junction -Path ($dst.Replace('/', '\')) -Target $item.FullName | Out-Null
        }
    }
    # msys junctioned from host to reuse staged host shell; shim is created per-root so training wrappers point at trainLlvm
    foreach ($d in 'msys') {
        if ((Test-Path "${Root}/${d}") -and !(Test-Path "${trainRoot}/${d}")) {
            New-Item -ItemType Junction -Path "${trainRoot}\${d}" -Target ("${Root}/${d}".Replace('/', '\')) | Out-Null
        }
    }
    if (Test-Path "${Root}/cache") {
        if (!(Test-Path "${trainRoot}/cache")) { New-Item -ItemType Junction -Path "${trainRoot}\cache" -Target ("${Root}/cache".Replace('/', '\')) | Out-Null }
    }

    # point build.ps1's LLVM dir to instrumented compiler by giving a real directory (MSYS cannot invoke symlinks easily)
    $trainLlvm = "${WorkDir}/train-llvm"
    if (Test-Path $trainLlvm) { Remove-Item -Recurse -Force $trainLlvm }
    Copy-Item -Recurse -Force "${s2Inst}" $trainLlvm

    $trainTools = if ($Phase -eq 'train') { "${trainLlvm}/bin" } else { $s1Bin }
    $env:PATH = "${trainTools};${OPT}/cmake/bin;${OPT}/ninja;${OPT}/python;${OPT}/nasm;" + $env:PATH
    $env:LLVM_PROFILE_FILE = "${profDir}/train_%8m.profraw"
    $trainArgs = @('--root', $trainRoot, '--llvm', $trainLlvm, '--jobs', '2', '--inner', "$([Math]::Max(2, [int]($Jobs / 2)))", '--no-native')
    if ($TrainOnly) { $trainArgs += @('--only', $TrainOnly) }
    loginf b "Training PGO on native project build (only=$(if ($TrainOnly) { $TrainOnly } else { 'all' }))"
    & pwsh -NoProfile -ExecutionPolicy Bypass -File "${repoRoot}/build/build.ps1" @trainArgs
    if ($LASTEXITCODE) { throw "instrumented training build failed ($LASTEXITCODE)" }
    Remove-Item Env:LLVM_PROFILE_FILE -ErrorAction Ignore

    $rawFiles = @(Get-ChildItem -Path $profDir -Filter '*.profraw' -File -ErrorAction Ignore | ForEach-Object FullName)
    log "Collected $($rawFiles.Count) .profraw profile files"
    if ($rawFiles.Count -lt 1) { throw "no profraw files generated" }
    $profList = "${WorkDir}/profraw.list"
    [IO.File]::WriteAllLines($profList, $rawFiles, [Text.UTF8Encoding]::new($false))
    & $profdataExe merge --sparse=true --input-files="$profList" -output="$profData"
    if ($LASTEXITCODE) { throw "llvm-profdata merge failed ($LASTEXITCODE)" }
    log "Merged profile size: $((Get-Item $profData).Length) bytes"

    if ($Phase -eq 'train') {
        $stateDir = "${Root}/pgo-state"
        New-Item -ItemType Directory -Force $stateDir | Out-Null
        Copy-Item -Force $profData "${stateDir}/llvm.profdata"
        if (!(Test-Path "${stateDir}/llvm.profdata")) { throw 'failed to stage merged PGO profile' }
    }
    if (!$KeepStages) {
        Remove-Item -Recurse -Force -ErrorAction Ignore $s2Inst, $trainRoot, $trainLlvm, $profDir, $profList
    }
    if ($Phase -eq 'train') {
        loginf g "Training profile staged in $stateDir"
        exit 0
    }
}

# Stage 3: final PGO-optimized compiler
$s3Dir = "${WorkDir}/stage3-pgo"
$stage3Flags = $commonProf + @(
    "-DLLVM_PROFDATA_FILE=$profData",
    '-DLLVM_PARALLEL_LINK_JOBS=2',
    '-DCMAKE_C_FLAGS=-O3 -flto=thin -fms-runtime-lib=static -D_CRT_SECURE_NO_WARNINGS -Wno-everything -Wno-backend-plugin',
    '-DCMAKE_CXX_FLAGS=-O3 -flto=thin -fms-runtime-lib=static -D_CRT_SECURE_NO_WARNINGS -Wno-everything -Wno-backend-plugin',
    "-DCMAKE_EXE_LINKER_FLAGS=-L${PREFIX}/lib -fuse-ld=lld -flto=thin -fms-runtime-lib=static",
    "-DCMAKE_SHARED_LINKER_FLAGS=-fuse-ld=lld -flto=thin -fms-runtime-lib=static"
)
Invoke-CMakeBuild 'stage3' $s3Dir $stage3Flags $finalTools $s1Bin

$s3Inst = "${WorkDir}/out-stage3"
Copy-ToolchainExtras $s3Dir "${s3Inst}"
Build-CompilerRT "${s3Inst}/bin" "${s3Inst}/bin" 'stage3'
if (!$KeepStages) { Remove-Item -Recurse -Force -ErrorAction Ignore $s3Dir, $s1Inst }

# Validate final PGO compiler
$verOut = & "${s3Inst}/bin/clang.exe" --version 2>&1
log "Final compiler: $verOut"
$trainHello = "${WorkDir}/pgo-smoke.cpp"
[IO.File]::WriteAllText($trainHello, "#include <cstdio>`n#include <vector>`n#include <algorithm>`nint main(){ std::vector<int> v{5,3,1,4}; std::sort(v.begin(), v.end()); std::printf(`"%d\n`", v[0]); return v[0]-1; }`n", [Text.UTF8Encoding]::new($false))
& "${s3Inst}/bin/clang++.exe" -O3 -flto=thin -fuse-ld=lld -fms-runtime-lib=static $trainHello -o "${WorkDir}/pgo-smoke.exe"
if ($LASTEXITCODE) { throw "PGO compiler failed to compile smoke program" }
& "${WorkDir}/pgo-smoke.exe"
if ($LASTEXITCODE) { throw "PGO-compiled smoke binary failed at runtime" }

# Self-contained archive in the layout build.ps1 --llvm expects (<dir>/bin/clang.exe)
$pkgName = 'llvm-main-pgo-win64'
$pkgDir = "${WorkDir}/pkg/${pkgName}"
if (Test-Path "${WorkDir}/pkg") { Remove-Item -Recurse -Force "${WorkDir}/pkg" }
New-Item -ItemType Directory -Force $pkgDir | Out-Null
Copy-Item -Recurse -Force "${s3Inst}/*" $pkgDir/

$manifest = [ordered]@{
    llvmVersion = $Version
    tag = $ref
    branch = $branch
    sourceCommit = $commit
    buildType = 'IR PGO'
    projects = $Projects
    targets = $Targets
    crt = 'MSVC static (/MT)'
    clangVersion = ($verOut -join ' ')
    profileFileBytes = (Get-Item $profData).Length
    dateUtc = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
}
$manifest | ConvertTo-Json -Depth 3 | Set-Content "${pkgDir}/pgo-manifest.json" -Encoding utf8
$manifest | ConvertTo-Json -Depth 3 | Set-Content "${s3Inst}/pgo-manifest.json" -Encoding utf8

if (!$SkipPackage) {
    $artDir = "${Root}/artifacts"
    New-Item -ItemType Directory -Force $artDir | Out-Null
    $manifest | ConvertTo-Json -Depth 3 | Set-Content "${artDir}/${pkgName}.manifest.json" -Encoding utf8
    $sevenZip = "${OPT}/tools-bin/7za.exe"
    if (!(Test-Path $sevenZip)) {
        New-Item -ItemType Directory -Force "${OPT}/tools-bin" | Out-Null
        $zTmp = "${WorkDir}/7z-stage"
        Remove-Item -Recurse -Force -ErrorAction Ignore $zTmp
        New-Item -ItemType Directory -Force $zTmp | Out-Null
        try {
            $zBody = & curl.exe -fsSL 'https://github.com/ip7z/7zip/releases/latest'
            if ($LASTEXITCODE) { throw 'failed to resolve latest 7-Zip release' }
            $zm = [regex]::Match(($zBody -join "`n"), '/releases/tag/(\d+\.\d+)')
            if (!$zm.Success) { throw 'could not parse 7-Zip release version' }
            $zVer = $zm.Groups[1].Value
            $zCompact = $zVer -replace '\.', ''
            & curl.exe -fsSL "https://github.com/ip7z/7zip/releases/download/${zVer}/7zr.exe" -o "${zTmp}/7zr.exe"
            if ($LASTEXITCODE) { throw 'failed to download 7zr.exe' }
            & curl.exe -fsSL "https://github.com/ip7z/7zip/releases/download/${zVer}/7z${zCompact}-extra.7z" -o "${zTmp}/7z-extra.7z"
            if ($LASTEXITCODE) { throw 'failed to download 7z-extra.7z' }
            & "${zTmp}/7zr.exe" e -y "-o${zTmp}" "${zTmp}/7z-extra.7z" 'x64/7za.exe' | Out-Null
            if ($LASTEXITCODE -or !(Test-Path "${zTmp}/7za.exe")) { throw 'failed to extract x64/7za.exe' }
            Move-Item -Force "${zTmp}/7za.exe" $sevenZip
        } finally {
            Remove-Item -Recurse -Force -ErrorAction Ignore $zTmp
        }
    }
    Push-Location "${WorkDir}/pkg"
    try {
        & $sevenZip a -mx9 '-m0=LZMA2:d=512m:fb=273:mc=1000' -ms=on -mmt=2 "${artDir}/${pkgName}.7z" $pkgName | Out-Host
        if ($LASTEXITCODE -or !(Test-Path "${artDir}/${pkgName}.7z")) { throw "7z archive creation failed" }
    } finally { Pop-Location }
    $sums = @(Get-FileHash "${artDir}/${pkgName}.7z" -Algorithm SHA256 | ForEach-Object { "$($_.Hash.ToLowerInvariant())  $(Split-Path -Leaf $_.Path)" })
    $sums | Set-Content "${artDir}/llvm-main-pgo-checksums.sha256" -Encoding ascii
    loginf g "Packaged LLVM PGO toolchain into $artDir"
}

if (!$KeepStages) {
    $cleanup = @($s3Dir)
    if ($Phase -eq 'final') {
        $cleanup += @($s1Inst)
    }
    if ($Phase -ne 'final') {
        $cleanup += @($s1Dir, $s1Inst, $s2Dir, $s2Inst, $trainRoot, $trainLlvm, $profDir)
    }
    foreach ($d in $cleanup) { Remove-Item -Recurse -Force -ErrorAction Ignore $d }
}

if ($env:GITHUB_OUTPUT) {
    "version=$Version" | Add-Content $env:GITHUB_OUTPUT
    "stage_dir=$pkgDir" | Add-Content $env:GITHUB_OUTPUT
}
loginf g "Done."
