function Get-Dag {
    $e = @{}
    $add = {
        param($name, $fn, $deps, $enable, $tier = 'all', $minff = 0, $optIn = $false)
        $e[$name] = @{ Fn = $fn; Deps = @($deps); Enable = @($enable); Tier = $tier; MinFF = $minff; OptIn = $optIn }
    }

    & $add 'zlib' 'build_zlib' @() @('--enable-zlib')
    & $add 'iconv' 'build_iconv' @() @('--enable-iconv')
    & $add 'brotli' 'build_brotli' @() @()
    & $add 'zstd' 'build_zstd' @() @()
    & $add 'xxhash' 'build_xxhash' @() @()
    & $add 'xz' 'build_xz' @('iconv') @('--enable-lzma')
    & $add 'libpng' 'build_libpng' @('zlib') @()
    & $add 'libwebp' 'build_libwebp' @() @('--enable-libwebp')
    & $add 'openssl' 'build_openssl' @('zlib') @()

    & $add 'ogg' 'build_ogg' @() @()
    & $add 'opus' 'build_opus' @() @('--enable-libopus')
    & $add 'vorbis' 'build_vorbis' @('ogg') @('--enable-libvorbis')
    & $add 'theora' 'build_theora' @('ogg', 'vorbis') @('--enable-libtheora')

    & $add 'fribidi' 'build_fribidi' @() @('--enable-libfribidi')
    & $add 'unibreak' 'build_unibreak' @() @()
    & $add 'libxml2' 'build_libxml2' @('zlib', 'iconv', 'xz') @('--enable-libxml2')

    & $add 'freetype1' 'build_freetype1' @('zlib', 'libpng') @()
    & $add 'harfbuzz' 'build_harfbuzz' @('freetype1') @('--enable-libharfbuzz') 'all' 601
    & $add 'fontconfig' 'build_fontconfig' @('libxml2', 'iconv', 'freetype1') @('--enable-fontconfig')
    & $add 'freetype' 'build_freetype' @('freetype1', 'harfbuzz', 'fontconfig') @('--enable-libfreetype')
    & $add 'libass' 'build_libass' @('freetype', 'fontconfig', 'harfbuzz', 'fribidi', 'iconv', 'unibreak') @('--enable-libass')
    & $add 'aribb24' 'build_aribb24' @('libpng') @('--enable-libaribb24')
    & $add 'aribcaption' 'build_aribcaption' @('freetype', 'fontconfig') @('--enable-libaribcaption') 'all' 601

    & $add 'dav1d' 'build_dav1d' @() @('--enable-libdav1d') 'all' 404
    & $add 'vmaf' 'build_vmaf' @() @('--enable-libvmaf') 'all' 501
    & $add 'svtav1' 'build_svtav1' @() @('--enable-libsvtav1') 'all' 404
    & $add 'davs2' 'build_davs2' @() @('--enable-libdavs2') 'gpl'
    & $add 'xavs2' 'build_xavs2' @() @('--enable-libxavs2') 'gpl'
    & $add 'uavs3d' 'build_uavs3d' @() @('--enable-libuavs3d') 'all' 404
    & $add 'lcevcdec' 'build_lcevcdec' @() @('--enable-liblcevc-dec') 'all' 701

    & $add 'x264' 'build_x264' @() @('--enable-libx264') 'gpl'
    & $add 'x265' 'build_x265' @() @('--enable-libx265') 'gpl'
    & $add 'libvpx' 'build_libvpx' @() @('--enable-libvpx')
    & $add 'aom' 'build_aom' @('vmaf') @('--enable-libaom')
    & $add 'rav1e' 'build_rav1e' @() @('--enable-librav1e')
    & $add 'vvenc' 'build_vvenc' @() @('--enable-libvvenc') 'all' 701
    & $add 'kvazaar' 'build_kvazaar' @() @('--enable-libkvazaar')

    & $add 'mp3lame' 'build_mp3lame' @('iconv') @('--enable-libmp3lame')
    & $add 'twolame' 'build_twolame' @() @('--enable-libtwolame')
    & $add 'fdk-aac' 'build_fdk_aac' @() @('--enable-libfdk-aac') 'nonfree'
    & $add 'zvbi' 'build_zvbi' @('libpng', 'iconv') @('--enable-libzvbi')
    & $add 'opencore-amr' 'build_opencore_amr' @() @('--enable-libopencore-amrnb', '--enable-libopencore-amrwb')
    & $add 'openmpt' 'build_openmpt' @('zlib', 'ogg', 'vorbis') @('--enable-libopenmpt')
    & $add 'gme' 'build_gme' @() @('--enable-libgme')
    & $add 'snappy' 'build_snappy' @() @('--enable-libsnappy')
    & $add 'libsamplerate' 'build_libsamplerate' @() @()
    & $add 'soxr' 'build_soxr' @() @('--enable-libsoxr')
    & $add 'fftw3' 'build_fftw3' @() @()
    & $add 'rubberband' 'build_rubberband' @('fftw3', 'libsamplerate') @('--enable-librubberband') 'gpl'
    & $add 'vidstab' 'build_vidstab' @() @('--enable-libvidstab') 'gpl'
    & $add 'chromaprint' 'build_chromaprint' @() @('--enable-chromaprint') 'all' 600
    & $add 'zimg' 'build_zimg' @() @('--enable-libzimg')
    & $add 'zmq' 'build_zmq' @() @('--enable-libzmq')

    & $add 'libssh' 'build_libssh' @('zlib', 'openssl') @('--enable-libssh')
    & $add 'srt' 'build_srt' @('openssl') @('--enable-libsrt')
    & $add 'mbedtls' 'build_mbedtls' @() @()
    & $add 'librist' 'build_librist' @('mbedtls') @('--enable-librist') 'all' 404

    & $add 'nghttp2' 'build_nghttp2' @() @()
    & $add 'nghttp3' 'build_nghttp3' @() @()
    & $add 'ngtcp2' 'build_ngtcp2' @('openssl') @()
    & $add 'psl-list' 'build_psl_list' @() @()
    & $add 'libpsl' 'build_libpsl' @('psl-list') @()
    & $add 'libcurl' 'build_libcurl' @('zlib', 'brotli', 'zstd', 'openssl', 'nghttp2', 'nghttp3', 'ngtcp2', 'libpsl') @('--enable-libcurl') 'all' 901

    & $add 'lcms2' 'build_lcms2' @() @('--enable-lcms2') 'all' 501
    & $add 'libjxl' 'build_libjxl' @('brotli', 'lcms2') @('--enable-libjxl') 'all' 601
    & $add 'opencl' 'build_opencl' @() @('--enable-opencl')
    & $add 'whisper' 'build_whisper' @('opencl') @('--enable-whisper') 'all' 800 $true

    & $add 'vulkan-headers' 'build_vulkan-headers' @() @()
    & $add 'vulkan' 'build_vulkan' @('vulkan-headers') @('--enable-vulkan') 'all' 405
    & $add 'spirv-headers' 'build_spirv-headers' @() @()
    & $add 'spirv-cross' 'build_spirv_cross' @() @() 'all' 405
    & $add 'shaderc' 'build_shaderc' @('vulkan') @() 'all' 405
    & $add 'libplacebo' 'build_libplacebo' @('vulkan', 'shaderc', 'spirv-cross', 'xxhash', 'lcms2') @('--enable-libplacebo') 'all' 601

    & $add 'sdl2' 'build_sdl2' @('iconv', 'libsamplerate') @('--enable-sdl2')
    & $add 'openal' 'build_openal' @() @('--enable-openal') 'all' 502
    & $add 'openapv' 'build_openapv' @() @('--enable-liboapv') 'all' 702
    & $add 'openjpeg' 'build_openjpeg' @() @('--enable-libopenjpeg')
    & $add 'openh264' 'build_openh264' @() @('--enable-libopenh264')
    & $add 'onevpl' 'build_onevpl' @() @('--enable-libvpl') 'all' 600
    & $add 'nvheaders' 'build_nvheaders' @() @('--enable-ffnvcodec', '--enable-cuda-llvm') 'all' 404
    & $add 'amf' 'build_amf' @() @('--enable-amf')
    & $add 'avisynth' 'build_avisynth' @() @('--enable-avisynth') 'gpl'
    & $add 'vapoursynth' 'build_vapoursynth' @() @('--enable-vapoursynth') 'all' 701

    & $add 'libudfread' 'build_libudfread' @() @()
    & $add 'dvd-css' 'build_dvd_css' @() @() 'gpl' 700
    & $add 'dvd-read' 'build_dvd_read' @('dvd-css') @('--enable-libdvdread') 'gpl' 700
    & $add 'dvd-nav' 'build_dvd_nav' @('dvd-read') @('--enable-libdvdnav') 'gpl' 700
    & $add 'libbluray' 'build_libbluray' @('libxml2', 'fontconfig', 'freetype', 'libudfread') @('--enable-libbluray')
    & $add 'frei0r' 'build_frei0r' @() @('--enable-frei0r') 'gpl' 500 $true
    & $add 'libxvid' 'build_libxvid' @() @('--enable-libxvid') 'gpl'

    & $add 'lv2' 'build_lv2' @() @()
    & $add 'serd' 'build_serd' @() @()
    & $add 'zix' 'build_zix' @('serd') @()
    & $add 'sord' 'build_sord' @('zix', 'serd') @()
    & $add 'sratom' 'build_sratom' @('lv2', 'sord') @()
    & $add 'lilv' 'build_lilv' @('lv2', 'serd', 'zix', 'sord', 'sratom') @('--enable-lv2')

    return $e
}

