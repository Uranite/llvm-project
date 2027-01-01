function build_zlib {
    enter_src 'zlib'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DZLIB_BUILD_SHARED=OFF', '-DZLIB_BUILD_STATIC=ON', '-DZLIB_BUILD_TESTING=OFF')
    Copy-LibAlias @('zs', 'libzs', 'zlibstatic', 'libz', 'z', 'zlib') 'z.lib'
    Copy-LibAlias @('zs', 'libzs', 'zlibstatic', 'libz', 'z', 'zlib') 'zlib.lib'
    $ver = ([regex]::Match((Get-Content -Raw "${PREFIX}/include/zlib.h"), '#define ZLIB_VERSION "([^"]+)"')).Groups[1].Value
    Write-Pc 'zlib' 'zlib compression library' $ver '-L${libdir} -lz' '-I${includedir}'
}

function build_iconv {
    enter_src 'iconv'; $s = $script:SRC_DIR
    # libiconv make install-lib builds only libiconv.a and iconv.h
    $mkf = "${s}/lib/Makefile.in"
    $mk = [IO.File]::ReadAllText($mkf).Replace('libiconv.res.lo', '')
    [IO.File]::WriteAllText($mkf, $mk, [Text.UTF8Encoding]::new($false))
    $prefPosix = posix_path $PREFIX
    $nr = 'AUTOCONF=: AUTOHEADER=: AUTOMAKE=: ACLOCAL=: AUTORECONF=: LIBTOOLIZE=:'
    $preIconv = "rm -f '${prefPosix}/include/localcharset.h'"
    $mkLib = "(cd libcharset && sh ./config.status) && cp -f libcharset/include/localcharset.h '${prefPosix}/include/localcharset.h' && sed -i 's/@HAVE_VISIBILITY@/0/g' '${prefPosix}/include/localcharset.h' libcharset/include/localcharset.h && make -j$($script:INNER_JOBS) -C libcharset $nr && make -j$($script:INNER_JOBS) -C lib $nr"
    at $s '' @("--prefix=${PREFIX}", '--disable-nls', '--disable-shared', '--enable-static', '--enable-extra-encodings', '--disable-dependency-tracking') -preCmd $preIconv -makeCmd $mkLib -installCmd "make -C lib install-lib libdir='${PREFIX}/lib' $nr && install -m 644 include/iconv.h ${prefPosix}/include/iconv.h && install -m 644 libcharset/include/localcharset.h ${prefPosix}/include/localcharset.h && install -m 644 libcharset/include/libcharset.h.inst ${prefPosix}/include/libcharset.h"
    Sync-LibNames
    Write-Pc 'iconv' 'character set conversion' '1.19.1' '-L${libdir} -liconv' '-I${includedir}'
    Write-Pc 'libiconv' 'libiconv' '1.19.1' '-L${libdir} -liconv' '-I${includedir}'
}

function build_brotli {
    enter_src 'brotli'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DBUILD_SHARED_LIBS=OFF')
    foreach ($n in 'brotlicommon', 'brotlidec', 'brotlienc') { Copy-LibAlias @($n, "lib$n") "${n}.lib" }
}

function build_zstd {
    enter_src 'zstd'; $s = $script:SRC_DIR
    cm_fresh "${s}/build/cmake" "${s}/build-fc" @('-DZSTD_BUILD_SHARED=OFF', '-DZSTD_BUILD_STATIC=ON', '-DZSTD_BUILD_PROGRAMS=OFF', '-DZSTD_BUILD_TESTS=OFF', '-DZSTD_BUILD_CONTRIB=OFF', '-DZSTD_LEGACY_SUPPORT=OFF')
    Copy-LibAlias @('zstd_static', 'zstd', 'libzstd_static', 'libzstd') 'zstd.lib'
    $ver = ([regex]::Match((Get-Content -Raw "${PREFIX}/include/zstd.h"), '#define ZSTD_VERSION_STRING "([^"]+)"')).Groups[1].Value
    Write-Pc 'libzstd' 'Zstandard compression' $ver '-L${libdir} -lzstd' '-I${includedir}'
}

function build_xxhash {
    enter_src 'xxhash'; $s = $script:SRC_DIR
    cm_fresh "${s}/build/cmake" "${s}/build-fc" @('-DBUILD_SHARED_LIBS=OFF', '-DXXHASH_BUILD_XXHSUM=OFF')
    Copy-LibAlias @('xxhash', 'libxxhash') 'xxhash.lib'
    $xxhHdr = Get-Content -Raw "${PREFIX}/include/xxhash.h"
    $maj = ([regex]::Match($xxhHdr, '#define XXH_VERSION_MAJOR\s+(\d+)')).Groups[1].Value
    $min = ([regex]::Match($xxhHdr, '#define XXH_VERSION_MINOR\s+(\d+)')).Groups[1].Value
    $rel = ([regex]::Match($xxhHdr, '#define XXH_VERSION_RELEASE\s+(\d+)')).Groups[1].Value
    $ver = if ($maj -and $min -and $rel) { "${maj}.${min}.${rel}" } else { '0.8.3' }
    Write-Pc 'libxxhash' 'xxHash fast hash algorithm' $ver '-L${libdir} -lxxhash' '-I${includedir}'
}

