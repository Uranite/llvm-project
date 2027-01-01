function build_gme {
    enter_src 'gme'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DCMAKE_DISABLE_FIND_PACKAGE_SDL2=1', '-DENABLE_UBSAN=OFF')
    Copy-LibAlias @('gme', 'libgme') 'gme.lib'
    Write-Pc 'gme' 'Game Music Emu' '0.6.3' '-L${libdir} -lgme -lstdc++' '-I${includedir}'
}

function build_snappy {
    enter_src 'snappy'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DSNAPPY_BUILD_TESTS=OFF', '-DSNAPPY_BUILD_BENCHMARKS=OFF', '-DSNAPPY_FUZZING_BUILD=OFF', '-DSNAPPY_REQUIRE_AVX=OFF', '-DSNAPPY_REQUIRE_AVX2=OFF')
    Copy-LibAlias @('snappy', 'libsnappy') 'snappy.lib'
    Write-Pc 'snappy' 'Snappy compression library' '1.2.1' '-L${libdir} -lsnappy -lstdc++' '-I${includedir}'
}

function build_libsamplerate {
    enter_src 'libsamplerate'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DBUILD_SHARED_LIBS=NO', '-DBUILD_TESTING=NO', '-DLIBSAMPLERATE_EXAMPLES=OFF', '-DLIBSAMPLERATE_INSTALL=YES')
    Copy-LibAlias @('samplerate', 'libsamplerate') 'samplerate.lib'
    $pc = "${PREFIX}/lib/pkgconfig/samplerate.pc"
    if (!(Test-Path $pc)) { Write-Pc 'samplerate' 'libsamplerate sample rate converter' '0.2.2' '-L${libdir} -lsamplerate' '-I${includedir}' }
}

function build_soxr {
    enter_src 'soxr'; $s = $script:SRC_DIR
    sedx 'VERSION 3\.1 ' 'VERSION 3.1...3.10 ' @("${s}/CMakeLists.txt")
    $srcCm = "${s}/src/CMakeLists.txt"
    $t = (Get-Content -Raw $srcCm) -replace 'NOT WIN32', '1'
    [IO.File]::WriteAllText($srcCm, $t, [Text.UTF8Encoding]::new($false))
    cm_fresh $s "${s}/build-fc" @('-DWITH_OPENMP=OFF', '-DBUILD_TESTS=OFF', '-DBUILD_EXAMPLES=OFF')
    Copy-LibAlias @('soxr', 'libsoxr') 'soxr.lib'
    Write-Pc 'soxr' 'libsoxr resampling library' '0.1.3' '-L${libdir} -lsoxr' '-I${includedir}'
}

function build_fftw3 {
    enter_src 'fftw3'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DENABLE_THREADS=ON', '-DENABLE_OPENMP=OFF', '-DBUILD_TESTS=OFF', '-DENABLE_SSE2=ON', '-DENABLE_AVX2=OFF', '-DENABLE_AVX512=OFF')
    Copy-LibAlias @('fftw3', 'libfftw3') 'fftw3.lib'
    Copy-LibAlias @('fftw3_threads', 'libfftw3_threads') 'fftw3_threads.lib'
    Write-Pc 'fftw3' 'FFTW3 FFT library' '3.3.10' '-L${libdir} -lfftw3_threads -lfftw3' '-I${includedir}'
}

function build_rubberband {
    enter_src 'rubberband'; $s = $script:SRC_DIR
    $rbMb = "${s}/meson.build"
    if (Test-Path $rbMb) { $t = [IO.File]::ReadAllText($rbMb).Replace('cpp_std=c++11', 'cpp_std=c++17'); [IO.File]::WriteAllText($rbMb, $t, [Text.UTF8Encoding]::new($false)) }
    ms $s "${s}/build-fc" @('-Dfft=fftw', '-Dresampler=libsamplerate', '-Djni=disabled', '-Dcpp_std=c++17')
    Copy-LibAlias @('rubberband', 'librubberband') 'rubberband.lib'
    $pc = "${PREFIX}/lib/pkgconfig/rubberband.pc"
    if (!(Test-Path $pc)) { Write-Pc 'rubberband' 'Rubber Band Library' '4.0.0' '-L${libdir} -lrubberband -lstdc++' '-I${includedir}' }
}

