@{
    Ffmpeg        = @{ Repo = 'https://github.com/FFmpeg/FFmpeg.git' }

    zlib          = @{ Repo = 'https://github.com/madler/zlib.git'; Commit = '99623ef7097352da7993ba614161fd6a311e046e' }
    iconv         = @{ Url = 'https://ftp.gnu.org/pub/gnu/libiconv/libiconv-1.19.1.tar.gz'; Strip = 'libiconv-1.19.1' }
    brotli        = @{ Repo = 'https://github.com/google/brotli.git'; Commit = 'eb91887887564007363be8e098a1809bae3967b0' }
    zstd          = @{ Repo = 'https://github.com/facebook/zstd.git'; Commit = '9943ea1f2693dc150750b9b90ab728544431091d' }
    xxhash        = @{ Repo = 'https://github.com/Cyan4973/xxHash.git'; Commit = '2ec67caeb18ec15ae60c0853174331089acddfc0' }
    xz            = @{ Repo = 'https://github.com/tukaani-project/xz.git'; Commit = '59fe283691c0d18793e3aad43cdf45ea700a3972' }
    libpng        = @{ Repo = 'https://github.com/pnggroup/libpng.git'; Commit = 'cd08bc1a156bbea2a981977936c7405d985a06f6' }
    libwebp       = @{ Repo = 'https://chromium.googlesource.com/webm/libwebp'; Commit = '7dbad401961690e1803006f638add386ac38e6c4' }
    openssl       = @{ Url = 'https://github.com/openssl/openssl/releases/download/openssl-4.1.1/openssl-4.1.1.tar.gz'; Strip = 'openssl-4.1.1' }

    ogg           = @{ Repo = 'https://github.com/xiph/ogg.git'; Commit = '06a5e0262cdc28aa4ae6797627a783b5010440f0' }
    opus          = @{ Repo = 'https://github.com/xiph/opus.git'; Commit = '02ba31e11009478dfde4a0604f2e56a8cefd7548' }
    vorbis        = @{ Repo = 'https://github.com/xiph/vorbis.git'; Commit = '1b75110b5a2754ba1931d82dd83cb822b266a21d' }
    theora        = @{ Repo = 'https://github.com/xiph/theora.git'; Commit = '28fd5ec77f0ad0e07a371cef1047828116f6bd8a' }

    fribidi       = @{ Repo = 'https://github.com/fribidi/fribidi.git'; Commit = '15393e4937aa95bcf865d92143735746aeb654fa' }
    unibreak      = @{ Repo = 'https://github.com/adah1972/libunibreak.git'; Commit = 'ff24f284a567a006c183b3507b6c650d6ec68b94' }
    libxml2       = @{ Repo = 'https://github.com/GNOME/libxml2.git'; Commit = '83ef3a465137a5cbddd9a41a3f426ffb105d6510' }

    freetype1     = @{ Repo = 'https://gitlab.freedesktop.org/freetype/freetype.git'; Commit = '7f8530a61d4619cccd20009ad41bcd578703d71f' }
    harfbuzz      = @{ Repo = 'https://github.com/harfbuzz/harfbuzz.git'; Commit = '4b7ada9ad8ae556e708a8f8c41dc24060da092f9' }
    fontconfig    = @{ Repo = 'https://gitlab.freedesktop.org/fontconfig/fontconfig.git'; Commit = 'bf88a6f08347bb60d08c13d4d445d5191f8b87fb' }
    freetype      = @{ Repo = 'https://gitlab.freedesktop.org/freetype/freetype.git'; Commit = '7f8530a61d4619cccd20009ad41bcd578703d71f' }
    libass        = @{ Repo = 'https://github.com/libass/libass.git'; Commit = '09cf8a213e6e758f65948e6376bde7a1019a0451' }
    aribb24       = @{ Repo = 'https://github.com/nkoriyama/aribb24.git'; Commit = '5e9be272f96e00f15a2f3c5f8ba7e124862aec38' }
    aribcaption   = @{ Repo = 'https://github.com/xqq/libaribcaption.git'; Commit = 'f1fb3be467dab1418a114439e2e74924d93bfbb0' }

    dav1d         = @{ Repo = 'https://code.videolan.org/videolan/dav1d.git'; Commit = 'fea5342874fecce9020b0580073962b1e4999b15' }
    vmaf          = @{ Repo = 'https://github.com/Netflix/vmaf.git'; Commit = '159f2da61118d3b9f20f0ae39cf6bfa7a6057a82' }
    svtav1        = @{ Repo = 'https://github.com/Uranite/svt-av1-tritium.git'; Commit = '8612b55f99db3ff12b9cacace33c4d4cfbf5ee6c' }
    davs2         = @{ Repo = 'https://github.com/pkuvcl/davs2.git'; Commit = 'b41cf117452e2d73d827f02d3e30aa20f1c721ac' }
    xavs2         = @{ Repo = 'https://github.com/pkuvcl/xavs2.git'; Commit = 'eae1e8b9d12468059bdd7dee893508e470fa83d8' }
    uavs3d        = @{ Repo = 'https://github.com/uavs3/uavs3d.git'; Commit = '0e20d2c291853f196c68922a264bcd8471d75b68' }
    lcevcdec      = @{ Repo = 'https://github.com/v-novaltd/LCEVCdec.git'; Commit = '86aa4348d8418b04e25dba622bb74d57639a7dfb' }

    x264          = @{ Repo = 'https://code.videolan.org/videolan/x264.git'; Commit = '0480cb05fa188d37ae87e8f4fd8f1aea3711f7ee' }
    x265          = @{ Repo = 'https://github.com/Multicorewareinc/x265.git'; Commit = '39debe9af6a462ca1c6bd091cb58e05c08af96f8' }
    libvpx        = @{ Repo = 'https://chromium.googlesource.com/webm/libvpx'; Commit = '58d53b38c782b67b774b31a4701cfb0890aa6c40' }
    aom           = @{ Repo = 'https://aomedia.googlesource.com/aom'; Commit = '8054d70ba7eb3c832d2e2d69d0994b844da30b62' }
    rav1e         = @{ Repo = 'https://github.com/xiph/rav1e.git'; Commit = '9bcf74a1a4b10719f9ac13b90dabbf8fba42f929' }
    vvenc         = @{ Repo = 'https://github.com/fraunhoferhhi/vvenc.git'; Commit = '529cef5f31baf6cf3cdd602c701e6314548164e7' }
    kvazaar       = @{ Repo = 'https://github.com/ultravideo/kvazaar.git'; Commit = 'e5f407fb94639e54ad9be62013d692dd0445fbbf' }

    mp3lame       = @{ Url = 'https://downloads.sourceforge.net/project/lame/lame/3.100/lame-3.100.tar.gz'; Strip = 'lame-3.100' }
    twolame       = @{ Repo = 'https://github.com/njh/twolame.git'; Commit = '8715b3b365ea2294d0c86b341c6e03960e35ede1' }
    'fdk-aac'     = @{ Repo = 'https://github.com/mstorsjo/fdk-aac.git'; Commit = 'ec82feb39662ac77e24ee9b324d5962e91bc79c5' }
    zvbi          = @{ Repo = 'https://github.com/zapping-vbi/zvbi.git'; Commit = 'a6d4b371440e1e43952b8cb2fab0050f1249e23a' }
    'opencore-amr'= @{ Repo = 'https://git.code.sf.net/p/opencore-amr/code'; Commit = '7dba8c32238418ce0b316a852b2224df586ca896' }
    openmpt       = @{ Url = 'https://lib.openmpt.org/files/libopenmpt/src/libopenmpt-0.8.11+release.autotools.tar.gz'; Strip = 'libopenmpt-0.8.11' }
    gme           = @{ Repo = 'https://github.com/libgme/game-music-emu.git'; Commit = '579fc3b64ae20fe3c1adbd4561c44c9f222136b9' }
    snappy        = @{ Repo = 'https://github.com/google/snappy.git'; Commit = '946606459314e55d029c85f9a8c46f8809467f0f' }
    soxr          = @{ Repo = 'https://git.code.sf.net/p/soxr/code'; Commit = '945b592b70470e29f917f4de89b4281fbbd540c0' }
    libsamplerate = @{ Repo = 'https://github.com/libsndfile/libsamplerate.git'; Commit = '0844c208f683527c08ea8a80acc13b398aa9c8bf' }
    fftw3         = @{ Url = 'https://www.fftw.org/fftw-3.3.10.tar.gz'; Strip = 'fftw-3.3.10' }
    rubberband    = @{ Repo = 'https://github.com/breakfastquay/rubberband.git'; Commit = '4b373f4502b64ce33aaceb7a6b1fe6283e070715' }
    vidstab       = @{ Repo = 'https://github.com/georgmartius/vid.stab.git'; Commit = 'e2445c4081658318223762a696eb1c645c2d7168' }
    chromaprint   = @{ Repo = 'https://github.com/acoustid/chromaprint.git'; Commit = '3b38c100022bdfb49be7797c4828a476f1621d55'; Submodules = @('src/3rdparty/kissfft') }
    zimg          = @{ Repo = 'https://github.com/sekrit-twc/zimg.git'; Commit = '61d7ab240bcb28a8f3161d36a7d27fb1a0576167'; Submodules = $true }
    zmq           = @{ Repo = 'https://github.com/zeromq/libzmq.git'; Commit = '46493370217ac135246617fa2f6ac819d8b61bfc' }

    libssh        = @{ Repo = 'https://gitlab.com/libssh/libssh-mirror.git'; Commit = '61243d661d938c8aada4983039ec05ce31822b2d' }
    srt           = @{ Repo = 'https://github.com/Haivision/srt.git'; Commit = '562958a9947b6fb08cdd5cf4a5b6698dcd7afa36' }
    mbedtls       = @{ Url = 'https://github.com/Mbed-TLS/mbedtls/releases/download/mbedtls-4.3.0/mbedtls-4.3.0.tar.bz2'; Strip = 'mbedtls-4.3.0' }
    librist       = @{ Repo = 'https://code.videolan.org/rist/librist.git'; Commit = '3f2755d1e0946a256553f024b3d438587ee78ede' }

    nghttp2       = @{ Repo = 'https://github.com/nghttp2/nghttp2.git'; Commit = 'b0e851f0b98de83a6e739218d989df33e0d836f7' }
    nghttp3       = @{ Repo = 'https://github.com/ngtcp2/nghttp3.git'; Commit = 'c7fb4b38bb8d8ff2745a6bf1234d39d7236a74b2'; Submodules = @('lib/sfparse') }
    ngtcp2        = @{ Repo = 'https://github.com/ngtcp2/ngtcp2.git'; Commit = '4f5ce7f003b4a2ef8796022ca24b0d52c935c158' }
    libpsl        = @{ Repo = 'https://github.com/rockdaboot/libpsl.git'; Commit = '06ea770deae17bb2bd4551d3390fe2ef53826a22' }
    lcms2         = @{ Repo = 'https://github.com/mm2/Little-CMS.git'; Commit = '2083d97c885ee844bb4a3376fd916a3ffffd10b2' }
    'psl-list'    = @{ Repo = 'https://github.com/publicsuffix/list.git'; Commit = 'fb7b2f6c14cfb03225337305b59adbc9a0fadc1e'; NoStrip = $true }
    libcurl       = @{ Repo = 'https://github.com/curl/curl.git'; Commit = '7074e95a7417c10b975017f868c16aafb9abe98c' }

    libjxl        = @{ Repo = 'https://github.com/libjxl/libjxl.git'; Commit = '191cf7e134add38459a460624ddb5fe7a16a176c'; Submodules = @('third_party/highway') }
    opencl        = @{ Headers = 'https://github.com/KhronosGroup/OpenCL-Headers/archive/7bb4d0f409b4f8087e1a978f67f508d6fe9f2e7f.tar.gz'; Loader = 'https://github.com/KhronosGroup/OpenCL-ICD-Loader/archive/0681b9e7c4dca4ce378cf09dbf299de28ff545ac.tar.gz' }
    whisper       = @{ Repo = 'https://github.com/ggml-org/whisper.cpp.git'; Commit = 'c331e9ca30b539cb5104150cabd654b6d6cd011c' }

    'vulkan-headers' = @{ Repo = 'https://github.com/KhronosGroup/Vulkan-Headers.git'; Commit = 'v1.4.372' }
    vulkan        = @{ Url = 'https://github.com/KhronosGroup/Vulkan-Headers/raw/v1.4.372/include/vulkan/vulkan_core.h' }
    'spirv-headers'= @{ Repo = 'https://github.com/KhronosGroup/SPIRV-Headers.git'; Commit = 'ce4f29cd5a7b810166292fcf2bb0f7fb9918c60e' }
    'spirv-cross' = @{ Repo = 'https://github.com/KhronosGroup/SPIRV-Cross.git'; Commit = '41c2648c7d1d45b9c97922af2f6ad75e26802c29' }
    shaderc       = @{ Repo = 'https://github.com/google/shaderc.git'; Commit = '3a6c74a0bd91523d55f9b7a134a5e87a353743c1' }
    libplacebo    = @{ Repo = 'https://code.videolan.org/videolan/libplacebo.git'; Commit = 'aaafef9d3f42daadb89511a04a83f6355443abae'; Submodules = $true }

    sdl2          = @{ Repo = 'https://github.com/libsdl-org/SDL.git'; Commit = '978a6f7125d5e405b10380542095a5ded5827256' }
    openal        = @{ Repo = 'https://github.com/kcat/openal-soft.git'; Commit = 'c240aa6d46a3c44dcfb955e44f3c7cfb13e42c8e' }
    openapv       = @{ Repo = 'https://github.com/AcademySoftwareFoundation/openapv.git'; Commit = 'c1d5c27c43b38345d9caa4fab23fb77384ec5179' }
    openjpeg      = @{ Repo = 'https://github.com/uclouvain/openjpeg.git'; Commit = '8314119b067c0fc77834731168daaebd379fdb12' }
    openh264      = @{ Repo = 'https://github.com/cisco/openh264.git'; Commit = '1bca62311e447fd9c39fc93de2c4b96cd5ce971c' }
    onevpl        = @{ Repo = 'https://github.com/intel/libvpl.git'; Commit = '614c133fb0996eb3058af8ad297cbe7c8db01b31' }
    nvheaders     = @{ Repo = 'https://github.com/FFmpeg/nv-codec-headers.git'; Commit = 'f2053071ea93137255b6dcf42e9b4c9e0965a44e' }
    amf           = @{ Repo = 'https://github.com/GPUOpen-LibrariesAndSDKs/AMF.git'; Commit = '57ee0cfb0e1a08d9041f77435653794c1b012be0'; Sparse = @('amf/public/include') }
    avisynth      = @{ Repo = 'https://github.com/AviSynth/AviSynthPlus.git'; Commit = 'a8c8422173bedf1114d2da58dc08413648e7a794' }
    vapoursynth   = @{ Repo = 'https://github.com/vapoursynth/vapoursynth.git'; Commit = 'R83' }

    libudfread    = @{ Repo = 'https://code.videolan.org/videolan/libudfread.git'; Commit = '8394f9d70c83138e87a688b65af07f4caa6119ec' }
    'dvd-css'     = @{ Repo = 'https://code.videolan.org/videolan/libdvdcss.git'; Commit = '811ce97a1d4d1c9d936f4b2707f533a9ef768251' }
    'dvd-read'    = @{ Repo = 'https://code.videolan.org/videolan/libdvdread.git'; Commit = '45a7d08354c2703ff95fb4cb188ccc4c2e2289f8' }
    'dvd-nav'     = @{ Repo = 'https://code.videolan.org/videolan/libdvdnav.git'; Commit = '39e8c210d07b718779f9b5cf316219bdf3350bb3' }
    libbluray     = @{ Repo = 'https://code.videolan.org/videolan/libbluray.git'; Commit = 'c0aaaab2150192aa329dd11c5531db545e5d902b' }
    libxvid       = @{ Url = 'https://downloads.xvid.com/downloads/xvidcore-1.3.7.tar.gz'; Strip = 'xvidcore' }
    frei0r        = @{ Repo = 'https://github.com/dyne/frei0r.git'; Commit = 'fa6336a6e634ba320c07ec1309e610d5044bb419' }

    lv2           = @{ Repo = 'https://github.com/lv2/lv2.git'; Commit = '3c57dae600a5ad8d05acd53ee3490f7d91cb7be6' }
    serd          = @{ Repo = 'https://github.com/drobilla/serd.git'; Commit = '3c7e7b1c1376083c4236e95f13e4f495dfb2e5cc' }
    zix           = @{ Repo = 'https://github.com/drobilla/zix.git'; Commit = '3a026cd65b26eba0c8c60c7f8fdaa9acd97ba4b6' }
    sord          = @{ Repo = 'https://github.com/drobilla/sord.git'; Commit = '4b5232bb91e7f2f1b84df384494d073fabbcd312' }
    sratom        = @{ Repo = 'https://github.com/lv2/sratom.git'; Commit = '9e8ee84eed502e6030ce8bb49694fd28542b08fc' }
    lilv          = @{ Repo = 'https://github.com/lv2/lilv.git'; Commit = '4b8f30055fa5cb4134a2eb45fc1555bc04289314' }
}
