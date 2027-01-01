function Clear-GnuWl($path) {
    $t = [IO.File]::ReadAllText($path)
    $t = [regex]::Replace($t, 'LDFLAGS="\$LDFLAGS -Wl,[^"]*"', ':')
    $t = [regex]::Replace($t, 'LDFLAGSCLI="\$LDFLAGSCLI -Wl,[^"]*"', ':')
    $t = [regex]::Replace($t, 'SOFLAGS="\$SOFLAGS -Wl,[^"]*"', ':')
    [IO.File]::WriteAllText($path, $t, [Text.UTF8Encoding]::new($false))
}

function build_dav1d {
    enter_src 'dav1d'; $s = $script:SRC_DIR
    ms $s "${s}/build-fc" @('-Denable_tools=false', '-Denable_examples=false', '-Denable_tests=false')
    Copy-LibAlias @('libdav1d', 'dav1d') 'dav1d.lib'
    Write-Pc 'dav1d' 'AV1 decoding library' '1.5.1' '-L${libdir} -ldav1d' '-I${includedir}'
}

function build_vmaf {
    enter_src 'vmaf'; $s = $script:SRC_DIR
    Set-Content -NoNewline "${s}/libvmaf/tools/meson.build" -Value ''
    # win32 pthread shim with fc_ symbols to avoid duplicate symbols with librist's pthread shim
    $shDir = "${s}/fc-win32-pthread"
    New-Item -ItemType Directory -Force $shDir | Out-Null
    @'
#pragma once
#include <windows.h>
typedef HANDLE pthread_t;
typedef CRITICAL_SECTION pthread_mutex_t;
typedef CONDITION_VARIABLE pthread_cond_t;
static inline int pthread_mutex_init(pthread_mutex_t *m, const void *a) { (void)a; InitializeCriticalSection(m); return 0; }
static inline int pthread_mutex_destroy(pthread_mutex_t *m) { DeleteCriticalSection(m); return 0; }
static inline int pthread_mutex_lock(pthread_mutex_t *m) { EnterCriticalSection(m); return 0; }
static inline int pthread_mutex_unlock(pthread_mutex_t *m) { LeaveCriticalSection(m); return 0; }
static inline int pthread_cond_init(pthread_cond_t *c, const void *a) { (void)a; InitializeConditionVariable(c); return 0; }
static inline int pthread_cond_destroy(pthread_cond_t *c) { (void)c; return 0; }
static inline int pthread_cond_wait(pthread_cond_t *c, pthread_mutex_t *m) { return SleepConditionVariableCS(c, m, INFINITE) ? 0 : 1; }
static inline int pthread_cond_signal(pthread_cond_t *c) { WakeConditionVariable(c); return 0; }
static inline int pthread_cond_broadcast(pthread_cond_t *c) { WakeAllConditionVariable(c); return 0; }
int fc_pthread_create(pthread_t *t, const void *attr, void *(*start)(void *), void *arg);
int fc_pthread_detach(pthread_t t);
#define pthread_create fc_pthread_create
#define pthread_detach fc_pthread_detach
'@ | Set-Content "${shDir}/pthread.h" -Encoding ascii
    @'
#include "pthread.h"
#include <process.h>
typedef struct { void *(*fn)(void *); void *arg; } fc_thr_start;
static unsigned __stdcall fc_thr_tramp(void *p) {
    fc_thr_start st = *(fc_thr_start *)p;
    free(p);
    st.fn(st.arg);
    return 0;
}
int fc_pthread_create(pthread_t *t, const void *attr, void *(*start)(void *), void *arg) {
    (void)attr;
    fc_thr_start *st = (fc_thr_start *)malloc(sizeof(fc_thr_start));
    if (!st) return 1;
    st->fn = start; st->arg = arg;
    uintptr_t h = _beginthreadex(NULL, 0, fc_thr_tramp, st, 0, NULL);
    if (!h) { free(st); return 1; }
    *t = (HANDLE)h;
    return 0;
}
int fc_pthread_detach(pthread_t t) { return CloseHandle(t) ? 0 : 1; }
'@ | Set-Content "${shDir}/shim.c" -Encoding ascii
    & "$LLVM_DIR/bin/clang.exe" -O3 -flto=full -fms-runtime-lib=static -I"$shDir" -c "${shDir}/shim.c" -o "${shDir}/shim.obj"
    if ($LASTEXITCODE) { die 'vmaf win32 pthread shim compile failed' }
    & "$LLVM_DIR/bin/llvm-lib.exe" "/out:${shDir}/shim.lib" "${shDir}/shim.obj"
    if ($LASTEXITCODE) { die 'vmaf win32 pthread shim lib failed' }
    # msvc stl needs c++14+; m_pi needs _use_math_defines
    Get-ChildItem "${s}/libvmaf" -Recurse -Filter 'meson.build' | ForEach-Object {
        $mt = [IO.File]::ReadAllText($_.FullName).Replace('cpp_std=c++11', 'cpp_std=c++17')
        if ($mt -ne [IO.File]::ReadAllText($_.FullName)) { [IO.File]::WriteAllText($_.FullName, $mt, [Text.UTF8Encoding]::new($false)) }
    }
    ms "${s}/libvmaf" "${s}/build-fc" @('-Dbuilt_in_models=true', '-Denable_tests=false', '-Denable_docs=false', '-Denable_float=true', '-Denable_avx512=true', '-Denable_asm=true', '-Dcpp_std=c++17', "-Dc_args=${env:COMMON_CFLAGS} -D_USE_MATH_DEFINES -I${shDir}", "-Dcpp_args=${env:COMMON_CFLAGS} -D_USE_MATH_DEFINES -Wno-c++14-extensions -I${shDir}")
    $vmafLib = Get-ChildItem "${PREFIX}/lib" -File -ErrorAction Ignore | Where-Object { $_.Name -in 'vmaf.lib', 'libvmaf.a', 'libvmaf.lib' } | Select-Object -First 1
    if (!$vmafLib) { throw 'vmaf static library not installed' }
    & "$LLVM_DIR/bin/llvm-lib.exe" $vmafLib.FullName "${shDir}/shim.lib" "/out:${PREFIX}/lib/vmaf.lib"
    if ($LASTEXITCODE) { die 'merging vmaf shim lib failed' }
    Remove-Item "${PREFIX}/lib/libvmaf.a" -Force -ErrorAction Ignore
    Write-Pc 'libvmaf' 'VMAF quality metric' '3.0.0' '-L${libdir} -lvmaf -lcpmt -lconcrt' '-I${includedir}/libvmaf'
}