function build_vidstab {
    enter_src 'vidstab'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DUSE_OMP=OFF', "-DCMAKE_C_FLAGS=${env:COMMON_CFLAGS} -D_USE_MATH_DEFINES")
    Copy-LibAlias @('vidstab', 'libvidstab') 'vidstab.lib'
    $pc = "${PREFIX}/lib/pkgconfig/vidstab.pc"
    if (!(Test-Path $pc)) { Write-Pc 'vidstab' 'vid.stab video stabilization' '1.1' '-L${libdir} -lvidstab' '-I${includedir}' }
}

function build_chromaprint {
    enter_src 'chromaprint'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DBUILD_TOOLS=OFF', '-DBUILD_TESTS=OFF', '-DFFT_LIB=kissfft', "-DKISSFFT_SOURCE_DIR=${s}/src/3rdparty/kissfft")
    Copy-LibAlias @('chromaprint', 'libchromaprint') 'chromaprint.lib'
    $pc = "${PREFIX}/lib/pkgconfig/libchromaprint.pc"
    Write-Pc 'libchromaprint' 'Chromaprint audio fingerprinting' '1.6.2' '-L${libdir} -lchromaprint -lstdc++' '-I${includedir} -DCHROMAPRINT_NODLL'
}

function build_zimg {
    enter_src 'zimg'; $s = $script:SRC_DIR
    $cpp = "${s}/src/zimg/api/zimg.cpp"
    if (!(has '#include <exception>' $cpp)) { Set-Content $cpp -Value ("#include <exception>`n" + (Get-Content -Raw $cpp)) -NoNewline -Encoding utf8 }
    at $s 'build-fc' @("--prefix=${PREFIX}", '--disable-dependency-tracking', '--disable-shared', '--enable-static') -Autoreconf
    Copy-LibAlias @('zimg', 'libzimg') 'zimg.lib'
}

function build_zmq {
    enter_src 'zmq'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DBUILD_SHARED=OFF', '-DBUILD_STATIC=ON', '-DBUILD_TESTS=OFF', '-DENABLE_INTRINSICS=ON', '-DENABLE_DRAFTS=OFF', '-DWITH_TLS=OFF', '-DWITH_DOCS=OFF', '-DENABLE_CPACK=OFF', '-DENABLE_NO_EXPORT=ON')
    Copy-LibAlias @('libzmq', 'zmq') 'libzmq.lib'
    Copy-LibAlias @('libzmq', 'zmq') 'zmq.lib'
    Write-Pc 'libzmq' 'ZeroMQ messaging library' '4.3.5' '-L${libdir} -lzmq -lws2_32 -liphlpapi -ladvapi32 -lstdc++' '-I${includedir} -DZMQ_NO_EXPORT -DZMQ_STATIC'
}

function build_libssh {
    enter_src 'libssh'; $s = $script:SRC_DIR
    $env:CFLAGS = "${env:COMMON_CFLAGS} -Dmd5=libssh_md5"
    try {
        cm_fresh $s "${s}/build-fc" @('-DHAVE_STRNDUP=OFF', '-DWITH_EXAMPLES=OFF', '-DWITH_SERVER=OFF', '-DWITH_SFTP=ON', '-DWITH_ZLIB=ON', '-DWITH_GSSAPI=OFF')
    } finally { $env:CFLAGS = $env:COMMON_CFLAGS }
    Copy-LibAlias @('ssh', 'libssh') 'ssh.lib'
    $ver = '0.11.0'
    if (Test-Path "${PREFIX}/include/libssh/libssh.h") {
        $m = [regex]::Match((Get-Content -Raw "${PREFIX}/include/libssh/libssh.h"), '#define LIBSSH_VERSION "([^"]+)"')
        if ($m.Success) { $ver = $m.Groups[1].Value }
    }
    Write-Pc 'libssh' 'libssh SSH client library' $ver '-L${libdir} -lssh -lssl -lcrypto -lz -liphlpapi -lws2_32 -ladvapi32 -lshell32 -luser32 -lcrypt32' '-I${includedir} -DLIBSSH_STATIC'
}

function build_srt {
    enter_src 'srt'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DENABLE_SHARED=OFF', '-DENABLE_STATIC=ON', '-DENABLE_CXX_DEPS=OFF', '-DUSE_STATIC_LIBSTDCXX=OFF', '-DENABLE_ENCRYPTION=ON', '-DENABLE_APPS=OFF')
    Copy-LibAlias @('srt', 'libsrt') 'srt.lib'
    $pc = "${PREFIX}/lib/pkgconfig/srt.pc"
    if (Test-Path $pc) {
        $t = [IO.File]::ReadAllText($pc) -replace '(?m)^Libs\.private:.*$', 'Libs.private: -lws2_32 -lcrypt32 -lsecur32 -ladvapi32 -luser32 -lz -lstdc++'
        [IO.File]::WriteAllText($pc, $t, [Text.UTF8Encoding]::new($false))
    } else {
        Write-Pc 'srt' 'SRT reliable transport' '1.5.3' '-L${libdir} -lsrt -lssl -lcrypto -lws2_32 -lcrypt32 -lsecur32 -luser32 -lz -lstdc++' '-I${includedir}/srt'
    }
}

