function posix_path($p) {
    $p = $p.Replace('\', '/')
    if ($p -match '^([A-Za-z]):(.*)$') { return '/' + $Matches[1].ToLowerInvariant() + $Matches[2] }
    return $p
}

function shq($s) {
    return "'" + ($s -replace "'", "'\''") + "'"
}

function shrn($text) {
    $null = New-Item -ItemType Directory -Force "${ROOT}/tmp"
    $f = Join-Path "${ROOT}/tmp" "cmd_${PID}_$([guid]::NewGuid().ToString('N').Substring(0,8)).sh"
    [IO.File]::WriteAllText($f, $text.Replace("`r", "") + "`n", [Text.UTF8Encoding]::new($false))
    try {
        & "${MSYS}/usr/bin/bash.exe" --noprofile --norc (posix_path $f)
        if ($LASTEXITCODE) { throw "posix command failed ($LASTEXITCODE): $f" }
    } finally {
        Remove-Item -Force -ErrorAction Ignore $f
    }
}

# sed replacement; -x fails on anchor drift
function sedx($pattern, $repl, [string[]]$files) {
    foreach ($f in $files) {
        $orig = [IO.File]::ReadAllText($f)
        $opts = [Text.RegularExpressions.RegexOptions]::Multiline
        $out = [Text.RegularExpressions.Regex]::Replace($orig, $pattern, $repl, $opts)
        if ($out -ceq $orig) { die "anchor moved in ${f}: ${pattern}" }
        [IO.File]::WriteAllText($f, $out, [Text.UTF8Encoding]::new($false))
    }
}

function has($text, $file) { [bool](Select-String -Quiet -CaseSensitive -SimpleMatch $text $file) }

function fetch_file($url, $dest) {
    if ((Test-Path $dest) -and (Get-Item $dest).Length -gt 0 -and !$script:UPDATE) { return }
    $tmp = "${dest}.part"
    Remove-Item -Force -ErrorAction Ignore $tmp
    loginf b "Downloading $(Split-Path -Leaf $dest)"
    & { $PSNativeCommandUseErrorActionPreference = $false; curl -fL --retry 4 --retry-delay 3 --connect-timeout 30 -sS $url -o $tmp }
    if ($LASTEXITCODE) { Remove-Item -Force -ErrorAction Ignore $tmp; throw "download failed: $url" }
    Move-Item -Force $tmp $dest
}

function enter_codeload_tree($dir, $url, $ref) {
    $marker = "$dir/.codeload-ref"
    if ((Test-Path $marker) -and (Get-Content -Raw $marker).Trim() -eq $ref -and !(Test-Path "$dir/.git") -and !$script:UPDATE) {
        return $ref
    }
    $null = $url -match 'github\.com[:/]([^/]+)/([^/.]+)'
    $owner = $Matches[1]; $repo = $Matches[2]
    New-Item -ItemType Directory -Force "${ROOT}/cache/dl" | Out-Null
    $tarGz = "${ROOT}/cache/dl/${repo}-${ref}.tar.gz"
    $tmpTar = "${tarGz}.part"
    if (!(Test-Path $tarGz)) {
        curl -fL -C - --retry 6 --retry-all-errors --connect-timeout 20 "https://codeload.github.com/$owner/$repo/tar.gz/$ref" -o $tmpTar
        if ($LASTEXITCODE) { Remove-Item -Force -ErrorAction Ignore $tmpTar; throw "codeload download failed for $url ($ref)" }
        Move-Item -Force $tmpTar $tarGz
    }
    $tmp = "$dir.codeload"
    Remove-Item -Recurse -Force -ErrorAction Ignore $tmp
    New-Item -ItemType Directory -Force $tmp | Out-Null
    & "$env:SystemRoot/System32/tar.exe" -xzf $tarGz -C $tmp
    if ($LASTEXITCODE) { Remove-Item -Recurse -Force -ErrorAction Ignore $tmp, $tarGz; throw "codeload extract failed: $tarGz" }
    $sub = Get-ChildItem $tmp -Directory | Select-Object -First 1
    Remove-Item -Recurse -Force -ErrorAction Ignore $dir
    Move-Item $sub.FullName $dir
    Remove-Item -Recurse -Force -ErrorAction Ignore $tmp
    Set-Content -NoNewline $marker -Value $ref -Encoding ascii
    return $ref
}

function ensure_git_tree($dir, $url, $ref, [hashtable]$meta = @{}) {
    if ($meta['Codeload'] -and $url -match 'github\.com') { return (enter_codeload_tree $dir $url $ref) }
    $resolved = ''
    if ((Test-Path "$dir/.codeload-ref") -and (Get-Content -Raw "$dir/.codeload-ref").Trim() -eq $ref -and !$script:UPDATE -and !$meta['Submodules'] -and !$meta['Unshallow']) {
        return $ref
    }
    $existingGit = Test-Path "$dir/.git"
    if ($existingGit) {
        git -C $dir config --unset-all remote.origin.promisor 2>$null | Out-Null
        git -C $dir config --unset-all remote.origin.partialclonefilter 2>$null | Out-Null
        git -C $dir remote set-url origin $url
        git -C $dir config core.autocrlf false
        git -C $dir config core.eol lf
        $haveCommit = $false
        git -C $dir cat-file -e "${ref}^{commit}" 2>$null
        if (!$LASTEXITCODE) { $haveCommit = $true }
        if ($meta['Sparse'] -and $meta['Sparse'] -is [array]) {
            git -C $dir config core.sparseCheckout true
            $spLines = @($meta['Sparse'] | ForEach-Object { '/' + $_.TrimStart('/') + '/' })
            Set-Content "${dir}/.git/info/sparse-checkout" $spLines -Encoding ascii
            git -C $dir -c http.lowSpeedLimit=1024 -c http.lowSpeedTime=30 fetch --depth 1 --filter=blob:none --no-tags origin $ref 2>&1 | Out-Null
            if ($LASTEXITCODE) { throw "git sparse fetch failed for $url ($ref)" }
            $resolved = (git -C $dir rev-parse FETCH_HEAD).Trim()
            $env:GIT_LFS_SKIP_SMUDGE = '1'
            git -C $dir -c core.autocrlf=false checkout --detach --force $resolved 2>&1 | Out-Host
            if ($LASTEXITCODE) { throw "git sparse checkout failed in ${dir}: $ref" }
            return $resolved
        }
        if (!$haveCommit -or ($script:UPDATE -and $ref -notmatch '^[0-9a-f]{40}$')) {
            git -C $dir -c http.lowSpeedLimit=1024 -c http.lowSpeedTime=60 fetch --depth 1 --no-tags origin $ref 2>&1 | Out-Null
            if ($LASTEXITCODE -and $url -match 'github\.com' -and !$meta['Submodules']) { return (enter_codeload_tree $dir $url $ref) }
            if ($LASTEXITCODE) { git -C $dir fetch --no-tags origin $ref 2>&1 | Out-Null }
            if ($LASTEXITCODE) { throw "git fetch failed for $url ($ref)" }
            $resolved = (git -C $dir rev-parse FETCH_HEAD).Trim()
        } else {
            $resolved = (git -C $dir rev-parse "${ref}^{commit}").Trim()
        }
        $env:GIT_LFS_SKIP_SMUDGE = '1'
        git -C $dir -c core.autocrlf=false checkout --detach --force $resolved 2>&1 | Out-Host
        if ($LASTEXITCODE) { throw "git checkout failed in ${dir}: $ref" }
        git -C $dir reset --hard $resolved 2>&1 | Out-Null
        if (!$meta['Submodules']) { git -C $dir clean -fdx 2>&1 | Out-Null }
        if ($LASTEXITCODE) { throw "git clean failed in $dir" }
        $script:LAST_GIT_DIR = $dir
        if (!$meta['Submodules'] -and !$meta['Unshallow']) { return $resolved }
    } else {
        Remove-Item -Recurse -Force -ErrorAction Ignore $dir
        New-Item -ItemType Directory -Force $dir | Out-Null
        git init $dir | Out-Null
        git -C $dir config core.autocrlf false
        git -C $dir config core.eol lf
        git -C $dir remote add origin $url
        if ($meta['Sparse'] -and $meta['Sparse'] -is [array]) {
            git -C $dir config core.sparseCheckout true
            $spLines = @($meta['Sparse'] | ForEach-Object { '/' + $_.TrimStart('/') + '/' })
            Set-Content "${dir}/.git/info/sparse-checkout" $spLines -Encoding ascii
            git -C $dir -c http.lowSpeedLimit=1024 -c http.lowSpeedTime=30 fetch --depth 1 --filter=blob:none --no-tags origin $ref 2>&1 | Out-Null
            if ($LASTEXITCODE) { throw "git sparse fetch failed for $url ($ref)" }
            $resolved = (git -C $dir rev-parse FETCH_HEAD).Trim()
            $env:GIT_LFS_SKIP_SMUDGE = '1'
            git -C $dir -c core.autocrlf=false checkout --detach --force $resolved 2>&1 | Out-Null
            if ($LASTEXITCODE) { throw "git sparse checkout failed in $dir" }
            return $resolved
        }
        git -C $dir -c http.lowSpeedLimit=1024 -c http.lowSpeedTime=60 fetch --depth 1 --no-tags origin $ref 2>&1 | Out-Null
        if ($LASTEXITCODE -and $url -match 'github\.com' -and !$meta['Submodules']) { return (enter_codeload_tree $dir $url $ref) }
        if ($LASTEXITCODE) {
            git -C $dir fetch --no-tags origin $ref 2>&1 | Out-Host
            if ($LASTEXITCODE) { throw "git fetch failed for $url ($ref)" }
        }
        $resolved = (git -C $dir rev-parse FETCH_HEAD).Trim()
        git -C $dir -c core.autocrlf=false checkout --detach --force $resolved 2>&1 | Out-Host
        if ($LASTEXITCODE) { throw "git checkout failed in ${dir}" }
    }
    if ($meta['Unshallow']) {
        git -C $dir fetch --unshallow origin 2>&1 | Out-Null
        git -C $dir -c core.autocrlf=false checkout --detach --force $resolved 2>&1 | Out-Null
    }
    $subs = $meta['Submodules']
    if ($subs) {
        if ($subs -is [bool]) {
            git -C $dir -c core.autocrlf=false submodule update --init --force --recursive 2>&1 | Out-Host
            if ($LASTEXITCODE) { git -C $dir -c core.autocrlf=false submodule update --init --force --recursive 2>&1 | Out-Host }
        } else {
            git -C $dir -c core.autocrlf=false submodule update --init --depth 1 -- @subs 2>&1 | Out-Host
            if ($LASTEXITCODE) { git -C $dir -c core.autocrlf=false submodule update --init -- @subs 2>&1 | Out-Host }
        }
        if ($LASTEXITCODE) { throw "submodule update failed in $dir" }
    }
    return $resolved
}

function ensure_tarb_tree($dir, $url, $strip) {
    $marker = "$dir/.tar-src-url"
    if ((Test-Path $dir) -and (Test-Path $marker) -and (Get-Content -Raw $marker) -eq $url -and !$script:UPDATE) { return }
    New-Item -ItemType Directory -Force $CACHE | Out-Null
    $leaf = Split-Path -Leaf $url
    if ($leaf -notmatch '\.(tar\.(gz|xz|bz2)|tgz)$') { $leaf += '.tar.gz' }
    $file = "$CACHE/dl/$leaf"
    New-Item -ItemType Directory -Force "$CACHE/dl" | Out-Null
    fetch_file $url $file
    $tmp = "$dir.unpack"
    Remove-Item -Recurse -Force -ErrorAction Ignore $tmp
    New-Item -ItemType Directory -Force $tmp | Out-Null
    & "$env:SystemRoot/System32/tar.exe" -xf $file -C $tmp
    if ($LASTEXITCODE) { throw "tar extract failed: $file" }
    Remove-Item -Recurse -Force -ErrorAction Ignore $dir
    if ($strip -and (Test-Path "$tmp/$strip")) {
        Move-Item "$tmp/$strip" $dir
    } else {
        $sub = Get-ChildItem $tmp -Directory | Select-Object -First 1
        if ($sub) { Move-Item $sub.FullName $dir } else { throw "no directory found in tarball $file" }
    }
    Remove-Item -Recurse -Force -ErrorAction Ignore $tmp
    Set-Content -NoNewline $marker -Value $url -Encoding ascii
}

function enter_src($name) {
    $pin = $PINS[$name]
    if (!$pin) { throw "no pin entry for $name" }
    $dir = "${SRC}/${name}"
    if ($pin['Repo']) {
        $lock = "${dir}.fetch.lock"
        $fs = $null
        for ($i = 0; $i -lt 600; $i++) {
            try {
                $fs = [IO.File]::Open($lock, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
                break
            } catch { Start-Sleep -Milliseconds 500 }
        }
        try {
            Remove-Item -Force -ErrorAction Ignore "$dir/.git/index.lock"
            ensure_git_tree $dir $pin['Repo'] $pin['Commit'] $pin
        } finally {
            if ($fs) { $fs.Close(); $fs.Dispose() }
        }
    } elseif ($pin['Url']) {
        ensure_tarb_tree $dir $pin['Url'] $pin['Strip']
    } else {
        throw "pin $name needs Repo or Url"
    }
    $script:SRC_DIR = $dir
}

function patch_apply($dir, $file, [switch]$AllowFail) {
    if (!(Test-Path $file)) { return $false }
    $PSNativeCommandUseErrorActionPreference = $false
    if (!(Test-Path "$dir/.git")) {
        try { shrn "cd $(posix_path $dir) && patch -p1 --forward --batch --fuzz=3 < $(posix_path $file)"; return $true } catch {
            if ($AllowFail) { Write-Warning "Patch did not apply cleanly: $file"; return $false }
            throw
        }
    }
    git -C $dir apply --whitespace=nowarn $file 2>&1 | Out-Null
    if (!$LASTEXITCODE) { return $true }
    git -C $dir checkout -- . 2>&1 | Out-Null
    $ok = $true
    try {
        shrn "cd $(posix_path $dir) && patch -p1 --forward --batch --fuzz=3 < $(posix_path $file)"
    } catch {
        $ok = $false
    }
    if (!$ok) {
        git -C $dir checkout -- . 2>&1 | Out-Null
        git -C $dir clean -fdq 2>&1 | Out-Null
        if ($AllowFail) {
            Write-Warning "Patch did not apply cleanly; continuing without it: $file"
            return $false
        }
        throw "Patch failed: $file"
    }
    return $true
}

function cm {
    $common = @(
        '-DCMAKE_BUILD_TYPE=Release',
        "-DCMAKE_C_COMPILER=$LLVM_DIR/bin/clang.exe",
        "-DCMAKE_CXX_COMPILER=$LLVM_DIR/bin/clang++.exe",
        '-DCMAKE_C_COMPILER_TARGET=x86_64-pc-windows-msvc',
        '-DCMAKE_CXX_COMPILER_TARGET=x86_64-pc-windows-msvc',
        "-DCMAKE_AR=$LLVM_DIR/bin/llvm-ar.exe",
        "-DCMAKE_RANLIB=$LLVM_DIR/bin/llvm-ranlib.exe",
        "-DCMAKE_LINKER=$LLVM_DIR/bin/lld-link.exe",
        "-DCMAKE_NM=$LLVM_DIR/bin/llvm-nm.exe",
        "-DCMAKE_RC_COMPILER=$LLVM_DIR/bin/llvm-rc.exe",
        "-DCMAKE_MT=$LLVM_DIR/bin/llvm-mt.exe",
        "-DPython3_EXECUTABLE=${OPT}/python/python.exe",
        "-DPYTHON_EXECUTABLE=${OPT}/python/python.exe",
        "-DCMAKE_MAKE_PROGRAM=${OPT}/ninja/ninja.exe",
        "-DCMAKE_INSTALL_PREFIX=${PREFIX}",
        '-DCMAKE_INSTALL_LIBDIR=lib',
        '-DCMAKE_INSTALL_BINDIR=bin',
        '-DCMAKE_INSTALL_INCLUDEDIR=include',
        "-DCMAKE_PREFIX_PATH=${PREFIX}",
        '-DCMAKE_POLICY_DEFAULT_CMP0091=NEW',
        '-DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded',
        '-DBUILD_SHARED_LIBS=OFF',
        '-DCMAKE_DEBUG_POSTFIX=',
        '-DCMAKE_POLICY_VERSION_MINIMUM=3.5',
        '-DCMAKE_POSITION_INDEPENDENT_CODE=OFF',
        '-DCMAKE_CXX_SCAN_FOR_MODULES=OFF',
        '-DCMAKE_CXX_STANDARD=17',
        "-DCMAKE_C_FLAGS=${env:COMMON_CFLAGS}",
        "-DCMAKE_CXX_FLAGS=${env:COMMON_CFLAGS} -std=c++17 -Wno-c++14-extensions -Wno-c++11-extensions",
        '-DCMAKE_C_FLAGS_RELEASE=-O3 -DNDEBUG',
        '-DCMAKE_CXX_FLAGS_RELEASE=-O3 -DNDEBUG',
        "-DCMAKE_EXE_LINKER_FLAGS=-L${PREFIX}/lib -fuse-ld=lld -fms-runtime-lib=static $(lto_flag)",
        "-DCMAKE_SHARED_LINKER_FLAGS=-fuse-ld=lld -fms-runtime-lib=static $(lto_flag)",
        "-DCMAKE_MODULE_LINKER_FLAGS=-fuse-ld=lld -fms-runtime-lib=static $(lto_flag)"
    )
    $a = @('-G', 'Ninja') + $common + $args
    & cmake @a
    if ($LASTEXITCODE) { die "cmake configure failed" }
}

function cm_build($bld, [string[]]$targets = @('install'), [string[]]$extra = @()) {
    $t = @()
    if ($targets.Count) { $t = @('--target') + $targets }
    & cmake --build $bld --parallel $script:INNER_JOBS @t -- @extra
    if ($LASTEXITCODE) { die "cmake build failed in $bld" }
}

function cm_fresh($src, $bld, [string[]]$opts, [string[]]$targets = @('install')) {
    Remove-Item -Recurse -Force -ErrorAction Ignore $bld
    cm -S $src -B $bld @opts
    # build only the install target so uninstalled test/exe targets are skipped
    if ($targets.Count -eq 1 -and $targets[0] -eq 'install') {
        & "${OPT}/cmake/bin/cmake.exe" --build $bld --target install --parallel $script:INNER_JOBS
        if ($LASTEXITCODE) { die "cmake install failed in $bld" }
    } else {
        cm_build $bld $targets
    }
}

function ms($src, $bld, [string[]]$opts, [string[]]$extraTargets = @()) {
    Remove-Item -Recurse -Force -ErrorAction Ignore $bld
    $common = @(
        '--prefix', $PREFIX, '--libdir', 'lib', '--bindir', 'bin', '--includedir', 'include',
        '--buildtype', 'release', '--default-library', 'static', '-Db_vscrt=mt',
        '--wrap-mode=nodownload', '--backend=ninja'
    )
    if (!(Test-Path "${OPT}/tools-bin/windres.exe")) { Copy-Item "$LLVM_DIR/bin/llvm-rc.exe" "${OPT}/tools-bin/windres.exe" -Force }
    # frozen meson python ignores PYTHONPATH; point meson at staged python
    $nf = "${ROOT}/.meson-native-${PID}.ini"
    [IO.File]::WriteAllText($nf, "[binaries]`npython = '$($OPT.Replace('\', '/'))/python/python.exe'`n", [Text.UTF8Encoding]::new($false))
    try {
        & meson setup $bld $src --native-file $nf @common @opts *> (Join-Path $LOGS "meson_${PID}_$(Split-Path $src -Leaf).log")
        if ($LASTEXITCODE) { Get-Content (Join-Path $LOGS "meson_${PID}_$(Split-Path $src -Leaf).log") -Tail 60 | Out-Host; die "meson setup failed in $src" }
        $tg = @('install') + $extraTargets
        & "${OPT}/ninja/ninja.exe" -C $bld -j $script:INNER_JOBS @tg
        if ($LASTEXITCODE) { die "ninja install failed in $bld" }
    } finally {
        Remove-Item -Force -ErrorAction Ignore $nf
    }
}

function at($src, [string]$bdir, [string[]]$conf, [switch]$Autoreconf, [string]$preCmd = '', [string]$makeCmd = '', [string]$installCmd = 'make install', [string]$cfgRel = 'configure', [switch]$NoBuildFlag) {
    $cfgPath = Join-Path $src $cfgRel
    $hasGenerated = Test-Path $cfgPath
    if ($Autoreconf -or !$hasGenerated) {
            # stage gettext/iconv m4 macros locally for aclocal
        $acDir = Join-Path $MSYS 'usr/share/aclocal'
        $gtData = posix_path (Join-Path $MSYS 'usr/share/gettext')
        $pre = "mkdir -p m4 build-aux && cp -f $(posix_path $acDir)/*.m4 m4/ 2>/dev/null || true`nif [ -d po ] && [ -d '$gtData/po' ]; then for f in '$gtData'/po/*; do b=`${f##*/}; [ `"`$b`" = Makevars.template ] && continue; [ -e `"po/`$b`" ] || cp -f `"`$f`" `"po/`$b`"; done; fi`nif [ -f '$gtData/config.rpath' ]; then cp -f '$gtData/config.rpath' build-aux/config.rpath; fi"
        $ac = (get_msys_env) + "`ncd $(posix_path $src)`n$pre`nautoreconf -fi -I m4"
        shrn $ac
    }
    $allConf = if ($NoBuildFlag) { @("--host=x86_64-w64-mingw32") } else { @("--build=x86_64-w64-mingw32", "--host=x86_64-w64-mingw32") }
    $allConf += $conf
    # refresh old config.guess/config.sub for x86_64-w64-mingw32
    $misc = Get-ChildItem (Join-Path $MSYS 'usr/share') -Recurse -Filter 'config.sub' -File -ErrorAction SilentlyContinue | Where-Object { $_.FullName -match 'autoconf|automake' } | Select-Object -First 1 -ExpandProperty DirectoryName
    if ($misc -and (Test-Path "$misc/config.sub")) {
        Get-ChildItem $src -Recurse -Filter 'config.sub' -File -ErrorAction SilentlyContinue | ForEach-Object {
            Copy-Item "$misc/config.sub" $_.FullName -Force
        }
        Get-ChildItem $src -Recurse -Filter 'config.guess' -File -ErrorAction SilentlyContinue | ForEach-Object {
            Copy-Item "$misc/config.guess" $_.FullName -Force
        }
    }
    $bd = if ($bdir) { Join-Path $src $bdir } else { $src }
    if ($bdir) {
        New-Item -ItemType Directory -Force $bd | Out-Null
    }
    # prevent make from regenerating autotools files on tarball mtime skew
    $noRegen = 'AUTOCONF=: AUTOHEADER=: AUTOMAKE=: ACLOCAL=: AUTORECONF=: LIBTOOLIZE=: M4=:'
    $mc = if ($makeCmd) { $makeCmd } else { "make -j$($script:INNER_JOBS) $noRegen" }
    $ic = $installCmd -replace '^make ', "make $noRegen "
    $argLine = ($allConf.ForEach{ shq $_ }) -join ' '
    $cfgPosix = posix_path $cfgPath
    $lines = @(
        'set -e',
        (get_msys_env),
        "cd $(posix_path $bd)",
        $(if ($preCmd) { $preCmd } else { '' }),
        "$(shq $cfgPosix) $argLine",
        $mc,
        $(if ($ic) { $ic } else { '' })
    ) | Where-Object { $_ -ne '' }
    shrn ($lines -join "`n")
}

function Write-Pc($name, $desc, $ver, $libs, $cflags = '', $requires = '', $url = '') {
    $pdir = "${PREFIX}/lib/pkgconfig"
    New-Item -ItemType Directory -Force $pdir | Out-Null
    $lines = @(
        "prefix=$PREFIX",
        'exec_prefix=${prefix}',
        'libdir=${exec_prefix}/lib',
        'includedir=${prefix}/include',
        '',
        "Name: $name"
    )
    if ($desc) { $lines += "Description: $desc" }
    if ($url) { $lines += "URL: $url" }
    if ($ver) { $lines += "Version: $ver" }
    if ($requires) { $lines += "Requires: $requires" }
    $lines += "Libs: $libs"
    $lines += "Cflags: $cflags"
    [IO.File]::WriteAllLines((Join-Path $pdir "$name.pc"), $lines, [Text.UTF8Encoding]::new($false))
}

function Set-LibCopy($srcLib, $dstName) {
    if (!$srcLib -or !(Test-Path $srcLib)) { throw "expected library missing: $srcLib" }
    $dst = "${PREFIX}/lib/${dstName}"
    if ([IO.Path]::GetFullPath($srcLib) -ne [IO.Path]::GetFullPath($dst)) {
        Copy-Item $srcLib $dst -Force
    }
}

function Copy-LibAlias([string[]]$bases, $dest) {
    $files = Get-ChildItem "${PREFIX}/lib" -File -ErrorAction Ignore | Where-Object { $_.Extension -in '.lib', '.a' -and $_.Name -notlike '*.dll.a' }
    foreach ($b in $bases) {
        $hit = $files | Where-Object BaseName -EQ $b | Sort-Object { $_.Extension -ne '.lib' } | Select-Object -First 1
        if ($hit) { Set-LibCopy $hit.FullName $dest; return }
    }
    foreach ($b in $bases) {
        $hit = $files | Where-Object { $_.BaseName -like "*${b}*" } | Sort-Object { $_.Extension -ne '.lib' }, Length -Descending | Select-Object -First 1
        if ($hit) { Set-LibCopy $hit.FullName $dest; return }
    }
    throw "no static lib matching $($bases -join ', ') found in ${PREFIX}/lib for ${dest}"
}

function Sync-LibNames {
    foreach ($f in Get-ChildItem "${PREFIX}/lib" -Filter 'lib*.a' -File -ErrorAction Ignore) {
        if ($f.Name -like '*.dll.a') { continue }
        $short = $f.Name.Substring(3, $f.Name.Length - 5)
        $dst = "${PREFIX}/lib/${short}.lib"
        if (!(Test-Path $dst) -or $f.LastWriteTimeUtc -gt (Get-Item $dst).LastWriteTimeUtc) { Copy-Item $f.FullName $dst -Force }
    }
    # map libfoo.lib -> foo.lib as well
    foreach ($f in Get-ChildItem "${PREFIX}/lib" -Filter 'lib*.lib' -File -ErrorAction Ignore) {
        $base = $f.BaseName.Substring(3)
        if ($base -in 'cmt', 'cpmt', 'concrt', 'vcruntime', 'oldnames') { continue }
        $dst = "${PREFIX}/lib/${base}.lib"
        if (!(Test-Path $dst) -or $f.LastWriteTimeUtc -gt (Get-Item $dst).LastWriteTimeUtc) { Copy-Item $f.FullName $dst -Force }
    }
    Get-ChildItem "${PREFIX}/lib" -Filter '*.dll.a' -File -ErrorAction Ignore | Remove-Item -Force
}

function Finish-Stage {
    $cutoff = (Get-Date).AddHours(-1)
    foreach ($pc in Get-ChildItem "${PREFIX}/lib/pkgconfig" -Filter '*.pc' -File -ErrorAction Ignore) {
        if ($pc.LastWriteTime -lt $cutoff) { continue }
        try {
        $rawText = [IO.File]::ReadAllText($pc.FullName) -replace '\\\r?\n\s*', ' '
        $lines = @($rawText -split '\r?\n' | Where-Object { $_ -notmatch '^\s*$' })
        $vars = [ordered]@{}
        $fields = [ordered]@{}
        foreach ($l in $lines) {
            if ($l -match '^([A-Za-z_][A-Za-z0-9_]*)=(.*)$') {
                $vars[$Matches[1]] = $Matches[2]
            } elseif ($l -match '^([A-Za-z._]+):\s*(.*)$' -and $Matches[1] -notin 'prefix', 'exec_prefix', 'libdir', 'includedir') {
                $k = $Matches[1]; $v = $Matches[2].Trim()
                if ($k -in 'Name', 'Description', 'Version', 'URL') { $fields[$k] = $v }
                else { if (!$fields.Contains($k)) { $fields[$k] = '' }; $fields[$k] = ($fields[$k] + ' ' + $v).Trim() }
            }
        }
        if (!$fields.Contains('Version') -or !$fields['Version']) { $fields['Version'] = '1.0.0' }
        $outLines = @()
        foreach ($k in $vars.Keys) { $outLines += "${k}=$($vars[$k])" }
        $outLines += ''
        foreach ($k in $fields.Keys) { $outLines += "${k}: $($fields[$k])" }
        [IO.File]::WriteAllLines($pc.FullName, $outLines, [Text.UTF8Encoding]::new($false))
        } catch {}
    }
    Get-ChildItem "${PREFIX}/lib" -Filter '*.la' -Recurse -File -ErrorAction Ignore | Remove-Item -Force -ErrorAction Ignore
    Sync-LibNames
    if (Test-Path "${PREFIX}/bin") {
        Get-ChildItem "${PREFIX}/bin" -File -ErrorAction Ignore | Where-Object Extension -in '.exe', '.dll', '.pdb' | Remove-Item -Force -ErrorAction Ignore
    }
}

function Normalize-PcFile($path) {
    $lines = Get-Content $path
    $privDefs = @()
    foreach ($l in $lines) {
        if ($l -match '^Cflags\.private:') {
            $privDefs += ([regex]::Matches($l, '-D[A-Za-z0-9_]+') | ForEach-Object { $_.Value })
        }
    }
    $out = @()
    foreach ($line in $lines) {
        if ($line -match '^prefix=') { $out += "prefix=${PREFIX}"; continue }
        if ($line -match '^exec_prefix=') { $out += 'exec_prefix=${prefix}'; continue }
        if ($line -match '^libdir=') { $out += 'libdir=${prefix}/lib'; continue }
        if ($line -match '^includedir=') { $out += 'includedir=${prefix}/include'; continue }
        if ($line -match '^sysconfdir=') { $out += 'sysconfdir=${prefix}/etc'; continue }
        if ($line -match '^localstatedir=') { $out += 'localstatedir=${prefix}/var'; continue }
        if ($line -match '^confdir=') { $out += 'confdir=${sysconfdir}/fonts'; continue }
        if ($line -match '^Cflags\.private:') { continue }
        if ($line -match '^(Libs|Libs\.private|Requires|Requires\.private|Cflags):') {
            $key = $Matches[1]
            $val = $line.Substring($line.IndexOf(':') + 1)
            $val = $val -replace '-l:lib([^\s]+)\.a', '-l$1'
            $tokens = $val -split '\s+' | Where-Object { $_ -ne '' }
            $keep = @()
            foreach ($t in $tokens) {
                if ($t -match '^([A-Za-z0-9_+-]+)\.lib$') { $t = "-l$($Matches[1])" }
                if ($t -match '^-L[A-Za-z]:/.*/lib(?:64)?$') { $t = '-L${libdir}' }
                if ($t -match '^-I[A-Za-z]:/.*/include(.*)$') { $t = "-I`${includedir}$($Matches[1])" }
                if ($t -like '-Wl,*' -or $t -in '-mwindows', '-mthreads', '-mno-cygwin', '-mno-ms-bitfields', '-pthread', '-static', '-shared') { continue }
                if ($t -in '-lmingw32', '-lmingwex', '-lmsvcrt', '-lmoldname', '-lwinpthread', '-lpthreadGC', '-lpthreadGC2', '-lpthread', '-lgomp', '-lm', '-ldl', '-lrt') { continue }
                if ($t -in '-lstdc++', '-lc++', '-lc++abi', '-lstdc++exp', '-l:libstdc++.a') { continue }
                if ($t -like '-lmingw*') { continue }
                $keep += $t
            }
            if ($key -eq 'Cflags') {
                foreach ($d in $privDefs) { if ($keep -notcontains $d) { $keep += $d } }
            }
            $j = $keep -join ' '
            $out += "${key}: $j".TrimEnd()
            continue
        }
        $out += $line
    }
    [IO.File]::WriteAllLines($path, $out, [Text.UTF8Encoding]::new($false))
}

function Finish-PrefixAll {
    Get-ChildItem $PREFIX -Filter '*.la' -Recurse -File -ErrorAction Ignore | Remove-Item -Force
    Sync-LibNames
    New-Item -ItemType Directory -Force "${PREFIX}/lib/pkgconfig" | Out-Null
    foreach ($pc in Get-ChildItem "${PREFIX}/lib/pkgconfig" -Filter '*.pc' -File -ErrorAction Ignore) {
        $raw = Get-Content -Raw $pc.FullName
        $raw = $raw -replace '-lstdc\+\+|-lc\+\+|-lc\+\+abi', '-lcpmt -lconcrt'
        [IO.File]::WriteAllText($pc.FullName, $raw, [Text.UTF8Encoding]::new($false))
        Normalize-PcFile $pc.FullName
    }
    foreach ($d in 'etc', 'var', 'share/man', 'share/doc', 'share/info', 'share/locale') {
        Remove-Item -Recurse -Force -ErrorAction Ignore "${PREFIX}/${d}"
    }
}