function Get-VariantInfo($variant) {
    $shared = $variant.EndsWith('-shared')
    $tier = $variant -replace '-shared$', ''
    if ($tier -notin 'gpl', 'lgpl', 'nonfree') { throw "invalid variant: $variant (use gpl, lgpl, nonfree, gpl-shared, lgpl-shared, nonfree-shared)" }
    return @{ Shared = $shared; Tier = $tier }
}

function Get-FFVer($branch) {
    if ($branch -eq 'master') { return 99999999 }
    if ($branch -match '(?:release/)?(\d+)\.(\d+)') { return ([int]$Matches[1] * 100 + [int]$Matches[2]) }
    throw "cannot determine FFmpeg version from branch '$branch' (expected master, release/9.1, 9.1, n9.1)"
}

function Get-FFPatchName($branch) {
    if ($branch -eq 'master') { return 'master' }
    if ($branch -match '(?:release/|n)?(\d+\.\d+)$') { return $Matches[1] }
    return ''
}

function Select-DagTasks($dag, $opts, $variantInfo) {
    $licOk = @{}
    foreach ($k in $dag.Keys) {
        $t = $dag[$k].Tier
        $licOk[$k] = ($t -eq 'all' -or ($t -eq 'gpl' -and $variantInfo.Tier -in 'gpl', 'nonfree') -or ($t -eq 'nonfree' -and $variantInfo.Tier -eq 'nonfree'))
    }

    $onlyList = @($opts['only'] -split ',' | Where-Object { $_ } | ForEach-Object { $_.Trim() })
    $skipList = @($opts['skip'] -split ',' | Where-Object { $_ } | ForEach-Object { $_.Trim() })
    $enList = @($opts['enable'] -split ',' | Where-Object { $_ } | ForEach-Object { $_.Trim() })
    $disList = @($opts['disable'] -split ',' | Where-Object { $_ } | ForEach-Object { $_.Trim() })

    foreach ($t in @($enList + $disList)) {
        if (!$dag.ContainsKey($t)) { throw "unknown dependency in --enable/--disable: $t" }
    }
    $skipAll = @($skipList + $disList | Sort-Object -Unique)

    # disabling a library also disables everything that directly or transitively depends on it
    if ($disList.Count -gt 0 -and $onlyList.Count -eq 0) {
        $queue = [Collections.Generic.Queue[string]]::new()
        foreach ($d in $disList) { $queue.Enqueue($d) }
        $vis = @{}
        while ($queue.Count) {
            $cur = $queue.Dequeue()
            if ($vis.ContainsKey($cur)) { continue }
            $vis[$cur] = $true
            foreach ($k in $dag.Keys) {
                if ($dag[$k].Deps -contains $cur) { $queue.Enqueue($k) }
            }
        }
        $skipAll = @($skipAll + @($vis.Keys) | Sort-Object -Unique)
    }

    $sel = @{}
    if ($onlyList.Count -gt 0) {
        $queue = [Collections.Generic.Queue[string]]::new()
        foreach ($t in $onlyList) {
            if (!$dag.ContainsKey($t)) { throw "unknown dependency in --only: $t" }
            $queue.Enqueue($t)
        }
        while ($queue.Count) {
            $cur = $queue.Dequeue()
            if ($sel.ContainsKey($cur)) { continue }
            if ($skipAll -contains $cur) {
                if ($cur -in $onlyList) { throw "--only dependency $cur also disabled" }
                continue
            }
            if (!$licOk[$cur]) {
                if ($cur -in $onlyList) { throw "dependency $cur is disabled for variant $($opts['variant']) or branch $($opts['branch'])" }
                continue
            }
            $sel[$cur] = $true
            foreach ($d in $dag[$cur].Deps) { $queue.Enqueue($d) }
        }
    } else {
        foreach ($k in $dag.Keys) {
            if (!$licOk[$k] -or $skipAll -contains $k) { continue }
            if ($dag[$k]['OptIn'] -and $enList -notcontains $k) { continue }
            $sel[$k] = $true
        }
        foreach ($t in $enList) {
            if (!$licOk[$t]) { throw "dependency $t cannot be enabled for variant $($opts['variant'])" }
            if ($skipAll -contains $t) { throw "dependency $t cannot be both enabled and disabled" }
            $queue = [Collections.Generic.Queue[string]]::new()
            $queue.Enqueue($t)
            while ($queue.Count) {
                $cur = $queue.Dequeue()
                if ($sel.ContainsKey($cur)) { continue }
                if ($skipAll -contains $cur -or !$licOk[$cur]) { throw "cannot enable ${cur}: it requires skipped/disabled dependency" }
                $sel[$cur] = $true
                foreach ($d in $dag[$cur].Deps) { $queue.Enqueue($d) }
            }
        }
    }
    return $sel
}