function build_mbedtls {
    enter_src 'mbedtls'; $s = $script:SRC_DIR
    # mbedtls checks CMAKE_C_SIMULATE_ID=MSVC and picks /W3 flags clang rejects
    foreach ($cmf in @("${s}/CMakeLists.txt", "${s}/library/CMakeLists.txt")) {
        if (Test-Path $cmf) {
            $cc = [IO.File]::ReadAllText($cmf) -replace 'set\(COMPILER_ID \$\{CMAKE_C_SIMULATE_ID\}\)', 'set(COMPILER_ID Clang)'
            [IO.File]::WriteAllText($cmf, $cc, [Text.UTF8Encoding]::new($false))
        }
    }
    $tcm = "${s}/tf-psa-crypto/CMakeLists.txt"
    if (Test-Path $tcm) {
        $tc = [IO.File]::ReadAllText($tcm).Replace('set(COMPILER_ID ${CMAKE_C_SIMULATE_ID})', 'set(COMPILER_ID Clang)')
        [IO.File]::WriteAllText($tcm, $tc, [Text.UTF8Encoding]::new($false))
    }
    cm_fresh $s "${s}/build-fc" @('-DMBEDTLS_FATAL_WARNINGS=OFF', '-DTF_PSA_CRYPTO_FATAL_WARNINGS=OFF', '-DENABLE_PROGRAMS=OFF', '-DENABLE_TESTING=OFF', '-DGEN_FILES=OFF', '-DUSE_STATIC_MBEDTLS_LIBRARY=ON', '-DUSE_SHARED_MBEDTLS_LIBRARY=OFF', '-DINSTALL_MBEDTLS_HEADERS=ON')
    $p = "${PREFIX}/lib/pkgconfig/mbedcrypto.pc"
    if (Test-Path $p) {
        $t = (Get-Content -Raw $p).TrimEnd() + "`nLibs.private: -lws2_32 -lbcrypt -lwinmm -lgdi32`n"
        Set-Content $p $t -NoNewline -Encoding ascii
    }
}

function build_librist {
    enter_src 'librist'; $s = $script:SRC_DIR
    ms $s "${s}/build-fc" @('-Duse_mbedtls=true', '-Dbuiltin_mbedtls=false', '-Dbuilt_tools=false', '-Dtest=false', '-Dfallback_builtin=true')
    $pc = "${PREFIX}/lib/pkgconfig/librist.pc"
    if (Test-Path $pc) {
        $t = (Get-Content -Raw $pc).TrimEnd() + "`nRequires: mbedcrypto`n"
        Set-Content $pc $t -NoNewline -Encoding ascii
    } else {
        Write-Pc 'librist' 'librist RIST library' '0.2.10' '-L${libdir} -lrist' '-I${includedir}' 'mbedcrypto'
    }
}

function build_nghttp2 {
    enter_src 'nghttp2'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DBUILD_SHARED_LIBS=OFF', '-DBUILD_STATIC_LIBS=ON', '-DENABLE_LIB_ONLY=ON', '-DENABLE_DOC=OFF', '-DBUILD_TESTING=OFF')
    Copy-LibAlias @('nghttp2', 'libnghttp2') 'nghttp2.lib'
    $pc = "${PREFIX}/lib/pkgconfig/libnghttp2.pc"
    if (Test-Path $pc) {
        $t = (Get-Content -Raw $pc)
        if ($t -notmatch '-DNGHTTP2_STATICLIB') { $t = $t -replace '(?m)^Cflags:', 'Cflags: -DNGHTTP2_STATICLIB ' }
        Set-Content $pc $t -NoNewline -Encoding ascii
    }
}