function build_xz {
    enter_src 'xz'; $s = $script:SRC_DIR
    Remove-Item -Recurse -Force -ErrorAction Ignore "${s}/tests"
    cm_fresh $s "${s}/build-fc" @('-DBUILD_SHARED_LIBS=OFF', '-DXZ_NLS=OFF', '-DXZ_TOOL_XZ=OFF', '-DXZ_TOOL_XZDEC=OFF', '-DXZ_TOOL_LZMAINFO=OFF', '-DXZ_TOOL_LZMADEC=OFF', '-DXZ_TOOL_SCRIPTS=OFF', '-DXZ_DOC=OFF', '-DXZ_TOOL_SYMLINKS=OFF')
    Copy-LibAlias @('lzma', 'liblzma') 'lzma.lib'
    $ver = '5.8.4'
    if (Test-Path "${PREFIX}/include/lzma/version.h") {
        $m = [regex]::Match((Get-Content -Raw "${PREFIX}/include/lzma/version.h"), '#define LZMA_VERSION_STRING\s+"([^"]+)"')
        if ($m.Success) { $ver = $m.Groups[1].Value }
    }
    Write-Pc 'liblzma' 'liblzma data compression library' $ver '-L${libdir} -llzma' '-I${includedir} -DLZMA_API_STATIC'
    Write-Pc 'lzma' 'liblzma data compression library' $ver '-L${libdir} -llzma' '-I${includedir} -DLZMA_API_STATIC'
    # ffmpeg probes -llzma without pkg-config; default LZMA_API_STATIC in header
    $lzHdr = "${PREFIX}/include/lzma.h"
    if (Test-Path $lzHdr) {
        $t = Get-Content -Raw $lzHdr
        if (!$t.Contains('define LZMA_API_STATIC')) { [IO.File]::WriteAllText($lzHdr, "#ifndef LZMA_API_STATIC`n#define LZMA_API_STATIC`n#endif`n" + $t, [Text.UTF8Encoding]::new($false)) }
    }
}

function build_libpng {
    enter_src 'libpng'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DPNG_SHARED=OFF', '-DPNG_STATIC=ON', '-DPNG_TESTS=OFF')
    Copy-LibAlias @('libpng_static', 'libpng', 'png_static', 'png', 'libpng16_static', 'libpng16') 'png_static.lib'
    $hdr = Get-ChildItem "${PREFIX}/include" -Recurse -Filter 'png.h' | Select-Object -First 1
    $ver = ([regex]::Match((Get-Content -Raw $hdr.FullName), '#define PNG_LIBPNG_VER_STRING "([^"]+)"')).Groups[1].Value
    $incDir = Split-Path $hdr.DirectoryName -Leaf
    $pngInc = if ($incDir -eq 'include') { '-I${includedir}' } else { "-I`${includedir}/${incDir}" }
    if ($incDir -ne 'include') {
        Copy-Item $hdr.FullName "${PREFIX}/include/png.h" -Force
        $pngconf = Get-ChildItem "${PREFIX}/include" -Recurse -Filter 'pngconf.h' | Select-Object -First 1
        if ($pngconf) { Copy-Item $pngconf.FullName "${PREFIX}/include/pngconf.h" -Force }
    }
    # libpng defaults to dllimport without PNG_STATIC
    $pngH = "${PREFIX}/include/png.h"
    $pngConf = "${PREFIX}/include/pngconf.h"
    foreach ($ph in @($pngH, $pngConf)) {
        if (Test-Path $ph) {
            $pt = Get-Content -Raw $ph
            if (!$pt.Contains('define PNG_STATIC')) { [IO.File]::WriteAllText($ph, "#ifndef PNG_STATIC`n#define PNG_STATIC`n#endif`n" + $pt, [Text.UTF8Encoding]::new($false)) }
        }
    }
    Write-Pc 'libpng' 'PNG image format library' $ver '-L${libdir} -lpng_static -lz' $pngInc
    Write-Pc 'libpng16' 'PNG image format library' $ver '-L${libdir} -lpng_static -lz' $pngInc
}