function build_svtav1 {
    enter_src 'svtav1'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DBUILD_TESTING=OFF', '-DBUILD_APPS=OFF', '-DSVT_AV1_LTO=OFF')
    Copy-LibAlias @('SvtAv1Enc', 'libSvtAv1Enc') 'SvtAv1Enc.lib'
    $svtHdr = if (Test-Path "${PREFIX}/include/svt-av1/EbSvtAv1Enc.h") { '-I${includedir}/svt-av1' } else { '-I${includedir}' }
    Write-Pc 'SvtAv1Enc' 'SVT-AV1 encoder (Tritium)' '3.0.0' '-L${libdir} -lSvtAv1Enc' $svtHdr
}

function build_davs2 {
    enter_src 'davs2'; $s = $script:SRC_DIR
    $cfg = "${s}/build/linux/configure"
    $t = (Get-Content -Raw $cfg).Replace('host=`${BUILDPATH}/config.sub $host`', 'host=x86_64-w64-mingw32').Replace('$CC $CFLAGS conftest.c -c -o conftest.o', '$CC $CFLAGS -fno-lto conftest.c -c -o conftest.o') -replace 'EGIB', 'bss' -replace 'naidnePF', 'bss'
    [IO.File]::WriteAllText($cfg, $t, [Text.UTF8Encoding]::new($false))
    Clear-GnuWl $cfg
    $nr = 'AUTOCONF=: AUTOHEADER=: AUTOMAKE=: ACLOCAL=: AUTORECONF=: LIBTOOLIZE=:'
    $ih = "${s}/source/common/vec/intrinsic.h"
    if (Test-Path $ih) { (Get-Content -Raw $ih).Replace('#if _MSC_VER', '#if defined(_MSC_VER) && !defined(__clang__)') | Set-Content $ih -NoNewline -Encoding utf8 }
    at $s 'build/linux' @("--prefix=${PREFIX}", '--disable-cli', '--enable-pic') -cfgRel 'build/linux/configure' -NoBuildFlag -makeCmd "sed -i 's|^CFLAGS=|CFLAGS=-DDAVS2_EXPORTS -Wno-error -Wno-incompatible-pointer-types -Wno-incompatible-function-pointer-types -Wno-macro-redefined |' config.mak && sed -i 's|^SRCCLI = test/test.c|SRCCLI =|' Makefile && make -j$($script:INNER_JOBS) lib-static $nr" -installCmd "cp -f libdavs2.lib ${PREFIX}/lib/davs2.lib || cp -f libdavs2.a ${PREFIX}/lib/davs2.lib; cp -f ${s}/source/davs2.h ${s}/source/davs2_config.h ${PREFIX}/include/ 2>/dev/null || cp -f ${s}/source/*.h ${PREFIX}/include/"
    Sync-LibNames
    Copy-LibAlias @('davs2', 'libdavs2') 'davs2.lib'
    if (Test-Path "${PREFIX}/include/davs2.h") { (Get-Content -Raw "${PREFIX}/include/davs2.h").Replace('__declspec(dllimport)', '') | Set-Content "${PREFIX}/include/davs2.h" -NoNewline -Encoding ascii }
    Write-Pc 'davs2' 'AVS2 decoder' '1.6.0' '-L${libdir} -ldavs2' '-I${includedir}'
}