function build_nghttp3 {
    enter_src 'nghttp3'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DENABLE_SHARED_LIB=OFF', '-DENABLE_STATIC_LIB=ON', '-DENABLE_LIB_ONLY=ON', '-DBUILD_TESTING=OFF')
    Copy-LibAlias @('nghttp3', 'libnghttp3') 'nghttp3.lib'
    $pc = "${PREFIX}/lib/pkgconfig/libnghttp3.pc"
    if (Test-Path $pc) {
        $t = (Get-Content -Raw $pc)
        if ($t -notmatch '-DNGHTTP3_STATICLIB') { $t = $t -replace '(?m)^Cflags:', 'Cflags: -DNGHTTP3_STATICLIB ' }
        Set-Content $pc $t -NoNewline -Encoding ascii
    }
}

function build_ngtcp2 {
    enter_src 'ngtcp2'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DENABLE_SHARED_LIB=OFF', '-DENABLE_STATIC_LIB=ON', '-DENABLE_LIB_ONLY=ON', '-DBUILD_TESTING=OFF', '-DENABLE_OPENSSL=ON', '-DHAVE_SSL_SET_QUIC_TLS_CBS=ON')
    Copy-LibAlias @('ngtcp2', 'libngtcp2') 'ngtcp2.lib'
    $pc = "${PREFIX}/lib/pkgconfig/libngtcp2.pc"
    if (Test-Path $pc) {
        $t = (Get-Content -Raw $pc)
        if ($t -notmatch '-DNGTCP2_STATICLIB') { $t = $t -replace '(?m)^Cflags:', 'Cflags: -DNGTCP2_STATICLIB ' }
        Set-Content $pc $t -NoNewline -Encoding ascii
    }
}

function build_psl_list {
    enter_src 'psl-list'
}

function build_libpsl {
    enter_src 'libpsl'; $s = $script:SRC_DIR
    New-Item -ItemType Directory -Force "${s}/list" | Out-Null
    Copy-Item "${SRC}/psl-list/public_suffix_list.dat" "${s}/list/public_suffix_list.dat" -Force
    ms $s "${s}/build-fc" @('-Druntime=no', '-Dbuiltin=true', '-Dtests=false', '-Ddocs=false')
    Copy-LibAlias @('psl', 'libpsl') 'psl.lib'
}

function build_libcurl {
    enter_src 'libcurl'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @(
        '-DBUILD_CURL_EXE=OFF', '-DBUILD_LIBCURL_DOCS=OFF', '-DBUILD_MISC_DOCS=OFF', '-DBUILD_TESTING=OFF', '-DENABLE_CURL_MANUAL=OFF',
        '-DENABLE_ARES=OFF', '-DENABLE_THREADED_RESOLVER=ON', '-DCURL_USE_PKGCONFIG=ON',
        '-DCURL_USE_OPENSSL=ON', '-DOPENSSL_USE_STATIC_LIBS=ON', '-DCURL_ZLIB=ON', '-DCURL_BROTLI=ON', '-DCURL_ZSTD=ON',
        '-DCURL_USE_LIBPSL=ON', '-DCURL_USE_LIBSSH2=OFF', '-DUSE_LIBIDN2=OFF',
        '-DUSE_NGHTTP2=ON', '-DNGHTTP2_USE_STATIC_LIBS=ON', '-DCMAKE_REQUIRE_FIND_PACKAGE_NGHTTP2=ON',
        '-DUSE_NGTCP2=ON', '-DNGTCP2_USE_STATIC_LIBS=ON', '-DNGHTTP3_USE_STATIC_LIBS=ON',
        '-DCURL_DISABLE_DICT=ON', '-DCURL_DISABLE_FILE=ON', '-DCURL_DISABLE_GOPHER=ON', '-DCURL_DISABLE_IMAP=ON',
        '-DCURL_DISABLE_IPFS=ON', '-DCURL_DISABLE_LDAP=ON', '-DCURL_DISABLE_LDAPS=ON', '-DCURL_DISABLE_MQTT=ON',
        '-DCURL_DISABLE_POP3=ON', '-DCURL_DISABLE_RTSP=ON', '-DCURL_DISABLE_SMTP=ON', '-DCURL_DISABLE_TELNET=ON',
        '-DCURL_DISABLE_TFTP=ON', '-DCURL_DISABLE_WEBSOCKETS=ON',
        '-DCURL_CA_NATIVE=ON', '-DCURL_WINDOWS_SSPI=ON', '-DCURL_DISABLE_OPENSSL_AUTO_LOAD_CONFIG=ON', '-DUSE_WIN32_IDN=ON',
        '-DBUILD_STATIC_LIBS=ON',
        "-DOPENSSL_ROOT_DIR=${PREFIX}",
        "-DOPENSSL_INCLUDE_DIR=${PREFIX}/include",
        "-DSSL_EAY:FILEPATH=${PREFIX}/lib/libssl.lib",
        "-DLIB_EAY:FILEPATH=${PREFIX}/lib/libcrypto.lib"
    )
    Copy-LibAlias @('libcurl', 'curl') 'curl.lib'
    $pc = "${PREFIX}/lib/pkgconfig/libcurl.pc"
    Write-Pc 'libcurl' 'libcurl HTTP/HTTPS client library' '8.23.1' '-L${libdir} -lcurl -lssl -lcrypto -lcrypt32 -lws2_32 -ladvapi32 -luser32 -lbcrypt -lsecur32 -lnormaliz -liphlpapi -lz -lbrotlidec -lbrotlicommon -lzstd -lnghttp2 -lngtcp2 -lngtcp2_crypto_ossl -lnghttp3 -lpsl -lstdc++' '-I${includedir} -DCURL_STATICLIB'
}