function build_openssl {
    enter_src 'openssl'; $s = $script:SRC_DIR
    $perl = find_perl
    if (!$perl) { throw 'Perl with Locale::Maketext::Simple not found for OpenSSL' }
    Remove-Item Env:PERL5LIB, Env:PERL5OPT -ErrorAction Ignore

    # VC-WIN64A uses MSVC flags (/Fo, /Zs, /EP); override via OpenSSL's OPENSSL_LOCAL_CONFIG_DIR target hook for clang GNU driver
    $tmplPath = "${s}/Configurations/windows-makefile.tmpl"
    $tmpl = [IO.File]::ReadAllText($tmplPath)
    if ($tmpl.Contains('$(CC) /EP -D__ASSEMBLER__')) {
        [IO.File]::WriteAllText($tmplPath, $tmpl.Replace('$(CC) /EP -D__ASSEMBLER__', '$(CC) -E -D__ASSEMBLER__'), [Text.UTF8Encoding]::new($false))
    }
    $cnfDir = "${s}/fc-local-cnf"
    New-Item -ItemType Directory -Force $cnfDir | Out-Null
    @'
my %targets = (
    "CLANG-WIN64A" => {
        inherit_from => [ "VC-WIN64A" ],
        CC           => "clang",
        CXX          => "clang++",
        CPP          => "clang -E",
        AR           => "llvm-lib",
        LD           => "lld-link",
        RC           => "llvm-rc",
        coutflag     => "-o ",
        ldoutflag    => "-o ",
        aroutflag    => "/out:",
        asoutflag    => "-o ",
        rcoutflag    => "/fo",
        ld_resp_delim => " ",
        ar_resp_delim => " ",
        makedep_scheme => undef,
        CFLAGS       => "-O3 -flto=full -fms-runtime-lib=static -fms-compatibility-version=19 -Wno-everything",
        cflags       => "-flto=full -fms-runtime-lib=static",
        lib_cflags   => "-flto=full -fms-runtime-lib=static",
        bin_cflags   => "-flto=full -fms-runtime-lib=static",
        shared_cflags => "-flto=full -fms-runtime-lib=static",
        ARFLAGS      => "/nologo",
        LDFLAGS      => "-fuse-ld=lld -flto=full -fms-runtime-lib=static",
        lddefflag    => "",
        ldresflag    => " ",
        ld_implib_flag => "",
        bin_lflags   => "-Wl,/subsystem:console,/opt:ref",
        ex_libs      => "ws2_32.lib gdi32.lib advapi32.lib crypt32.lib user32.lib",
        perl_platform => "Windows::MSVC",
        build_scheme => add("VC-common", { separator => undef }),
    },
);
'@ | Set-Content "${cnfDir}/fc-clang-win64.conf" -Encoding ascii

    $nmake = "${MSVC_DIR}/bin/Hostx64/x64/nmake.exe".Replace('/', '\')
    $oldCnf = $env:OPENSSL_LOCAL_CONFIG_DIR
    Push-Location $s
    try {
        $env:OPENSSL_LOCAL_CONFIG_DIR = $cnfDir
        & $perl Configure CLANG-WIN64A AR=llvm-lib threads no-shared no-tests no-apps no-legacy no-ssl3 no-makedepend enable-camellia enable-ec enable-srp zlib "--with-zlib-include=${PREFIX}/include" "--with-zlib-lib=${PREFIX}/lib/z.lib" "--prefix=${PREFIX}" --libdir=lib
        if ($LASTEXITCODE) { die 'OpenSSL Configure failed' }
        & $nmake build_libs
        if ($LASTEXITCODE) { die 'OpenSSL nmake build_libs failed' }
        New-Item -ItemType Directory -Force "${PREFIX}/include/openssl" | Out-Null
        Copy-Item "${s}/include/openssl/*.h" "${PREFIX}/include/openssl/" -Force -ErrorAction Ignore
        Get-ChildItem "${PREFIX}/include/openssl" -Filter '*.h.in' -ErrorAction Ignore | Remove-Item -Force -ErrorAction Ignore
        Copy-Item libssl.lib, libcrypto.lib "${PREFIX}/lib/" -Force
        Copy-Item libssl.lib "${PREFIX}/lib/ssl.lib" -Force
        Copy-Item libcrypto.lib "${PREFIX}/lib/crypto.lib" -Force
        Write-Pc 'libssl' 'OpenSSL Secure Sockets Layer' '4.1.1' '-L${libdir} -lssl -lcrypto -lcrypt32 -lws2_32 -ladvapi32 -luser32 -lz' '-I${includedir}'
        Write-Pc 'libcrypto' 'OpenSSL libcrypto' '4.1.1' '-L${libdir} -lcrypto -lcrypt32 -lws2_32 -ladvapi32 -luser32 -lz' '-I${includedir}'
        Write-Pc 'openssl' 'OpenSSL' '4.1.1' '-L${libdir} -lssl -lcrypto -lcrypt32 -lws2_32 -ladvapi32 -luser32 -lz' '-I${includedir}'
    } finally {
        Pop-Location
        $env:OPENSSL_LOCAL_CONFIG_DIR = $oldCnf
    }
}

function build_ogg {
    enter_src 'ogg'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DBUILD_SHARED_LIBS=OFF', '-DINSTALL_DOCS=OFF', '-DBUILD_TESTING=OFF')
    Copy-LibAlias @('ogg', 'libogg') 'ogg.lib'
    Write-Pc 'ogg' 'ogg bitstream library' '1.3.5' '-L${libdir} -logg' '-I${includedir}'
}

function build_opus {
    enter_src 'opus'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY', '-DOPUS_BUILD_TESTING=OFF', '-DOPUS_BUILD_SHARED_LIBRARY=OFF', '-DOPUS_BUILD_PROGRAMS=OFF', '-DOPUS_ENABLE_FLOAT_API=ON', '-DOPUS_X86_PRESUME_SSE4_1=OFF', '-DOPUS_X86_PRESUME_AVX2=OFF')
    Copy-LibAlias @('opus', 'libopus') 'opus.lib'
    Write-Pc 'opus' 'Opus audio codec' '1.5.2' '-L${libdir} -lopus' '-I${includedir}/opus'
}

function build_vorbis {
    enter_src 'vorbis'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DBUILD_SHARED_LIBS=OFF', '-DBUILD_TESTING=OFF', '-DINSTALL_DOCS=OFF')
    Copy-LibAlias @('vorbis', 'libvorbis') 'vorbis.lib'
    Copy-LibAlias @('vorbisenc', 'libvorbisenc') 'vorbisenc.lib'
    Copy-LibAlias @('vorbisfile', 'libvorbisfile') 'vorbisfile.lib'
    Write-Pc 'vorbis' 'vorbis codec library' '1.3.7' '-L${libdir} -lvorbis -logg' '-I${includedir}' 'ogg'
    Write-Pc 'vorbisenc' 'vorbis encoding library' '1.3.7' '-L${libdir} -lvorbisenc -lvorbis -logg' '-I${includedir}' 'vorbis'
    Write-Pc 'vorbisfile' 'vorbis file decoding library' '1.3.7' '-L${libdir} -lvorbisfile -lvorbis -logg' '-I${includedir}' 'vorbis'
}

function build_theora {
    enter_src 'theora'; $s = $script:SRC_DIR
    at $s 'build-fc' @("--prefix=${PREFIX}", '--disable-dependency-tracking', '--disable-shared', '--enable-static', '--disable-examples', '--disable-oggtest', '--disable-vorbistest', '--disable-spec', '--disable-doc', '--disable-asm') -Autoreconf
    Copy-LibAlias @('theora', 'libtheora') 'theora.lib'
    Copy-LibAlias @('theoradec', 'libtheoradec') 'theoradec.lib'
    Copy-LibAlias @('theoraenc', 'libtheoraenc') 'theoraenc.lib'
    Write-Pc 'theora' 'Theora video codec' '1.1.1' '-L${libdir} -ltheora -ltheoradec -logg' '-I${includedir}'
    Write-Pc 'theoradec' 'Theora decoding library' '1.1.1' '-L${libdir} -ltheoradec -logg' '-I${includedir}'
    Write-Pc 'theoraenc' 'Theora encoding library' '1.1.1' '-L${libdir} -ltheoraenc -ltheoradec -logg' '-I${includedir}'
}

function build_fribidi {
    enter_src 'fribidi'; $s = $script:SRC_DIR
    ms $s "${s}/build-fc" @('-Dbin=false', '-Ddocs=false', '-Dtests=false')
    $pc = "${PREFIX}/lib/pkgconfig/fribidi.pc"
    $txt = (Get-Content -Raw $pc) -replace 'Cflags:\s*', 'Cflags: -DFRIBIDI_LIB_STATIC '
    Set-Content $pc $txt -NoNewline -Encoding ascii
}

function build_unibreak {
    enter_src 'unibreak'; $s = $script:SRC_DIR
    at $s 'build-fc' @("--prefix=${PREFIX}", '--disable-dependency-tracking', '--disable-shared', '--enable-static') -Autoreconf
}

function build_libxml2 {
    enter_src 'libxml2'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DLIBXML2_WITH_PYTHON=OFF', '-DLIBXML2_WITH_TESTS=OFF', '-DLIBXML2_WITH_PROGRAMS=OFF', '-DLIBXML2_WITH_ICONV=ON', '-DLIBXML2_WITH_LZMA=ON', '-DLIBXML2_WITH_ZLIB=ON', '-DLIBXML2_WITH_HTTP=OFF', '-DLIBXML2_WITH_MODULES=OFF', '-DLIBXML2_WITH_DEBUG=OFF', '-DLIBXML2_WITH_ICU=OFF', "-DIconv_INCLUDE_DIR=${PREFIX}/include", "-DIconv_LIBRARY=${PREFIX}/lib/iconv.lib")
    Copy-LibAlias @('libxml2', 'xml2') 'xml2.lib'
    $hdr = "${PREFIX}/include/libxml2/libxml/xmlversion.h"
    if (!(Test-Path $hdr)) { $hdr = (Get-ChildItem "${PREFIX}/include" -Recurse -Filter 'xmlversion.h' | Select-Object -First 1).FullName }
    $ver = ([regex]::Match((Get-Content -Raw $hdr), '#define LIBXML_DOTTED_VERSION "([^"]+)"')).Groups[1].Value
    Write-Pc 'libxml-2.0' 'libxml2 XML parser library' $ver '-L${libdir} -lxml2 -lz -llzma -liconv -lbcrypt -lws2_32' '-I${includedir}/libxml2 -DLIBXML_STATIC'
}

function build_freetype1 {
    enter_src 'freetype1'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DFT_DISABLE_HARFBUZZ=ON', '-DFT_DISABLE_BZIP2=ON')
    Copy-LibAlias @('freetype', 'freetype.lib') 'freetype.lib'
}

function build_harfbuzz {
    enter_src 'harfbuzz'; $s = $script:SRC_DIR
    ms $s "${s}/build-fc" @('-Dfreetype=enabled', '-Dglib=disabled', '-Dgobject=disabled', '-Dcairo=disabled', '-Dchafa=disabled', '-Dtests=disabled', '-Dintrospection=disabled', '-Ddocs=disabled', '-Ddoc_tests=false', '-Dutilities=disabled', '-Dgdi=enabled')
}

function build_fontconfig {
    enter_src 'fontconfig'; $s = $script:SRC_DIR
    ms $s "${s}/build-fc" @('-Ddoc=disabled', '-Diconv=enabled', '-Dxml-backend=libxml2', '-Dtools=disabled', '-Dcache-build=disabled', '-Dtests=disabled')
}

function build_freetype {
    enter_src 'freetype'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DFT_DISABLE_HARFBUZZ=OFF', '-DFT_REQUIRE_HARFBUZZ=ON', '-DFT_DISABLE_BZIP2=ON')
    Copy-LibAlias @('freetype') 'freetype.lib'
    $pc = "${PREFIX}/lib/pkgconfig/freetype2.pc"
    if (Test-Path $pc) {
        $t = (Get-Content -Raw $pc)
        if ($t -notmatch 'Requires\.private:.*harfbuzz') { $t = $t.TrimEnd() + "`nRequires.private: harfbuzz`n" }
        Set-Content $pc $t -NoNewline -Encoding ascii
    } else {
        Write-Pc 'freetype2' 'FreeType font library' '2.13.3' '-L${libdir} -lfreetype -lharfbuzz' '-I${includedir}/freetype2'
    }
}

function build_libass {
    enter_src 'libass'; $s = $script:SRC_DIR
    ms $s "${s}/build-fc" @('-Dtest=disabled', '-Dcompare=disabled', '-Dprofile=disabled', '-Dfuzz=disabled', '-Dcheckasm=disabled', '-Dfontconfig=enabled', '-Dasm=enabled', '-Dlibunibreak=enabled', '-Ddirectwrite=enabled', "-Dc_args=${env:COMMON_CFLAGS} -Dread_file=libass_internal_read_file")
}

function build_aribb24 {
    enter_src 'aribb24'; $s = $script:SRC_DIR
    foreach ($p in Get-ChildItem "${script:ROOT_DIR}/patches/aribb24/*.patch" | Sort-Object Name) { patch_apply $s $p.FullName }
    sedx '1\.0\.3' '1.0.4' @("${s}/configure.ac")
    foreach ($hdr in "${s}/src/aribb24/bits.h", "${s}/src/drcs.c") {
        $bt = [IO.File]::ReadAllText($hdr).Replace('#include <unistd.h>', '#include <io.h>')
        [IO.File]::WriteAllText($hdr, $bt, [Text.UTF8Encoding]::new($false))
    }
    $cmp = "${s}/fc-compat"
    New-Item -ItemType Directory -Force $cmp | Out-Null
    @'
#pragma once
#include <stdio.h>
#include <stdarg.h>
#include <io.h>
#include <fcntl.h>
#include <direct.h>
#include <BaseTsd.h>
#ifndef _SSIZE_T_DEFINED
#define _SSIZE_T_DEFINED
typedef SSIZE_T ssize_t;
#endif
#ifndef S_IRUSR
#define S_IRUSR 0x0100
#endif
#ifndef S_IWUSR
#define S_IWUSR 0x0080
#endif
#define close _close
int fc_aribb24_asprintf(char **out, const char *fmt, ...);
'@ | Set-Content "${cmp}/fc-posix.h" -Encoding ascii
    @'
#include <stdio.h>
#include <stdarg.h>
#include <stdlib.h>
int fc_aribb24_asprintf(char **out, const char *fmt, ...) {
    va_list ap, ap2;
    va_start(ap, fmt); va_copy(ap2, ap);
    int n = _vscprintf(fmt, ap);
    va_end(ap);
    if (n < 0) { va_end(ap2); return n; }
    char *buf = (char *)malloc((size_t)n + 1);
    if (!buf) { va_end(ap2); return -1; }
    _vsnprintf(buf, (size_t)n + 1, fmt, ap2);
    va_end(ap2);
    *out = buf;
    return n;
}
'@ | Set-Content "${cmp}/fc-posix.c" -Encoding ascii
    & "$LLVM_DIR/bin/clang.exe" -O3 -flto=full -fms-runtime-lib=static -c "${cmp}/fc-posix.c" -o "${cmp}/fc-posix.obj"
    if ($LASTEXITCODE) { die 'aribb24 compat compile failed' }
    $oldCf = $env:CFLAGS
    $env:CFLAGS = "$oldCf -Dclose=_close -Dasprintf=fc_aribb24_asprintf -include ${cmp}/fc-posix.h"
    try {
        at $s 'build-fc' @("--prefix=${PREFIX}", '--disable-dependency-tracking', '--disable-shared', '--enable-static') -Autoreconf
    } finally { $env:CFLAGS = $oldCf }
    Copy-LibAlias @('aribb24', 'libaribb24') 'aribb24.lib'
    & "$LLVM_DIR/bin/llvm-lib.exe" "${PREFIX}/lib/aribb24.lib" "${cmp}/fc-posix.obj" "/out:${PREFIX}/lib/aribb24_merged.lib"
    if ($LASTEXITCODE) { die 'aribb24 lib merge failed' }
    Move-Item "${PREFIX}/lib/aribb24_merged.lib" "${PREFIX}/lib/aribb24.lib" -Force
    Write-Pc 'aribb24' 'ARIB STD-B24 caption decoding library' '1.0.4' '-L${libdir} -laribb24 -lpng_static -lz' '-I${includedir}'
}

function build_libwebp {
    enter_src 'libwebp'; $s = $script:SRC_DIR
    # libwebp cpu.cmake emits msvc /arch: flags under if(MSVC) which clang rejects
    $cpuCm = "${s}/cmake/cpu.cmake"
    if (Test-Path $cpuCm) {
        $t = [IO.File]::ReadAllText($cpuCm).Replace('if(MSVC AND SIMD_ENABLE_FLAGS)', 'if(FALSE AND SIMD_ENABLE_FLAGS)')
        [IO.File]::WriteAllText($cpuCm, $t, [Text.UTF8Encoding]::new($false))
    }
    cm_fresh $s "${s}/build-fc" @('-DWEBP_LINK_STATIC=ON', '-DWEBP_ENABLE_SIMD=ON', '-DWEBP_BUILD_ANIM_UTILS=OFF', '-DWEBP_BUILD_CWEBP=OFF', '-DWEBP_BUILD_DWEBP=OFF', '-DWEBP_BUILD_GIF2WEBP=OFF', '-DWEBP_BUILD_IMG2WEBP=OFF', '-DWEBP_BUILD_VWEBP=OFF', '-DWEBP_BUILD_WEBPINFO=OFF', '-DWEBP_BUILD_WEBPMUX=OFF', '-DWEBP_BUILD_EXTRAS=OFF', '-DWEBP_BUILD_LIBWEBPMUX=ON', '-DBUILD_SHARED_LIBS=OFF')
    Copy-LibAlias @('webp', 'libwebp') 'webp.lib'
    Copy-LibAlias @('webpmux', 'libwebpmux') 'webpmux.lib'
    Copy-LibAlias @('webpdemux', 'libwebpdemux') 'webpdemux.lib'
    $swLib = if (Test-Path "${PREFIX}/lib/sharpyuv.lib") { ' -lsharpyuv' } else { '' }
    Write-Pc 'libwebp' 'WebP image encoding/decoding library' '1.5.0' "-L`${libdir} -lwebp${swLib}" '-I${includedir}'
    Write-Pc 'libwebpmux' 'WebP muxing library' '1.5.0' '-L${libdir} -lwebpmux -lwebp' '-I${includedir}'
}

function build_zvbi {
    enter_src 'zvbi'; $s = $script:SRC_DIR
    # zvbi never spawns threads; only locks shared state with pthread_mutex_*/pthread_once
    $sh = "${s}/fc-win32-shim"
    New-Item -ItemType Directory -Force "${sh}/sys" | Out-Null
    @'
#pragma once
#include <stdlib.h>
#pragma push_macro("warning")
#undef warning
#include <windows.h>
#pragma pop_macro("warning")
typedef CRITICAL_SECTION pthread_mutex_t;
typedef INIT_ONCE pthread_once_t;
#define PTHREAD_ONCE_INIT INIT_ONCE_STATIC_INIT
static inline int pthread_mutex_init(pthread_mutex_t *m, const void *a) { (void)a; InitializeCriticalSection(m); return 0; }
static inline int pthread_mutex_destroy(pthread_mutex_t *m) { DeleteCriticalSection(m); return 0; }
static inline int pthread_mutex_lock(pthread_mutex_t *m) { EnterCriticalSection(m); return 0; }
static inline int pthread_mutex_unlock(pthread_mutex_t *m) { LeaveCriticalSection(m); return 0; }
static inline int pthread_mutex_trylock(pthread_mutex_t *m) { return TryEnterCriticalSection(m) ? 0 : 16; }
int fc_zvbi_pthread_once(pthread_once_t *o, void (*fn)(void));
#define pthread_once fc_zvbi_pthread_once
'@ | Set-Content "${sh}/pthread.h" -Encoding ascii
    @'
#include "pthread.h"
typedef void (*fc_once_fn)(void);
static BOOL CALLBACK fc_once_tramp(PINIT_ONCE once, PVOID param, PVOID *ctx) {
    (void)once; (void)ctx;
    ((fc_once_fn)param)();
    return TRUE;
}
int fc_zvbi_pthread_once(pthread_once_t *o, void (*fn)(void)) {
    return InitOnceExecuteOnce(o, fc_once_tramp, (PVOID)fn, NULL) ? 0 : 1;
}
'@ | Set-Content "${sh}/once.c" -Encoding ascii
    @'
#pragma once
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <sys/stat.h>
#include <BaseTsd.h>
#ifndef _SSIZE_T_DEFINED
#define _SSIZE_T_DEFINED
typedef SSIZE_T ssize_t;
#endif
#ifndef SSIZE_MAX
#define SSIZE_MAX _I64_MAX
#endif
#ifndef S_IRUSR
#define S_IRUSR 0x0100
#define S_IWUSR 0x0080
#define S_IRGRP 0x0020
#define S_IWGRP 0x0010
#define S_IROTH 0x0004
#define S_IWOTH 0x0002
#endif
#ifndef S_ISREG
#define S_ISREG(m) (((m) & _S_IFMT) == _S_IFREG)
#endif
static inline int fc_strcasecmp(const char *a, const char *b) { return _stricmp(a, b); }
static inline int fc_strncasecmp(const char *a, const char *b, size_t n) { return _strnicmp(a, b, n); }
#define strcasecmp fc_strcasecmp
#define strncasecmp fc_strncasecmp
static inline struct tm *fc_localtime_r(const time_t *t, struct tm *out) { return localtime_s(out, t) ? NULL : out; }
static inline struct tm *fc_gmtime_r(const time_t *t, struct tm *out) { return gmtime_s(out, t) ? NULL : out; }
#define localtime_r fc_localtime_r
#define gmtime_r fc_gmtime_r
'@ | Set-Content "${sh}/fc_pre.h" -Encoding ascii
    @'
#pragma once
#include <io.h>
#include <process.h>
#include <fcntl.h>
#include <direct.h>
#include <sys/stat.h>
#include <fc_pre.h>
#define close _close
#define read _read
#define write _write
#define lseek _lseeki64
#define unlink _unlink
#define access _access
#define getpid _getpid
#define mkdir(p, m) _mkdir(p)
'@ | Set-Content "${sh}/unistd.h" -Encoding ascii
    @'
#pragma once
#include <winsock2.h>
#include <windows.h>
static inline int gettimeofday(struct timeval *tv, void *tz) {
    FILETIME ft; ULARGE_INTEGER u;
    GetSystemTimeAsFileTime(&ft);
    u.LowPart = ft.dwLowDateTime; u.HighPart = ft.dwHighDateTime;
    u.QuadPart -= 116444736000000000ULL;
    tv->tv_sec = (long)(u.QuadPart / 10000000ULL);
    tv->tv_usec = (long)((u.QuadPart % 10000000ULL) / 10);
    (void)tz;
    return 0;
}
'@ | Set-Content "${sh}/sys/time.h" -Encoding ascii
    Set-Content "${sh}/sys/ioctl.h" -Value '#pragma once' -Encoding ascii
    Set-Content "${sh}/strings.h" -Value "#pragma once`n#include <fc_pre.h>`n" -Encoding ascii
    @'
#pragma once
#include_next <sys/types.h>
#include <fc_pre.h>
'@ | Set-Content "${sh}/sys/types.h" -Encoding ascii

    & "$LLVM_DIR/bin/clang.exe" -O3 -flto=full -fms-runtime-lib=static -I"$sh" -c "${sh}/once.c" -o "${sh}/once.obj"
    if ($LASTEXITCODE) { die 'zvbi pthread_once shim compile failed' }
    & "$LLVM_DIR/bin/llvm-lib.exe" "/out:${sh}/fc_zvbi_once.lib" "${sh}/once.obj"
    if ($LASTEXITCODE) { die 'zvbi pthread_once shim lib failed' }

    $shP = posix_path $sh
    $cf = "$env:COMMON_CFLAGS -DWIN32_LEAN_AND_MEAN -D_WINSOCKAPI_ -DNOMINMAX -D_USE_MATH_DEFINES -include ${shP}/fc_pre.h -I${shP}"
    $ldf = "-L${PREFIX}/lib -L${sh} -fuse-ld=lld -fms-runtime-lib=static $(lto_flag)"
    $nr = 'AUTOCONF=: AUTOHEADER=: AUTOMAKE=: ACLOCAL=: LIBTOOLIZE=:'
    at $s 'build-fc' @(
        "--prefix=${PREFIX}", '--disable-dependency-tracking', '--disable-shared', '--enable-static',
        '--without-doxygen', '--without-x', '--disable-dvb', '--disable-bktr', '--disable-nls', '--disable-proxy',
        'ac_cv_lib_m_cos=yes', 'ac_cv_lib_pthread_pthread_create=yes',
        "CFLAGS=$cf", "LDFLAGS=$ldf", 'LIBS=-lfc_zvbi_once -liconv -lws2_32'
    ) -Autoreconf -makeCmd "make -C src -j1 $nr" -installCmd "make -C src $nr install"

    Copy-LibAlias @('zvbi', 'libzvbi') 'zvbi.lib'
    $merge = @("${PREFIX}/lib/zvbi.lib", "${sh}/fc_zvbi_once.lib")
    $inZip = Get-ChildItem "${PREFIX}/lib" -Filter '*zvbiinline*.lib' -File -ErrorAction Ignore | Select-Object -First 1
    if ($inZip) { $merge += $inZip.FullName }
    & "$LLVM_DIR/bin/llvm-lib.exe" $merge "/out:${PREFIX}/lib/zvbi.merged.lib"
    if ($LASTEXITCODE) { die 'merging zvbi libs failed' }
    Move-Item -Force "${PREFIX}/lib/zvbi.merged.lib" "${PREFIX}/lib/zvbi.lib"
    if ($inZip) { Remove-Item -Force $inZip.FullName -ErrorAction Ignore }

    $pubHdr = "${PREFIX}/include/libzvbi.h"
    $h = [IO.File]::ReadAllText($pubHdr)
    $h = [regex]::Replace($h, '(?m)^\s*#\s*include\s*<(pthread\.h|sys/types\.h|sys/time\.h)>\s*(?:/\*[^*]*\*/)?\r?\n', '')
    $prelude = "#pragma once`n#include <windows.h>`n#include <BaseTsd.h>`n#include <stddef.h>`n#ifndef _SSIZE_T_DEFINED`n#define _SSIZE_T_DEFINED`ntypedef SSIZE_T ssize_t;`n#endif`n#define pthread_mutex_t CRITICAL_SECTION`n"
    [IO.File]::WriteAllText($pubHdr, $prelude + $h, [Text.UTF8Encoding]::new($false))
    Write-Pc 'zvbi-0.2' 'Zapping VBI' '0.2.46' '-L${libdir} -lzvbi -lws2_32 -liconv' '-I${includedir}'
    Finish-Stage
}

function build_aribcaption {
    enter_src 'aribcaption'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DARIBCC_SHARED_LIBRARY=OFF', '-DARIBCC_BUILD_TESTS=OFF', '-DBUILD_SHARED_LIBS=OFF', '-DARIBCC_USE_FREETYPE=ON', '-DARIBCC_USE_EMBEDDED_FREETYPE=OFF')
    $l = Get-ChildItem "${PREFIX}/lib" -Filter '*aribcaption*' -File | Where-Object Extension -in '.lib', '.a' | Select-Object -First 1
    Set-LibCopy $l.FullName 'aribcaption.lib'
    $pc = "${PREFIX}/lib/pkgconfig/libaribcaption.pc"
    if (!(Test-Path $pc)) { Write-Pc 'libaribcaption' 'ARIB caption decoding' '1.2.0' '-L${libdir} -laribcaption' '-I${includedir}' }
}
