function build_vulkan-headers {
    enter_src 'vulkan-headers'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DVULKAN_HEADERS_ENABLE_MODULE=NO', '-DVULKAN_HEADERS_ENABLE_TESTS=NO', '-DVULKAN_HEADERS_ENABLE_INSTALL=YES')
}

function build_vulkan {
    # generate a vulkan loader shim exporting vk* symbols that resolves vulkan-1.dll at runtime via InitOnceExecuteOnce
    # no import library dependency on vulkan-1.dll is embedded, so executables run on systems without Vulkan drivers
    $dir = "${SRC}/vulkan-shim-gen"
    New-Item -ItemType Directory -Force $dir | Out-Null
    $probeC = "${dir}/vk_probe.c"
    [IO.File]::WriteAllText($probeC, "#define VK_USE_PLATFORM_WIN32_KHR`n#include <vulkan/vulkan.h>`n", [Text.UTF8Encoding]::new($false))
    $env:INCLUDE = (@("${PREFIX}/include") + ($env:INCLUDE -split ';' | Where-Object { $_ })) -join ';'
    $pre = (& "$LLVM_DIR/bin/clang.exe" -E -P -fms-runtime-lib=static $probeC 2>&1 | Out-String)
    if ($LASTEXITCODE) { die "vulkan header preprocess failed: $pre" }
    $protos = [regex]::Matches($pre, '(?m)^\s*([\w]+)\s+__stdcall\s+(vk\w+)\s*\(([^;]*?)\)\s*;')
    $cmds = @(); $seen = @{}
    foreach ($m in $protos) {
        $n = $m.Groups[2].Value
        if ($seen.ContainsKey($n)) { continue }
        if (!$pre.Contains("PFN_${n})")) { continue }
        $seen[$n] = $true
        $rawParams = ($m.Groups[3].Value -replace '\s+', ' ').Trim()
        $params = @(if ($rawParams -and $rawParams -ne 'void') { $rawParams -split ',' | ForEach-Object Trim })
        $args = @($params | ForEach-Object { ($_ -replace '\[.*$', '') -replace '.*[\s\*]', '' })
        $decl = if ($params.Count) { $params -join ', ' } else { 'void' }
        $cmds += ,@($n, $m.Groups[1].Value, $decl, ($args -join ', '))
    }
    $sb = [Text.StringBuilder]::new()
    [void]$sb.AppendLine('#define VK_USE_PLATFORM_WIN32_KHR')
    [void]$sb.AppendLine('#include <vulkan/vulkan.h>')
    [void]$sb.AppendLine('#include <windows.h>')
    foreach ($c in $cmds) { [void]$sb.AppendLine("static PFN_$($c[0]) ptr_$($c[0]) = NULL;") }
    [void]$sb.AppendLine(@'
static HMODULE fc_vk_module = NULL;
static INIT_ONCE fc_vk_once = INIT_ONCE_STATIC_INIT;
static BOOL CALLBACK fc_vk_load_once(PINIT_ONCE once, PVOID param, PVOID *context) {
    (void)once; (void)param; (void)context;
    fc_vk_module = LoadLibraryExA("vulkan-1.dll", NULL, LOAD_LIBRARY_SEARCH_DEFAULT_DIRS);
    if (!fc_vk_module) return FALSE;
'@)
    foreach ($c in $cmds) {
        $n = $c[0]
        [void]$sb.AppendLine("    ptr_${n} = (PFN_${n})GetProcAddress(fc_vk_module, `"${n}`");")
    }
    [void]$sb.AppendLine(@'
    return TRUE;
}
static int fc_vk_ready(void) {
    if (!fc_vk_module) InitOnceExecuteOnce(&fc_vk_once, fc_vk_load_once, NULL, NULL);
    return fc_vk_module != NULL;
}
'@)
    foreach ($c in $cmds) {
        $n, $ret = $c[0], $c[1]
        $decl = if ($c[2]) { $c[2] } else { 'void' }
        [void]$sb.AppendLine("VKAPI_ATTR ${ret} VKAPI_CALL ${n}(${decl}) {")
        [void]$sb.AppendLine("    if (fc_vk_ready() && ptr_${n}) {")
        if ($ret -eq 'void') {
            [void]$sb.AppendLine("        ptr_${n}($($c[3]));")
        } else {
            [void]$sb.AppendLine("        return ptr_${n}($($c[3]));")
        }
        [void]$sb.AppendLine('    }')
        if ($ret -eq 'VkResult') {
            [void]$sb.AppendLine('    return VK_ERROR_INITIALIZATION_FAILED;')
        } elseif ($ret -ne 'void') {
            [void]$sb.AppendLine("    return (${ret})0;")
        }
        [void]$sb.AppendLine('}')
    }
    $cFile = "${dir}/vk_shim.c"
    [IO.File]::WriteAllText($cFile, $sb.ToString(), [Text.UTF8Encoding]::new($false))

    & "$LLVM_DIR/bin/clang.exe" -O3 -flto=full -fms-runtime-lib=static -I"${PREFIX}/include" -c $cFile -o "${dir}/vk_shim.obj"
    if ($LASTEXITCODE) { die 'vulkan shim compile failed' }
    & "$LLVM_DIR/bin/llvm-lib.exe" "/out:${PREFIX}/lib/vulkan.lib" "${dir}/vk_shim.obj"
    if ($LASTEXITCODE) { die 'vulkan shim llvm-lib failed' }
    Copy-Item "${PREFIX}/lib/vulkan.lib" "${PREFIX}/lib/vulkan-1.lib" -Force
    Write-Pc 'vulkan' 'Vulkan loader (runtime-loaded shim)' '1.4.368' '-L${libdir} -lvulkan' '-I${includedir}'
    Finish-Stage
}

function build_spirv-headers {
    enter_src 'spirv-headers'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DSPIRV_HEADERS_ENABLE_TESTS=OFF', '-DSPIRV_HEADERS_ENABLE_INSTALL=ON')
}

function build_spirv_cross {
    enter_src 'spirv-cross'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DSPIRV_CROSS_SHARED=OFF', '-DSPIRV_CROSS_STATIC=ON', '-DSPIRV_CROSS_CLI=OFF', '-DSPIRV_CROSS_ENABLE_TESTS=OFF', '-DSPIRV_CROSS_FORCE_PIC=ON', '-DSPIRV_CROSS_ENABLE_CPP=OFF')
    $cm = Get-Content -Raw "${s}/CMakeLists.txt"
    $maj = [regex]::Match($cm, 'set\(spirv-cross-abi-major\s+(\d+)\)').Groups[1].Value
    $min = [regex]::Match($cm, 'set\(spirv-cross-abi-minor\s+(\d+)\)').Groups[1].Value
    $pch = [regex]::Match($cm, 'set\(spirv-cross-abi-patch\s+(\d+)\)').Groups[1].Value
    foreach ($n in 'spirv-cross-c', 'spirv-cross-core', 'spirv-cross-glsl', 'spirv-cross-hlsl', 'spirv-cross-reflect', 'spirv-cross-msl', 'spirv-cross-util') {
        $f = Get-ChildItem "${PREFIX}/lib" -File | Where-Object { $_.BaseName -eq $n -or $_.Name -eq "lib${n}.a" } | Select-Object -First 1
        if ($f) { Set-LibCopy $f.FullName "${n}.lib" }
    }
    Write-Pc 'spirv-cross-c-shared' 'C API for SPIRV-Cross' "$maj.$min.$pch" '-L${libdir} -lspirv-cross-c -lspirv-cross-glsl -lspirv-cross-hlsl -lspirv-cross-reflect -lspirv-cross-msl -lspirv-cross-util -lspirv-cross-core -lstdc++' '-I${includedir}/spirv_cross'
}

function build_shaderc {
    enter_src 'shaderc'; $s = $script:SRC_DIR
    Push-Location $s
    try {
        & "${OPT}/python/python.exe" -c "import sys; exec(compile(open(r'utils/git-sync-deps', 'rb').read(), 'utils/git-sync-deps', 'exec'), {'__name__': '__main__', '__file__': r'utils/git-sync-deps', 'exit': sys.exit})"
        if ($LASTEXITCODE) { die 'shaderc git-sync-deps failed' }
    } finally { Pop-Location }
    $b = "${s}/build-fc"
    cm_fresh $s $b @('-DSHADERC_SKIP_TESTS=ON', '-DSHADERC_SKIP_EXAMPLES=ON', '-DSHADERC_SKIP_COPYRIGHT_CHECK=ON', '-DENABLE_EXCEPTIONS=ON', '-DENABLE_GLSLANG_BINARIES=OFF', '-DSPIRV_SKIP_EXECUTABLES=ON', '-DSPIRV_TOOLS_BUILD_STATIC=ON', '-DBUILD_SHARED_LIBS=OFF') @('install')
    if (!(Get-ChildItem $b -Recurse -Filter 'glslc.exe' -File -ErrorAction Ignore)) {
        & "${OPT}/cmake/bin/cmake.exe" --build $b --target glslc --parallel $script:INNER_JOBS
        if ($LASTEXITCODE) { die 'shaderc glslc build failed' }
    }
    New-Item -ItemType Directory -Force "${OPT}/tools-bin" | Out-Null
    $g = Get-ChildItem $b -Recurse -Filter 'glslc.exe' -File | Select-Object -First 1
    Copy-Item $g.FullName "${OPT}/tools-bin/glslc.exe" -Force

    $util = Get-ChildItem $b -Recurse -File -Include '*shaderc_util*.lib', '*shaderc_util*.a' -ErrorAction Ignore | Sort-Object Length -Descending | Select-Object -First 1
    if ($util) { Set-LibCopy $util.FullName 'shaderc_util.lib' }
    Sync-LibNames
    # collect static archives into self-contained shaderc .pc
    $archives = Get-ChildItem "${PREFIX}/lib" -File | Where-Object { $_.Extension -in '.lib', '.a' -and $_.BaseName -notmatch '^libshaderc_combined$' } | Where-Object { $_.BaseName -match 'shaderc|glslang|SPIRV|OGLCompiler|OSDependent|GenericCodeGen|MachineIndependent|SPVRemapper' }
    $names = @()
    foreach ($a in $archives) {
        $short = ($a.BaseName -replace '^lib', '')
        $dst = "${PREFIX}/lib/${short}.lib"
        if (!(Test-Path $dst)) { Copy-Item $a.FullName $dst -Force }
        if ($names -notcontains "-l$short") { $names += "-l$short" }
    }
    $libsLine = ($names -join ' ') + ' -lstdc++'
    Write-Pc 'shaderc_combined' 'shaderc combined' '2025.1' "-L`${libdir} ${libsLine}" '-I${includedir}'
    Write-Pc 'shaderc' 'shaderc' '2025.1' "-L`${libdir} ${libsLine}" '-I${includedir}'
}

function build_libplacebo {
    enter_src 'libplacebo'; $s = $script:SRC_DIR
    ms $s "${s}/build-fc" @(
        '-Dvulkan=enabled', '-Dvk-proc-addr=enabled', "-Dvulkan-registry=${PREFIX}/share/vulkan/registry/vk.xml",
        '-Dshaderc=enabled', '-Dglslang=disabled', '-Dlcms=enabled', '-Dxxhash=enabled',
        '-Ddemos=false', '-Dtests=false', '-Dfuzz=false', '-Dd3d11=enabled', '-Dopengl=disabled', '-Ddovi=disabled'
    )
    Copy-LibAlias @('placebo', 'libplacebo') 'placebo.lib'
}

function build_sdl2 {
    enter_src 'sdl2'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DSDL_SHARED=OFF', '-DSDL_STATIC=ON', '-DSDL_STATIC_PIC=ON', '-DSDL_TEST=OFF', '-DSDL_CCACHE=OFF', '-DSDL_LIBSAMPLERATE=ON', '-DSDL_LIBSAMPLERATE_SHARED=OFF')
    Copy-LibAlias @('SDL2-static', 'libSDL2', 'SDL2') 'SDL2.lib'
    $pc = "${PREFIX}/lib/pkgconfig/sdl2.pc"
    if (Test-Path $pc) {
        $txt = (Get-Content -Raw $pc) -replace '-Wl,--no-undefined[^ ]*', '' -replace ' -mwindows', '' -replace ' -lSDL2main', '' -replace ' -Dmain=SDL_main', ''
        if ($txt -notmatch 'samplerate') { $txt = $txt.TrimEnd() + "`nRequires: samplerate`n" }
        Set-Content $pc $txt -NoNewline -Encoding ascii
    } else {
        Write-Pc 'sdl2' 'Simple DirectMedia Layer' '2.30.0' '-L${libdir} -lSDL2' '-I${includedir}/SDL2' 'samplerate'
    }
}

function build_openal {
    enter_src 'openal'; $s = $script:SRC_DIR
    # llvm slim archive lacks clang-scan-deps; also fix NOINLINE placement
    $alh = "${s}/common/alstring.h"
    if (Test-Path $alh) {
        $t = [IO.File]::ReadAllText($alh).Replace('NOINLINE [[nodiscard]]', '[[nodiscard]] __attribute__((noinline))')
        [IO.File]::WriteAllText($alh, $t, [Text.UTF8Encoding]::new($false))
    }
    $numH = "${s}/common/numeric.hpp"
    if (Test-Path $numH) {
        $t = [IO.File]::ReadAllText($numH).Replace('unsigned{std::bit_width(max_exponent)}', 'static_cast<unsigned>(std::bit_width(max_exponent))')
        [IO.File]::WriteAllText($numH, $t, [Text.UTF8Encoding]::new($false))
    }
    cm_fresh $s "${s}/build-fc" @('-DALSOFT_ENABLE_MODULES=OFF', '-DALSOFT_ENABLE_SSE=ON', '-DCMAKE_CXX_SCAN_FOR_MODULES=OFF', '-DLIBTYPE=STATIC', '-DALSOFT_UTILS=OFF', '-DALSOFT_EXAMPLES=OFF')
    Copy-LibAlias @('OpenAL32', 'openal', 'libopenal') 'openal.lib'
    Write-Pc 'openal' 'OpenAL Soft' '1.23.1' '-L${libdir} -lopenal -lole32 -luuid -lshell32 -luser32 -lavrt -lwinmm -lstdc++' '-I${includedir} -DAL_LIBTYPE_STATIC'
}

function build_openapv {
    enter_src 'openapv'; $s = $script:SRC_DIR
    $u = Get-ChildItem $s -Recurse -Filter 'oapv_util.c' | Select-Object -First 1
    if ($u) {
        $t = [IO.File]::ReadAllText($u.FullName)
        $t = $t.Replace('#if(defined(_WIN64) || defined(_WIN32)) && !defined(__GNUC__)', '#if defined(_WIN32)').Replace('#include <intrin.h >', "#include <intrin.h>`n#include <immintrin.h>").Replace('__xgetbv(', '_xgetbv(')
        [IO.File]::WriteAllText($u.FullName, $t, [Text.UTF8Encoding]::new($false))
    }
    cm_fresh $s "${s}/build-fc" @('-DOAPV_BUILD_SHARED_LIB=OFF', '-DOAPV_BUILD_APPS=OFF', '-DENABLE_TESTS=OFF', "-DCMAKE_C_FLAGS=${env:COMMON_CFLAGS} -D_USE_MATH_DEFINES -msse4.1 -mavx2")
    Remove-Item -Recurse -Force -ErrorAction Ignore "${PREFIX}/lib/oapv", "${PREFIX}/share"
    Remove-Item -Force -ErrorAction Ignore "${PREFIX}/include/oapv/oapv_exports.h"
    if (!(Test-Path "${PREFIX}/lib/pkgconfig/oapv.pc")) {
        $l = Get-ChildItem "${PREFIX}/lib" -File -ErrorAction Ignore | Where-Object { $_.Extension -in '.lib', '.a' -and $_.Name -match 'oapv' } | Select-Object -First 1
        $n = 'oapv'
        if ($l) { $n = $l.BaseName -replace '^lib', ''; Set-LibCopy $l.FullName "${n}.lib" }
        Write-Pc 'oapv' 'APV codec' '0.2.0.0' "-L`${libdir} -l${n} -lstdc++" '-I${includedir}/oapv'
    }
}

function build_onevpl {
    enter_src 'onevpl'; $s = $script:SRC_DIR
    $mfxH = "${s}/libvpl/src/windows/mfx_dispatcher_defs.h"
    if (has '#if _MSC_VER < 1400' $mfxH) { sedx '^#if _MSC_VER < 1400$' '#if defined(_MSC_VER) && _MSC_VER < 1400' @($mfxH) }
    cm_fresh $s "${s}/build-fc" @('-DBUILD_DISPATCHER=ON', '-DBUILD_DEV=ON', '-DBUILD_PREVIEW=OFF', '-DBUILD_TOOLS=OFF', '-DBUILD_TOOLS_ONEVPL_EXPERIMENTAL=OFF', '-DINSTALL_EXAMPLE_CODE=OFF', '-DBUILD_SHARED_LIBS=OFF', '-DBUILD_TESTS=OFF')
    Remove-Item -Recurse -Force -ErrorAction Ignore "${PREFIX}/etc", "${PREFIX}/share"
    Copy-LibAlias @('libvpl', 'vpl') 'vpl.lib'
    $pc = "${PREFIX}/lib/pkgconfig/vpl.pc"
    Write-Pc 'vpl' 'Intel Video Processing Library dispatcher' '2.17' '-L${libdir} -lvpl -ladvapi32 -lole32 -lstdc++' '-I${includedir} -I${includedir}/vpl'
}

function build_nvheaders {
    enter_src 'nvheaders'; $s = $script:SRC_DIR
    New-Item -ItemType Directory -Force "${PREFIX}/include/ffnvcodec", "${PREFIX}/lib/pkgconfig" | Out-Null
    Copy-Item "${s}/include/ffnvcodec/*.h" "${PREFIX}/include/ffnvcodec/" -Force
    $in = Get-Content -Raw "${s}/ffnvcodec.pc.in"
    $in = $in -replace '@@PREFIX@@', $PREFIX
    Set-Content "${PREFIX}/lib/pkgconfig/ffnvcodec.pc" $in -NoNewline -Encoding ascii
}

function build_amf {
    enter_src 'amf'; $s = $script:SRC_DIR
    Remove-Item -Recurse -Force -ErrorAction Ignore "${PREFIX}/include/AMF"
    New-Item -ItemType Directory -Force "${PREFIX}/include/AMF" | Out-Null
    Copy-Item "${s}/amf/public/include/*" "${PREFIX}/include/AMF/" -Recurse -Force
}

function build_avisynth {
    enter_src 'avisynth'; $s = $script:SRC_DIR
    git -C $s -c user.name=ffmpeg-clangbuilds -c user.email=ffmpeg-clangbuilds@localhost tag -f -a ffbuild -m FFbuild
    cm -S $s -B "${s}/build-fc" @('-DHEADERS_ONLY=ON')
    & "${OPT}/cmake/bin/cmake.exe" --build "${s}/build-fc" --target VersionGen --parallel $script:INNER_JOBS
    if ($LASTEXITCODE) { die 'AviSynth VersionGen failed' }
    & "${OPT}/cmake/bin/cmake.exe" --install "${s}/build-fc"
    if ($LASTEXITCODE) { die 'AviSynth headers install failed' }
}

function build_vapoursynth {
    enter_src 'vapoursynth'; $s = $script:SRC_DIR
    New-Item -ItemType Directory -Force "${PREFIX}/include/vapoursynth", "${PREFIX}/lib/pkgconfig" | Out-Null
    Copy-Item "${s}/include/*.h" "${PREFIX}/include/vapoursynth/" -Force
    $vf = Get-Content "${s}/VAPOURSYNTH_VERSION" -TotalCount 2 | Select-Object -First 1
    $ver = ($vf -split '\s+')[2]
    if (!$ver) { $ver = 'R82' }
    $pc = @(
        "prefix=$PREFIX",
        'includedir=${prefix}/include/vapoursynth',
        '',
        'Name: vapoursynth',
        'Description: A frameserver for the 21st century',
        "Version: $ver",
        'Cflags: -I${includedir}'
    ) -join "`n"
    Set-Content "${PREFIX}/lib/pkgconfig/vapoursynth.pc" ($pc + "`n") -NoNewline -Encoding ascii
}

function build_libudfread {
    enter_src 'libudfread'; $s = $script:SRC_DIR
    sedx '-DUDFREAD_API_EXPORT' '-DUDFREAD_API_EXPORT_DISABLED' @("${s}/src/meson.build")
    ms $s "${s}/build-fc" @('-Denable_examples=false')
    Copy-Item "${PREFIX}/lib/pkgconfig/libudfread.pc" "${PREFIX}/lib/pkgconfig/udfread.pc" -Force
}

function build_dvd_css {
    enter_src 'dvd-css'; $s = $script:SRC_DIR
    sedx 'SUPPORT_ATTRIBUTE_VISIBILITY_DEFAULT' 'SUPPORT_ATTRIBUTE_VISIBILITY_DEFAULT_DISABLED' @("${s}/meson.build")
    sedx '-DLIBDVDCSS_EXPORTS' '-DLIBDVDCSS_EXPORTS_DISABLED' @("${s}/src/meson.build")
    ms $s "${s}/build-fc" @('-Denable_docs=false', '-Denable_examples=false', "-Dc_args=${env:COMMON_CFLAGS} -DPATH_MAX=4096 -Dprint_error=dvdcss_print_error -Dprint_debug=dvdcss_print_debug")
    $cpc = "${PREFIX}/lib/pkgconfig/libdvdcss.pc"
    if (Test-Path $cpc) {
        $ct = [IO.File]::ReadAllText($cpc) -replace '-ldvdcss', '-ldvdcss -lshell32 -ladvapi32'
        [IO.File]::WriteAllText($cpc, $ct, [Text.UTF8Encoding]::new($false))
    }
}

function build_dvd_read {
    enter_src 'dvd-read'; $s = $script:SRC_DIR
    sedx '-DDVDREAD_API_EXPORT' '-DDVDREAD_API_EXPORT_DISABLED' @("${s}/src/meson.build")
    $fw = "${s}/src/file/file_win32.c"
    if (Test-Path $fw) { (Get-Content -Raw $fw) -replace 'static_assert\(sizeof\(off_t\)[^\r\n]+', '/* off_t size assert disabled on UCRT */' | Set-Content $fw -NoNewline -Encoding utf8 }
    ms $s "${s}/build-fc" @('-Denable_docs=false', '-Dlibdvdcss=enabled', "-Dc_args=${env:COMMON_CFLAGS} -DPATH_MAX=4096 -Dfile_open_default=libdvdread_file_open_default -Ddir_open_default=libdvdread_dir_open_default")
}

function build_dvd_nav {
    enter_src 'dvd-nav'; $s = $script:SRC_DIR
    $topMb = "${s}/meson.build"
    $srcMb = "${s}/src/meson.build"
    if (Test-Path $topMb) { if (has 'SUPPORT_ATTRIBUTE_VISIBILITY_DEFAULT' $topMb) { sedx 'SUPPORT_ATTRIBUTE_VISIBILITY_DEFAULT' 'SUPPORT_ATTRIBUTE_VISIBILITY_DEFAULT_DISABLED' @($topMb) } }
    if (Test-Path $srcMb) {
        if (has '-DLIBDVDCSS_EXPORTS' $srcMb) { sedx '-DLIBDVDCSS_EXPORTS' '-DLIBDVDCSS_EXPORTS_DISABLED' @($srcMb) }
        if (has '-DDVDNAV_API_EXPORT' $srcMb) { sedx '-DDVDNAV_API_EXPORT' '-DDVDNAV_API_EXPORT_DISABLED' @($srcMb) }
        $st = [IO.File]::ReadAllText($srcMb) -replace 'DVDNAV_API_EXPORT', 'DVDNAV_API_EXPORT_DISABLED'
        [IO.File]::WriteAllText($srcMb, $st, [Text.UTF8Encoding]::new($false))
    }
    $lines = Get-Content $topMb | Where-Object { $_ -notmatch "'-mno-ms-bitfields'" }
    Set-Content $topMb $lines -Encoding utf8
    $inc = "${s}/fc-posix-inc"
    New-Item -ItemType Directory -Force "${inc}/sys" | Out-Null
    Set-Content "${inc}/sys/time.h" '#pragma once
#ifndef _WINSOCK2API_
#include <winsock2.h>
#endif
' -Encoding ascii
    Set-Content "${inc}/unistd.h" '#pragma once
#include <io.h>
#include <BaseTsd.h>
#ifndef _SSIZE_T_DEFINED
#define _SSIZE_T_DEFINED
typedef SSIZE_T ssize_t;
#endif
#ifndef close
#define close _close
#endif
#ifndef read
#define read _read
#endif
#ifndef lseek
#define lseek _lseeki64
#endif
' -Encoding ascii
    $dih = "${s}/src/dvdnav_internal.h"
    if (Test-Path $dih) {
        $t = [IO.File]::ReadAllText($dih)
        $t = [regex]::Replace($t, '#define printerrf\(str\)\s*\\\r?\n\s*do \{ if \(this\) snprintf\(this->err_str, MAX_ERR_LEN, str\); \} while \(0\)', '#define printerrf(...) do { if (this) snprintf(this->err_str, MAX_ERR_LEN, __VA_ARGS__); } while (0)')
        [IO.File]::WriteAllText($dih, $t, [Text.UTF8Encoding]::new($false))
    }
    $rcf = "${s}/src/read_cache.c"
    if (Test-Path $rcf) {
        $t = [IO.File]::ReadAllText($rcf) -replace '#\s*define dprintf\(fmt, str\)', '#define dprintf(...)'
        [IO.File]::WriteAllText($rcf, $t, [Text.UTF8Encoding]::new($false))
    }
    ms $s "${s}/build-fc" @('-Denable_docs=false', '-Denable_examples=false', "-Dc_args=${env:COMMON_CFLAGS} -I${inc}")
}

function build_libbluray {
    enter_src 'libbluray'; $s = $script:SRC_DIR
    sedx '-DBLURAY_API_EXPORT' '-DBLURAY_API_EXPORT_DISABLED' @("${s}/src/meson.build")
    $mb = "${s}/meson.build"
    $lines = Get-Content $mb | Where-Object { $_ -notmatch "'ssp'" }
    Set-Content $mb $lines -Encoding utf8
    ms $s "${s}/build-fc" @(
        '-Denable_docs=false', '-Denable_tools=false', '-Denable_devtools=false', '-Denable_examples=false',
        '-Dbdj_jar=disabled', '-Dfontconfig=enabled', '-Dfreetype=enabled', '-Dlibxml2=enabled',
        "-Dc_args=${env:COMMON_CFLAGS} -Ddec_init=libbr_dec_init"
    )
    $bpc = "${PREFIX}/lib/pkgconfig/libbluray.pc"
    if (Test-Path $bpc) { (Get-Content -Raw $bpc).TrimEnd() + "`nLibs.private: -ladvapi32 -lshell32 -luser32 -lversion -ldbghelp`n" | Set-Content $bpc -NoNewline -Encoding ascii }
}

function build_frei0r {
    enter_src 'frei0r'; $s = $script:SRC_DIR
    Set-Content -NoNewline "${s}/test/CMakeLists.txt" -Value ''
    cm_fresh $s "${s}/build-fc" @('-DWITHOUT_OPENCV=ON', '-DWITHOUT_FACERECOGNITION=ON', '-DWITHOUT_CAIRO=ON', '-DWITHOUT_GAVL=ON')
    $h = Get-ChildItem "${PREFIX}/include" -Recurse -Filter 'frei0r.h' -ErrorAction Ignore | Select-Object -First 1
    if (!$h) { $h = Get-ChildItem $s -Recurse -Filter 'frei0r.h' | Select-Object -First 1 }
    if ($h -and ([IO.Path]::GetFullPath($h.FullName) -ne [IO.Path]::GetFullPath("${PREFIX}/include/frei0r.h"))) { Copy-Item $h.FullName "${PREFIX}/include/frei0r.h" -Force }
    # opt-in task: keep plugin DLLs under plugins/frei0r-1 so package_ffmpeg bundles them when built
    $plug = Get-ChildItem "${s}/build-fc" -Recurse -Directory -Filter 'frei0r-1' -ErrorAction Ignore | Select-Object -First 1
    $dst = "${ROOT}/plugins/frei0r-1"
    New-Item -ItemType Directory -Force $dst | Out-Null
    if ($plug) {
        Get-ChildItem $plug.FullName -Recurse -Filter '*.dll' -File | Copy-Item -Destination $dst -Force
    } else {
        $prefixPlugins = "${PREFIX}/lib/frei0r-1"
        if (Test-Path $prefixPlugins) {
            Get-ChildItem $prefixPlugins -Recurse -Filter '*.dll' -File | Copy-Item -Destination $dst -Force
            Remove-Item -Recurse -Force $prefixPlugins
        }
    }
}

function build_libxvid {
    enter_src 'libxvid'; $s = $script:SRC_DIR
    $gen = "${s}/build/generic"
    $cfg = "${gen}/configure"
    $t = [IO.File]::ReadAllText($cfg)
    $t = [regex]::Replace($t, 'GCC_MAJOR=.*', 'GCC_MAJOR=10') -replace 'GCC_MINOR=.*', 'GCC_MINOR=0'
    $t = [regex]::Replace($t, 'LDFLAGS="?\$LDFLAGS -Wl,[^"\r\n]*"?', ':')
    [IO.File]::WriteAllText($cfg, $t, [Text.UTF8Encoding]::new($false))
    $misc = Get-ChildItem (Join-Path $MSYS 'usr/share') -Recurse -Filter 'config.sub' -File -ErrorAction SilentlyContinue | Where-Object { $_.FullName -match 'autoconf|automake' } | Select-Object -First 1 -ExpandProperty DirectoryName
    if ($misc -and (Test-Path "$misc/config.sub")) {
        Get-ChildItem $s -Recurse -Filter 'config.sub' -File -ErrorAction SilentlyContinue | ForEach-Object { Copy-Item "$misc/config.sub" $_.FullName -Force }
        Get-ChildItem $s -Recurse -Filter 'config.guess' -File -ErrorAction SilentlyContinue | ForEach-Object { Copy-Item "$misc/config.guess" $_.FullName -Force }
    }
    $xc = "${s}/src/xvid.c"
    if (Test-Path $xc) {
        $xt = [IO.File]::ReadAllText($xc)
        $xt = $xt -replace '\b_try\b', '__try' -replace '\b_except\b', '__except' -replace '(_+exception_code|_?GetExceptionCode)\(\)', 'GetExceptionCode()'
        [IO.File]::WriteAllText($xc, $xt, [Text.UTF8Encoding]::new($false))
    }
    $body = @"
set -e
$(get_msys_env)
cd $(posix_path $gen)
sh $(posix_path $cfg) --build=x86_64-w64-mingw32 --host=x86_64-w64-mingw32 --prefix='${PREFIX}'
make clean > /dev/null 2>&1 || true
make -j$($script:INNER_JOBS) SHARED_LIB= SPECIFIC_CFLAGS= AFLAGS='-I`$(<D)/ -I../../src/ -f win64 -DNO_PREFIX -DARCH_IS_X86_64 -DARCH_IS_64BIT' CFLAGS='$($env:COMMON_CFLAGS) -DWIN32'
"@
    shrn $body
    Copy-Item "${s}/src/xvid.h" "${PREFIX}/include/xvid.h" -Force
    Set-LibCopy "${gen}/=build/xvidcore.a" 'xvidcore.lib'
}

function build_lv2 {
    enter_src 'lv2'; $s = $script:SRC_DIR
    ms $s "${s}/build-fc" @('-Ddocs=disabled', '-Dtests=disabled', '-Donline_docs=false')
}

function build_serd {
    enter_src 'serd'; $s = $script:SRC_DIR
    ms $s "${s}/build-fc" @('-Ddocs=disabled', '-Dtools=disabled', '-Dtests=disabled')
}

function build_zix {
    enter_src 'zix'; $s = $script:SRC_DIR
    ms $s "${s}/build-fc" @('-Ddocs=disabled', '-Dbenchmarks=disabled', '-Dtests=disabled', '-Dtests_cpp=disabled')
}

function build_sord {
    enter_src 'sord'; $s = $script:SRC_DIR
    ms $s "${s}/build-fc" @('-Ddocs=disabled', '-Dtools=disabled', '-Dtests=disabled')
}

function build_sratom {
    enter_src 'sratom'; $s = $script:SRC_DIR
    ms $s "${s}/build-fc" @('-Ddocs=disabled', '-Dtests=disabled')
}

function build_lilv {
    enter_src 'lilv'; $s = $script:SRC_DIR
    ms $s "${s}/build-fc" @('-Ddocs=disabled', '-Dtools=disabled', '-Dtests=disabled', '-Dbindings_py=disabled')
}