function build_xavs2 {
    enter_src 'xavs2'; $s = $script:SRC_DIR
    $cfg = "${s}/build/linux/configure"
    $t = (Get-Content -Raw $cfg).Replace('host=`${BUILDPATH}/config.sub $host`', 'host=x86_64-w64-mingw32').Replace('$CC $CFLAGS conftest.c -c -o conftest.o', '$CC $CFLAGS -fno-lto conftest.c -c -o conftest.o') -replace 'EGIB', 'bss' -replace 'naidnePF', 'bss'
    [IO.File]::WriteAllText($cfg, $t, [Text.UTF8Encoding]::new($false))
    Clear-GnuWl $cfg
    $ih = "${s}/source/common/vec/intrinsic.h"
    if (Test-Path $ih) { (Get-Content -Raw $ih).Replace('#if _MSC_VER', '#if defined(_MSC_VER) && !defined(__clang__)') | Set-Content $ih -NoNewline -Encoding utf8 }
    $nr = 'AUTOCONF=: AUTOHEADER=: AUTOMAKE=: ACLOCAL=: AUTORECONF=: LIBTOOLIZE=:'
    at $s 'build/linux' @("--prefix=${PREFIX}", '--disable-cli', '--enable-pic', '--disable-avs', '--disable-swscale', '--disable-lavf', '--disable-ffms', '--disable-gpac', '--disable-lsmash', '--extra-asflags=-w-macro-params-legacy') -cfgRel 'build/linux/configure' -NoBuildFlag -makeCmd "sed -i 's|^CFLAGS=|CFLAGS=-DXAVS2_EXPORTS -Wno-error -Wno-incompatible-pointer-types -Wno-incompatible-function-pointer-types -Wno-macro-redefined |' config.mak && make -j$($script:INNER_JOBS) lib-static $nr" -installCmd "cp -f libxavs2.lib ${PREFIX}/lib/xavs2.lib || cp -f libxavs2.a ${PREFIX}/lib/xavs2.lib; cp -f ${s}/source/xavs2.h ${PREFIX}/include/; [ -f ${s}/build/linux/xavs2_config.h ] && cp -f ${s}/build/linux/xavs2_config.h ${PREFIX}/include/ || true"
    Sync-LibNames
    Copy-LibAlias @('xavs2', 'libxavs2') 'xavs2.lib'
    if (Test-Path "${PREFIX}/include/xavs2.h") { (Get-Content -Raw "${PREFIX}/include/xavs2.h").Replace('__declspec(dllimport)', '') | Set-Content "${PREFIX}/include/xavs2.h" -NoNewline -Encoding ascii }
    Write-Pc 'xavs2' 'AVS2 encoder' '1.3.0' '-L${libdir} -lxavs2' '-I${includedir}'
}