function build_whisper {
    enter_src 'whisper'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @(
        '-DWHISPER_BUILD_TESTS=OFF', '-DWHISPER_BUILD_EXAMPLES=OFF', '-DWHISPER_BUILD_SERVER=OFF',
        '-DWHISPER_USE_SYSTEM_GGML=OFF', '-DGGML_CCACHE=OFF', '-DGGML_OPENMP=OFF',
        '-DGGML_VULKAN=OFF', '-DGGML_OPENCL=ON',
        '-DGGML_NATIVE=OFF', '-DGGML_SSE42=ON', '-DGGML_AVX=ON', '-DGGML_F16C=ON', '-DGGML_AVX2=ON', '-DGGML_BMI2=ON', '-DGGML_FMA=ON'
    )
    Copy-LibAlias @('whisper', 'libwhisper') 'whisper.lib'
    foreach ($n in 'ggml', 'ggml-base', 'ggml-cpu', 'ggml-opencl') {
        Copy-LibAlias @($n) "${n}.lib"
    }
    Write-Pc 'whisper' 'whisper.cpp speech recognition' '1.9.5' '-L${libdir} -lwhisper -lggml -lggml-base -lggml-cpu -lggml-opencl -lcpmt -lconcrt' '-I${includedir}' 'OpenCL'
}

function build_lcms2 {
    enter_src 'lcms2'; $s = $script:SRC_DIR
    # lcms2 plugins require pthreads; ffmpeg links only core lcms2
    ms $s "${s}/build-fc" @('-Dutils=false', '-Dfastfloat=false', '-Dthreaded=false', '-Dtests=disabled', '-Djpeg=disabled', '-Dtiff=disabled', '-Dversionedlibs=false')
}

function build_libjxl {
    enter_src 'libjxl'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @(
        '-DCMAKE_POSITION_INDEPENDENT_CODE=ON', '-DJPEGXL_ENABLE_SKCMS=OFF', '-DJPEGXL_FORCE_SYSTEM_LCMS2=ON',
        '-DJPEGXL_STATIC=OFF', '-DJPEGXL_ENABLE_TOOLS=OFF', '-DJPEGXL_ENABLE_VIEWERS=OFF', '-DJPEGXL_EMSCRIPTEN=OFF',
        '-DJPEGXL_ENABLE_DOXYGEN=OFF', '-DJPEGXL_ENABLE_JPEGLI=OFF', '-DBUILD_TESTING=OFF', '-DJPEGXL_ENABLE_EXAMPLES=OFF',
        '-DJPEGXL_ENABLE_MANPAGES=OFF', '-DJPEGXL_ENABLE_JNI=OFF', '-DJPEGXL_ENABLE_PLUGINS=OFF',
        '-DJPEGXL_ENABLE_DEVTOOLS=OFF', '-DJPEGXL_ENABLE_BENCHMARK=OFF', '-DJPEGXL_BUNDLE_LIBPNG=OFF',
        '-DJPEGXL_ENABLE_SJPEG=OFF', '-DJPEGXL_FORCE_SYSTEM_BROTLI=ON'
    )
    foreach ($n in 'libjxl', 'libjxl_threads') {
        $p = "${PREFIX}/lib/pkgconfig/${n}.pc"
        if (Test-Path $p) { (Get-Content -Raw $p).TrimEnd() + "`nLibs.private: -lstdc++ -ladvapi32`n" | Set-Content $p -NoNewline -Encoding ascii }
    }
    $pcCms = "${PREFIX}/lib/pkgconfig/libjxl_cms.pc"
    if (Test-Path $pcCms) { (Get-Content -Raw $pcCms).TrimEnd() + "`nRequires.private: lcms2`n" | Set-Content $pcCms -NoNewline -Encoding ascii }
}

function build_opencl {
    $p = $PINS['opencl']
    $hd = "${SRC}/opencl-headers-src"
    $ld = "${SRC}/opencl-loader-src"
    ensure_tarb_tree $hd $p['Headers'] ''
    ensure_tarb_tree $ld $p['Loader'] ''
    New-Item -ItemType Directory -Force "${PREFIX}/include/CL", "${PREFIX}/include/OpenCL" | Out-Null
    Copy-Item "${hd}/CL/*" "${PREFIX}/include/CL" -Recurse -Force
    # ffmpeg hwcontext_opencl.h includes <OpenCL/cl.h> on win32
    Copy-Item "${hd}/CL/*" "${PREFIX}/include/OpenCL" -Recurse -Force
    cm_fresh $ld "${ld}/build-fc" @("-DOPENCL_ICD_LOADER_HEADERS_DIR=${PREFIX}/include", '-DOPENCL_ICD_LOADER_BUILD_SHARED_LIBS=OFF', '-DOPENCL_ICD_LOADER_DISABLE_OPENCLON12=ON', '-DOPENCL_ICD_LOADER_PIC=ON', '-DOPENCL_ICD_LOADER_BUILD_TESTING=OFF', '-DBUILD_TESTING=OFF')
    Copy-LibAlias @('OpenCL', 'libOpenCL') 'OpenCL.lib'

    Write-Pc 'OpenCL' 'OpenCL ICD Loader' '9999' '-L${libdir} -lOpenCL -lole32 -lshlwapi -lcfgmgr32 -ladvapi32' '-I${includedir}'
}

function build_openjpeg {
    enter_src 'openjpeg'; $s = $script:SRC_DIR
    cm_fresh $s "${s}/build-fc" @('-DBUILD_PKGCONFIG_FILES=ON', '-DBUILD_CODEC=OFF', '-DWITH_ASTYLE=OFF', '-DBUILD_TESTING=OFF', '-DBUILD_THIRDPARTY=OFF')
    Copy-LibAlias @('openjp2', 'libopenjp2', 'openjp2_static') 'openjp2.lib'
    $pc = "${PREFIX}/lib/pkgconfig/libopenjp2.pc"
    $opjInc = '-I${includedir}'
    if (Test-Path "${PREFIX}/include/openjpeg-2.5/openjpeg.h") { $opjInc = '-I${includedir} -I${includedir}/openjpeg-2.5' }
    Write-Pc 'libopenjp2' 'OpenJPEG JPEG 2000 library' '2.5.4' '-L${libdir} -lopenjp2' "$opjInc -DOPJ_STATIC"
}

function build_openh264 {
    enter_src 'openh264'; $s = $script:SRC_DIR
    # openh264 mingw_nt makefile uses GNU-style flags (-o, AR_OPTS with target path) while CC/CXX=clang target MSVC ABI + /MT
    $shimEnv = get_msys_env
    $body = @"
set -e
$shimEnv
export INCLUDE='${env:INCLUDE}'
export LIB='${env:LIB}'
cd $(posix_path $s)
make OS=mingw_nt clean > /dev/null 2>&1 || true
make -j$($script:INNER_JOBS) OS=mingw_nt ARCH=x86_64 BUILDTYPE=Release DEBUGSYMBOLS=False USE_STACK_PROTECTOR=No \
  CC=clang CXX=clang++ AR=llvm-lib \
  LIBPREFIX= LIBSUFFIX=lib AR_OPTS='/out:`$@' \
  ASMFLAGS_PLATFORM='-DWIN64' \
  CFLAGS='$($env:COMMON_CFLAGS) -fno-stack-protector' \
  CXXFLAGS='$($env:COMMON_CFLAGS) -fno-stack-protector' \
  openh264.lib
mkdir -p '${PREFIX}/include/wels' '${PREFIX}/lib'
cp -f codec/api/wels/*.h '${PREFIX}/include/wels/'
cp -f openh264.lib '${PREFIX}/lib/openh264.lib'
"@
    shrn $body
    Write-Pc 'openh264' 'OpenH264 H.264 codec library' '2.6.0' '-L${libdir} -lopenh264' '-I${includedir}'
}