function build_uavs3d {
    enter_src 'uavs3d'; $s = $script:SRC_DIR
    $srcCmDir = if (Test-Path "${s}/build/linux/CMakeLists.txt") { "${s}/build/linux" } else { $s }
    if (Test-Path "${s}/version.sh") {
        $prevEap = $ErrorActionPreference
        try { $ErrorActionPreference = 'Continue'; shrn "cd $(posix_path $s) && sh version.sh $(posix_path $s) || true" } finally { $ErrorActionPreference = $prevEap }
    }
    if (!(Test-Path "${s}/version.h")) { Set-Content "${s}/version.h" "#define VERSION_STR `"1.2.0`"`n#define VERSION_TYPE `"release`"`n#define VERSION_SHA1 `"00000000`"" -Encoding ascii }
    $topCm = "${srcCmDir}/CMakeLists.txt"
    if (Test-Path $topCm) {
        $ct = [IO.File]::ReadAllText($topCm) -replace 'add_executable\(uavs3dec[^\r\n]*', '# skip uavs3dec test app' -replace 'target_link_libraries\(uavs3dec[^\r\n]*', ''
        [IO.File]::WriteAllText($topCm, $ct, [Text.UTF8Encoding]::new($false))
    }
    cm_fresh $srcCmDir "${s}/build-fc" @('-DCOMPILE_10BIT=1', '-DCMAKE_POLICY_VERSION_MINIMUM=3.5', "-DCMAKE_CXX_FLAGS=${env:COMMON_CFLAGS} -std=c++17 -Wno-macro-redefined -Wno-incompatible-function-pointer-types", "-DCMAKE_C_FLAGS=${env:COMMON_CFLAGS} -DTIME_SCALE=1000000 -Wno-macro-redefined")
    Copy-LibAlias @('uavs3d', 'libuavs3d') 'uavs3d.lib'
    if (Test-Path "${PREFIX}/include/uavs3d.h") { (Get-Content -Raw "${PREFIX}/include/uavs3d.h").Replace('__declspec(dllimport)', '') | Set-Content "${PREFIX}/include/uavs3d.h" -NoNewline -Encoding ascii }
    Write-Pc 'uavs3d' 'AVS3 decoder' '1.1.41' '-L${libdir} -luavs3d' '-I${includedir}'
}

function build_lcevcdec {
    enter_src 'lcevcdec'; $s = $script:SRC_DIR
    # clang lacks _div128 intrinsic; substitute __uint128_t
    $clk = "${s}/src/common/include/LCEVC/common/detail/clock_win32.h"
    if (Test-Path $clk) {
        $ct = [IO.File]::ReadAllText($clk).Replace('_div128(units, 0, performanceCounterFrequency(), &remainder)', '(uint64_t)(((__uint128_t)units << 64) / (__uint128_t)performanceCounterFrequency())')
        [IO.File]::WriteAllText($clk, $ct, [Text.UTF8Encoding]::new($false))
    }
    $acc = "${s}/src/common/src/acceleration.c"
    if (Test-Path $acc) {
        $at = [IO.File]::ReadAllText($acc)
        if ($at -notmatch '#include <intrin.h>') { $at = "#include <intrin.h>`n" + $at; [IO.File]::WriteAllText($acc, $at, [Text.UTF8Encoding]::new($false)) }
    }
    $cfLce = "${env:COMMON_CFLAGS} -DNOMINMAX -DVNDisablePipelineAPI -DVNDisablePublicAPI"
    cm_fresh $s "${s}/build-fc" @('-DVN_SDK_EXECUTABLES=OFF', '-DVN_SDK_SAMPLE_SOURCE=OFF', '-DVN_SDK_TRACING=OFF', '-DVN_SDK_METRICS=OFF', '-DVN_SDK_SYSTEM_INSTALL=ON', '-DVN_SDK_PIPELINE_LEGACY=OFF', '-DVN_SDK_PIPELINE_VULKAN=OFF', "-DCMAKE_C_FLAGS=$cfLce", "-DCMAKE_CXX_FLAGS=$cfLce -std=c++17")
    Remove-Item -Recurse -Force -ErrorAction Ignore "${PREFIX}/share"
    Get-ChildItem "${PREFIX}/lib" -Filter 'liblcevc*.a' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction Ignore
    $bt = Get-ChildItem "$LLVM_DIR/lib/clang" -Recurse -Filter 'clang_rt.builtins-x86_64.lib' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($bt) { Copy-Item $bt.FullName "${PREFIX}/lib/clang_rt.builtins-x86_64.lib" -Force }
    Sync-LibNames
    Get-ChildItem "${PREFIX}/include/LCEVC" -Recurse -Filter '*.h' -ErrorAction SilentlyContinue | ForEach-Object {
        $t = [IO.File]::ReadAllText($_.FullName).Replace('__declspec(dllimport)', '')
        [IO.File]::WriteAllText($_.FullName, $t, [Text.UTF8Encoding]::new($false))
    }
    Write-Pc 'lcevc_dec' 'LCEVC decoder' '4.3.1' '-L${libdir} -llcevc_dec_api -llcevc_dec_api_utility -llcevc_dec_pipeline_cpu -llcevc_dec_pipeline -llcevc_dec_enhancement -llcevc_dec_pixel_processing -llcevc_dec_common -lclang_rt.builtins-x86_64 -lcpmt -lconcrt' '-I${includedir} -DVNDisablePublicAPI -DVNDisablePipelineAPI'
}

function build_x264 {
    enter_src 'x264'; $s = $script:SRC_DIR
    Clear-GnuWl "${s}/configure"
    $cfgPath = "${s}/configure"
    $cfgTxt = [IO.File]::ReadAllText($cfgPath)
    $cfgNew = $cfgTxt -replace 'if cc_check .* -mpreferred-stack-boundary=6 ; then[\s\S]*?elif \[ \$stack_alignment -lt 16 \] ; then', 'if [ $stack_alignment -lt 16 ] ; then'
    if ($cfgNew -ne $cfgTxt) { [IO.File]::WriteAllText($cfgPath, $cfgNew, [Text.UTF8Encoding]::new($false)) }
    Get-ChildItem $s -Recurse -Include '*.o', 'libx264.a' -File -ErrorAction Ignore | Remove-Item -Force -ErrorAction Ignore
    at $s '' @("--prefix=${PREFIX}", '--disable-dependency-tracking', '--disable-cli', '--enable-static', '--disable-opencl', '--disable-lavf', '--disable-swscale')
    Copy-LibAlias @('libx264', 'x264') 'x264.lib'
    $pc = "${PREFIX}/lib/pkgconfig/x264.pc"
    if (!(Test-Path $pc)) { Write-Pc 'x264' 'H.264 encoder' '0.164' '-L${libdir} -lx264' '-I${includedir}' }
}

function build_x265 {
    enter_src 'x265'; $s = $script:SRC_DIR
    $json11 = "${s}/source/dynamicHDR10/json11/json11.cpp"
    if ((Test-Path $json11) -and !(has '#include <cstdint>' $json11)) {
        [IO.File]::WriteAllText($json11, "#include <cstdint>`n" + [IO.File]::ReadAllText($json11), [Text.UTF8Encoding]::new($false))
    }
    $common = @('-DENABLE_SHARED=OFF', '-DENABLE_CLI=OFF', '-DCMAKE_ASM_NASM_FLAGS=-w-macro-params-legacy', '-DENABLE_ALPHA=ON', '-DENABLE_TESTS=OFF', '-DWARNINGS_AS_ERRORS=OFF', '-DENABLE_LIBNUMA=OFF', '-DENABLE_SVT_HEVC=OFF')
    $b12 = "${s}/12bit-fc"; $b10 = "${s}/10bit-fc"; $b8 = "${s}/8bit-fc"
    foreach ($d in $b12, $b10, $b8) { Remove-Item -Recurse -Force -ErrorAction Ignore $d }
    cm -S "${s}/source" -B $b12 @common '-DHIGH_BIT_DEPTH=ON' '-DEXPORT_C_API=OFF' '-DENABLE_HDR10_PLUS=ON' '-DMAIN12=ON'
    cm_build $b12 @('x265-static')
    cm -S "${s}/source" -B $b10 @common '-DHIGH_BIT_DEPTH=ON' '-DEXPORT_C_API=OFF' '-DENABLE_HDR10_PLUS=ON' '-DMAIN12=OFF'
    cm_build $b10 @('x265-static')
    cm -S "${s}/source" -B $b8 @common '-DHIGH_BIT_DEPTH=OFF' '-DEXPORT_C_API=ON' '-DENABLE_HDR10_PLUS=OFF' '-DLINKED_10BIT=ON' '-DLINKED_12BIT=ON' '-DEXTRA_LIB=' '-DEXTRA_LINK_FLAGS='
    cm_build $b8 @('x265-static')
    $libs = @($b8, $b10, $b12).ForEach{
        $p = $_.Replace('\', '/')
        Get-ChildItem $p -Recurse -File -ErrorAction Ignore | Where-Object { $_.Extension -in '.lib', '.a' -and $_.Name -match 'x265' } | Sort-Object Length -Descending | Select-Object -First 1 -ExpandProperty FullName
    }
    $ar = "$LLVM_DIR/bin/llvm-lib.exe".Replace('/', '\')
    & $ar "-out:${PREFIX}/lib/x265.lib" @libs
    if ($LASTEXITCODE) { die 'llvm-lib failed merging x265 bitdepths' }
    Copy-Item "${s}/source/x265.h" "${PREFIX}/include/x265.h" -Force
    $cfgHdr = Get-ChildItem $b8 -Recurse -Filter 'x265_config.h' | Select-Object -First 1
    Copy-Item $cfgHdr.FullName "${PREFIX}/include/x265_config.h" -Force
    Write-Pc 'x265' 'H.265/HEVC encoder' '4.1' '-L${libdir} -lx265 -ladvapi32 -lstdc++' '-I${includedir}'
}

function build_libvpx {
    enter_src 'libvpx'; $s = $script:SRC_DIR
    $pPosix = $PREFIX
    $body = @"
set -e
$(get_msys_env)
cd $(posix_path $s)
if [ -f Makefile ]; then make clean > /dev/null 2>&1 || true; fi
./configure --target=x86_64-win64-gcc --disable-shared --enable-static --enable-pic --disable-examples --disable-tools --disable-docs --disable-unit-tests --enable-vp9-highbitdepth --prefix='${pPosix}'
make -j$($script:INNER_JOBS) HAVE_GNU_STRIP=no
make install HAVE_GNU_STRIP=no
"@
    shrn $body
    Copy-LibAlias @('libvpx', 'vpx') 'vpx.lib'
    Write-Pc 'vpx' 'WebM VP8/VP9 codec library' '1.15.0' '-L${libdir} -lvpx' '-I${includedir}'
}

function build_aom {
    enter_src 'aom'; $s = $script:SRC_DIR
    foreach ($p in Get-ChildItem "${script:ROOT_DIR}/patches/aom/*.patch" | Sort-Object Name) { patch_apply $s $p.FullName }
    $cf = "${env:COMMON_CFLAGS} -I${PREFIX}/include/libvmaf"
    cm_fresh $s "${s}/build-fc" @('-DENABLE_EXAMPLES=NO', '-DENABLE_TESTS=NO', '-DENABLE_TOOLS=NO', '-DCONFIG_TUNE_VMAF=1', "-DCMAKE_C_FLAGS=${cf}")
    Copy-LibAlias @('aom', 'libaom') 'aom.lib'
    Write-Pc 'aom' 'AV1 reference codec' '3.12.0' '-L${libdir} -laom -lvmaf' '-I${includedir}' 'libvmaf'
}

function build_rav1e {
    install_rust
    enter_src 'rav1e'; $s = $script:SRC_DIR
    $env:RUSTUP_TOOLCHAIN = 'stable-x86_64-pc-windows-msvc'
    $env:CC_x86_64_pc_windows_msvc = 'clang'
    $env:CXX_x86_64_pc_windows_msvc = 'clang++'
    $env:AR_x86_64_pc_windows_msvc = 'llvm-lib'
    # rustc's LLVM 23 cannot read LLVM 24 LTO bitcode from libgit2 C objects
    $rav1eCflags = $env:COMMON_CFLAGS -replace '\s*-flto(?:=\S+)?', ''
    $env:CFLAGS = $rav1eCflags
    $env:CXXFLAGS = $rav1eCflags
    $env:CFLAGS_x86_64_pc_windows_msvc = $rav1eCflags
    $env:CXXFLAGS_x86_64_pc_windows_msvc = $rav1eCflags
    $env:CARGO_REGISTRIES_CRATES_IO_PROTOCOL = 'sparse'
    $env:CARGO_PROFILE_RELEASE_LTO = 'fat'
    $env:CARGO_PROFILE_RELEASE_CODEGEN_UNITS = '1'
    $env:CARGO_TARGET_X86_64_PC_WINDOWS_MSVC_LINKER = "$LLVM_DIR/bin/lld-link.exe".Replace('/', '\')
    $env:LC_ALL = 'C'
    Push-Location $s
    try {
        & cargo update cc
        if ($LASTEXITCODE) { Write-Warning 'cargo update cc failed; trying pinned Cargo.lock' }
        New-Item -ItemType Directory -Force "${PREFIX}/lib/pkgconfig", "${PREFIX}/include/rav1e" | Out-Null
        # cargo-c --destdir join is broken on windows; copy artifacts directly
        & cargo cbuild --release --library-type=staticlib --crt-static --target=x86_64-pc-windows-msvc "--prefix=${PREFIX}"
        if ($LASTEXITCODE) { die 'cargo cbuild rav1e failed' }
        $relDir = "${s}/target/x86_64-pc-windows-msvc/release"
        Copy-Item "${relDir}/rav1e.lib" "${PREFIX}/lib/rav1e.lib" -Force
        Copy-Item "${relDir}/rav1e.h" "${PREFIX}/include/rav1e/rav1e.h" -Force
        $pcT = (Get-Content -Raw "${relDir}/rav1e.pc") -replace '-llegacy_stdio_definitions', '-llegacy_stdio_definitions -lbcrypt -ladvapi32 -lole32 -lshell32'
        Set-Content "${PREFIX}/lib/pkgconfig/rav1e.pc" $pcT -NoNewline -Encoding ascii
    } finally { Pop-Location }
    Copy-LibAlias @('rav1e', 'librav1e') 'rav1e.lib'
    if (!(Test-Path "${PREFIX}/lib/pkgconfig/rav1e.pc")) { Write-Pc 'rav1e' 'rav1e AV1 encoder' '0.7.1' '-L${libdir} -lrav1e -lstdc++ -lcpmt -lconcrt' '-I${includedir}' }
}

function build_vvenc {
    enter_src 'vvenc'; $s = $script:SRC_DIR
    # vvenc appends msvc /arch: flags which clang-gnu rejects
    Get-ChildItem "${s}/source" -Recurse -Filter 'CMakeLists.txt' | ForEach-Object {
        $t = [IO.File]::ReadAllText($_.FullName)
        $t2 = $t -replace '"/arch:AVX2"', '"-mavx2"' -replace '"/arch:AVX"', '"-mavx"' -replace '"/arch:SSE4.1"', '"-msse4.1"'
        if ($t2 -ne $t) { [IO.File]::WriteAllText($_.FullName, $t2, [Text.UTF8Encoding]::new($false)) }
    }
    cm_fresh $s "${s}/build-fc" @('-DVVENC_LIBRARY_ONLY=ON', '-DVVENC_ENABLE_WERROR=OFF', '-DVVENC_ENABLE_LINK_TIME_OPT=OFF', '-DVVENC_ENABLE_TRACING=OFF', '-DEXTRALIBS=-lstdc++', "-DCMAKE_CXX_FLAGS=${env:COMMON_CFLAGS} -msse4.1 -mavx2")
    Copy-LibAlias @('vvenc', 'libvvenc') 'vvenc.lib'
}

function build_kvazaar {
    enter_src 'kvazaar'; $s = $script:SRC_DIR
    # kvazaar wires win32 threads only inside cmake if(MSVC)
    $cm = "${s}/CMakeLists.txt"
    $extra = @'
if(WIN32)
  include_directories(src/threadwrapper/include)
  target_sources(kvazaar_objects PRIVATE src/threadwrapper/src/pthread.cpp src/threadwrapper/src/semaphore.cpp src/extras/getopt.c)
  target_compile_definitions(kvazaar_objects PUBLIC -DKVZ_STATIC_LIB)
endif()
'@
    $t = [IO.File]::ReadAllText($cm)
    if (!$t.Contains('target_sources(kvazaar_objects PRIVATE src/threadwrapper/src/pthread.cpp')) {
        [IO.File]::WriteAllText($cm, $t + "`n" + $extra, [Text.UTF8Encoding]::new($false))
    }
    cm_fresh $s "${s}/build-fc" @('-DBUILD_SHARED_LIBS=OFF', '-DBUILD_TESTS=OFF', '-DBUILD_KVAZAAR_BINARY=OFF', '-DKVZ_EXTRA_BIT_DEPTHS=', "-DCMAKE_C_FLAGS=${env:COMMON_CFLAGS} -DWIN32_LEAN_AND_MEAN -D_WIN32_WINNT=0x0601")
    Copy-LibAlias @('kvazaar', 'libkvazaar') 'kvazaar.lib'
    $pc = "${PREFIX}/lib/pkgconfig/kvazaar.pc"
    if (!(Test-Path $pc)) {
        Write-Pc 'kvazaar' 'H.265/HEVC encoder' '2.3.2' '-L${libdir} -lkvazaar' '-I${includedir} -DKVZ_STATIC_LIB'
    }
}

function build_mp3lame {
    enter_src 'mp3lame'; $s = $script:SRC_DIR
    at $s 'build-fc' @("--prefix=${PREFIX}", '--disable-dependency-tracking', '--disable-shared', '--enable-static', '--disable-cpml', '--disable-frontend', '--disable-decoder')
    Copy-LibAlias @('mp3lame', 'libmp3lame') 'mp3lame.lib'
    Write-Pc 'lame' 'LAME MP3 encoder' '3.100' '-L${libdir} -lmp3lame' '-I${includedir}'
}

function build_twolame {
    enter_src 'twolame'; $s = $script:SRC_DIR
    foreach ($d in 'build-scripts', 'm4', 'doc') { New-Item -ItemType Directory -Force "${s}/$d" | Out-Null }
    if (!(Test-Path "${s}/doc/twolame.1")) { Set-Content -NoNewline "${s}/doc/twolame.1" -Value '' }
    $nr = 'AUTOCONF=: AUTOHEADER=: AUTOMAKE=: ACLOCAL=: AUTORECONF=: LIBTOOLIZE=:'
    at $s 'build-fc' @("--prefix=${PREFIX}", '--disable-dependency-tracking', '--with-pic', '--disable-shared', '--enable-static', '--disable-sndfile', '--without-sndfile', '--disable-frontend', '--disable-doc') -Autoreconf -makeCmd "make -j$($script:INNER_JOBS) -C libtwolame $nr" -installCmd "make -C libtwolame install $nr && mkdir -p ${PREFIX}/include && cp -f ../libtwolame/twolame.h ${PREFIX}/include/twolame.h"
    Copy-LibAlias @('twolame', 'libtwolame') 'twolame.lib'
    $twh = "${PREFIX}/include/twolame.h"
    if (Test-Path $twh) { (Get-Content -Raw $twh).Replace('__declspec(dllimport)', '') | Set-Content $twh -NoNewline -Encoding ascii }
    Write-Pc 'twolame' 'TwoLAME MP2 encoder' '0.4.0' '-L${libdir} -ltwolame' '-I${includedir} -DLIBTWOLAME_STATIC'
}

function build_fdk_aac {
    enter_src 'fdk-aac'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DBUILD_SHARED_LIBS=OFF')
    Copy-LibAlias @('fdk-aac', 'libfdk-aac') 'fdk-aac.lib'
    Write-Pc 'fdk-aac' 'Fraunhofer FDK AAC codec' '2.0.3' '-L${libdir} -lfdk-aac' '-I${includedir}/fdk-aac'
}

function build_opencore_amr {
    enter_src 'opencore-amr'; $s = $script:SRC_DIR
    at $s 'build-fc' @("--prefix=${PREFIX}", '--disable-dependency-tracking', '--disable-shared', '--enable-static', '--enable-amrnb-encoder', '--enable-amrnb-decoder', '--disable-examples') -Autoreconf
}

function build_openmpt {
    enter_src 'openmpt'; $s = $script:SRC_DIR
    Get-ChildItem $s -Recurse -Include 'Makefile*', '*.mk' -File | ForEach-Object {
        $t = [IO.File]::ReadAllText($_.FullName)
        if ($t -match '-mthreads|-mno-cygwin|-mwindows') {
            $t2 = $t -replace '-mthreads', '' -replace '-mno-cygwin', '' -replace '-mwindows', ''
            [IO.File]::WriteAllText($_.FullName, $t2, [Text.UTF8Encoding]::new($false))
        }
    }
    $nr = 'AUTOCONF=: AUTOHEADER=: AUTOMAKE=: ACLOCAL=: AUTORECONF=: LIBTOOLIZE=:'
    at $s 'build-fc' @("--prefix=${PREFIX}", '--disable-dependency-tracking', '--disable-shared', '--enable-static', '--disable-openmpt123', '--disable-tests', '--disable-examples', '--with-zlib', '--without-mpg123', '--without-sdl2', '--without-pulseaudio', '--without-sndfile', '--without-portaudio', '--without-flac', '--disable-doxygen') -makeCmd "sed -i 's/-mthreads//g; s/-mwindows//g; s/-municode//g' Makefile && make -j$($script:INNER_JOBS) $nr"
    Copy-LibAlias @('libopenmpt', 'openmpt') 'openmpt.lib'
    $pc = "${PREFIX}/lib/pkgconfig/libopenmpt.pc"
    if (!(Test-Path $pc)) { Write-Pc 'libopenmpt' 'OpenMPT module player' '0.8.11' '-L${libdir} -lopenmpt -lstdc++' '-I${includedir}' }
}
