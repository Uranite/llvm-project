$script:TOOLS = [ordered]@{
    zstd         = 'https://github.com/facebook/zstd/releases/download/v{0}/zstd-v{0}-win64.zip', '', '^[^/]+/(.+)$'
    llvm         = 'https://github.com/llvm/llvm-project/releases/download/llvmorg-{0}/clang+llvm-{0}-x86_64-pc-windows-msvc.tar.zst', 'bin'
    nasm         = 'https://www.nasm.us/pub/nasm/releasebuilds/{0}/win64/nasm-{0}-win64.zip', '', '^[^/]+/(.+)$'
    cmake        = 'https://github.com/Kitware/CMake/releases/download/v{0}/cmake-{0}-windows-x86_64.zip', 'bin', '^[^/]+/(.+)$'
    ninja        = 'https://github.com/ninja-build/ninja/releases/download/v{0}/ninja-win.zip', '', '(.+)'
    meson        = 'https://github.com/mesonbuild/meson/releases/download/{0}/meson-{0}-64.msi', 'bin'
    pkgconf      = 'https://github.com/pkgconf/pkgconf/releases/download/pkgconf-{0}/pkgconf-x64-{0}.msi', 'bin', '', '3.0.11'
    python       = 'https://www.python.org/ftp/python/{0}/python-{0}-embed-amd64.zip', '', '(.+)', '3.15.3'
    rustup       = 'https://static.rust-lang.org/rustup/archive/{0}/x86_64-pc-windows-msvc/rustup-init.exe', ''
}
$script:LLVM_EXES = -split 'clang clang++ lld-link llvm-ar llvm-lib llvm-nm llvm-ranlib llvm-strip llvm-rc llvm-mt llvm-profdata llvm-strings llvm-objcopy llvm-objdump llvm-dlltool llvm-readobj llvm-link opt'
$script:MSYS_PKGS = @(
    'make-4.4.1-3-x86_64.pkg.tar.zst',
    'm4-1.4.21-1-x86_64.pkg.tar.zst',
    'autoconf2.73-2.73-1-any.pkg.tar.zst',
    'autoconf-wrapper-20261107-1-any.pkg.tar.zst',
    'automake1.18-1.18.1-2-any.pkg.tar.zst',
    'automake-wrapper-20261107-1-any.pkg.tar.zst',
    'libtool-2.6.2-2-x86_64.pkg.tar.zst',
    'autoconf-archive-2026.11.11-1-any.pkg.tar.zst',
    'pkgconf-3.0.11-1-x86_64.pkg.tar.zst',
    'gperf-3.3-1-x86_64.pkg.tar.zst'
)

function lto_flag { if ($env:FFMPEG_CLANGBUILDS_LTO) { "-flto=$($env:FFMPEG_CLANGBUILDS_LTO)" } else { '-flto=full' } }

function latest($name) {
    $url, $null, $null, $fixed = $script:TOOLS[$name]
    if ($fixed) { return $fixed }
    $verPat = if ($name -eq 'llvm') { '(\d+(?:\.\d+)+(?:-[0-9A-Za-z.]+)?)' } else { '(\d+(?:\.\d+)+)' }
    $list = switch -Regex ($url) {
        'github\.com/([^/]+/[^/]+)/releases/download/([^/]+)/' {
            $repo = "https://github.com/$($Matches[1])/releases"
            $tag = [regex]::Escape($Matches[2]).Replace('\{0}', $verPat)
            $body = (curl -fsSL "$repo/latest" 2>$null) + "`n" + (curl -fsSL "${repo}.atom" 2>$null)
            [regex]::Matches($body, "/releases/tag/${tag}(?=[`"\s])").ForEach{ $_.Groups[1].Value }
        }
        'nasm\.us' { [regex]::Matches("$(curl -fsSL ($url -replace '\{0}/.*'))", 'href="(\d+(?:\.\d+)+)/"').ForEach{ $_.Groups[1].Value } }
        'rust-lang\.org' { [regex]::Match("$(curl -fsSL https://static.rust-lang.org/rustup/release-stable.toml)", "(?<!-)version = '([\d.]+)'").Groups[1].Value }
    }
    $sorted = $list | Select-Object -Unique | Sort-Object -Descending @(
        { [version]($_ -replace '-.*$', '') },
        { if ($_ -match '-') { 0 } else { 1 } },
        { if ($_ -match '-.*?(\d+)$') { [int]$Matches[1] } else { 0 } },
        { $_ }
    )
    foreach ($v in $sorted) {
        & { $PSNativeCommandUseErrorActionPreference = $false; curl -fsIL ($url -f $v) > $null 2>&1 }
        if (!$LASTEXITCODE) { return $v }
    }
    if ($name -eq 'llvm') {
        # llvm sometimes omits x86_64 windows archives on point/pre releases
        foreach ($rel in (curl -fsSL 'https://api.github.com/repos/llvm/llvm-project/releases?per_page=30' | ConvertFrom-Json)) {
            if ($rel.draft -or $rel.tag_name -notmatch '^llvmorg-(\d+\.\d+\.\d+(?:-[0-9A-Za-z.]+)?)$') { continue }
            $v = $Matches[1]
            & { $PSNativeCommandUseErrorActionPreference = $false; curl -fsIL ($url -f $v) > $null 2>&1 }
            if (!$LASTEXITCODE) { return $v }
        }
    }
    throw "${name}: no downloadable version found"
}

function unzip($zip, $dest, $re) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $z = [IO.Compression.ZipFile]::OpenRead($zip)
    try {
        foreach ($e in $z.Entries) {
            if ($e.Name -and $e.FullName -match $re) {
                # $Matches is scope-local inside ForEach-Object/Where-Object; match inline in if
                $rel = $Matches[1]
                $out = Join-Path $dest $rel
                $null = [IO.Directory]::CreateDirectory((Split-Path $out))
                [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $out, $true)
            }
        }
    } finally {
        $z.Dispose()
    }
}

$script:GIT_USR = $null
$script:GIT_CMD_DIR = $null

function get_git_usr {
    if ($script:GIT_USR -and (Test-Path "$($script:GIT_USR)/bin/sh.exe")) { return $script:GIT_USR }
    if (!(Get-Command git -ErrorAction Ignore) -and !(Test-Path 'C:\Program Files\Git\cmd\git.exe') -and !(Test-Path "$env:LOCALAPPDATA\Programs\Git\cmd\git.exe")) {
        & { $PSNativeCommandUseErrorActionPreference = $false; winget install -e --id Git.Git --accept-source-agreements --accept-package-agreements }
        $env:PATH = [Environment]::GetEnvironmentVariable('PATH', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('PATH', 'User')
    }
    $gitApp = Get-Command git -CommandType Application -ErrorAction Ignore | Where-Object Source -like '*Git*' | Select-Object -First 1
    $gitExe = if ($gitApp) { $gitApp.Source } else { $null }
    if (!$gitExe) {
        foreach ($cand in @('C:\Program Files\Git\cmd\git.exe', "$env:LOCALAPPDATA\Programs\Git\cmd\git.exe")) {
            if (Test-Path $cand) { $gitExe = $cand; break }
        }
    }
    if (!$gitExe) { throw "git not found on machine" }
    $gitCmdDir = Split-Path $gitExe -Parent
    if (($env:PATH -split ';') -notcontains $gitCmdDir) { $env:PATH += ';' + $gitCmdDir }
    $gitRoot = Split-Path $gitCmdDir -Parent
    $usr = Join-Path $gitRoot 'usr'
    if (!(Test-Path "$usr/bin/sh.exe")) { throw "Git for Windows usr/bin not found under $gitRoot" }
    $script:GIT_USR = $usr.Replace('\', '/')
    $script:GIT_CMD_DIR = $gitCmdDir.Replace('\', '/')
    return $script:GIT_USR
}

function expand_pkg($pkg, $dest, [string[]]$extra = @()) {
    $tar = "$dest/pkg.tar"
    & "${OPT}/zstd/zstd.exe" -q -f -d $pkg -o $tar
    & "$env:SystemRoot/System32/tar.exe" -xf $tar -C $dest --exclude='./.PKGINFO' @extra
    Remove-Item $tar -Force -ErrorAction Ignore
}

function stage($name, $new, $fill) {
    $dir = "${OPT}/${name}"
    if ((Test-Path $dir) -and !$script:UPDATE) {
        if ($name -ne 'llvm' -or -not ($script:LLVM_EXES | Where-Object { !(Test-Path "${dir}/bin/${_}.exe") })) { return }
    }
    $ver = & $new
    if ((Test-Path $dir) -and (Test-Path "${dir}/.version") -and (Get-Content "${dir}/.version") -eq $ver -and !$script:UPDATE) { return }
    loginf b "Fetching ${name} ${ver}"
    Remove-Item -Recurse -Force -ErrorAction Ignore "${dir}.part"
    $null = New-Item -ItemType Directory -Force "${dir}.part"
    & $fill "${dir}.part" $ver
    $ver | Set-Content -NoNewline "${dir}.part/.version"
    Remove-Item -Recurse -Force -ErrorAction Ignore $dir
    Move-Item "${dir}.part" $dir
}

function find_perl {
    $cands = @()
    if ($script:PERL_EXE -and (Test-Path $script:PERL_EXE)) { return $script:PERL_EXE }
    if (Test-Path "${OPT}/perl/perl/bin/perl.exe") { $cands += "${OPT}/perl/perl/bin/perl.exe" }
    $sysPerl = Get-Command perl -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    if ($sysPerl) { $cands += $sysPerl.Source }
    foreach ($p in $cands) {
        # probe with ONLY this perl's own lib path (avoid MSYS/Git perl pollution from inherited PERL5LIB/@INC)
        $libDir = Join-Path (Split-Path (Split-Path $p -Parent) -Parent) 'perl/lib'
        if (!(Test-Path $libDir)) { $libDir = Join-Path (Split-Path $p -Parent) '../lib' }
        $libDir = (Resolve-Path $libDir -ErrorAction SilentlyContinue).Path
        $oldPl = $env:PERL5LIB; $oldLh = $env:LOCAL_LIB
        Remove-Item Env:PERL5LIB, Env:PERL5OPT, Env:LOCAL_LIB -ErrorAction Ignore
        try {
            $out = if ($libDir) { & $p "-I$libDir" '-MLocale::Maketext::Simple' -e 1 2>&1 } else { & $p '-MLocale::Maketext::Simple' -e 1 2>&1 }
            $out | Out-Null
            if (!$LASTEXITCODE) { $script:PERL_EXE = $p; return $p }
        } finally {
            $env:PERL5LIB = $oldPl; $env:LOCAL_LIB = $oldLh
        }
    }
    return $null
}

function install_deps {
    New-Item -ItemType Directory -Force $OPT | Out-Null
    if ((Test-Path "${OPT}/meson/bin/meson.exe") -and !(Test-Path "${OPT}/meson/bin/_internal")) {
        Remove-Item -Recurse -Force "${OPT}/meson"
    }
    # zstd first so llvm .tar.zst can be unpacked
    stage 'zstd' { latest 'zstd' } {
        param($d, $ver)
        $f = "${d}/zstd.zip"
        curl -fsSL "https://github.com/facebook/zstd/releases/download/v${ver}/zstd-v${ver}-win64.zip" -o $f
        if ($LASTEXITCODE) { throw "zstd download failed ($LASTEXITCODE)" }
        unzip $f $d '^[^/]+/(zstd\.exe|zstd\.dll|libzstd\.dll)$'
        Remove-Item $f
    }
    if ($script:OPTS.llvm) {
        if (!(Test-Path "$script:LLVM_DIR/bin/clang.exe") -or !(Test-Path "$script:LLVM_DIR/bin/llvm-lib.exe")) {
            throw "custom --llvm directory is missing clang.exe or llvm-lib.exe: $script:LLVM_DIR"
        }
    }
    foreach ($i in $script:TOOLS.Keys) {
        if ($i -eq 'zstd' -or ($i -eq 'llvm' -and $script:OPTS.llvm)) { continue }
        stage $i { latest $i } {
            param($d, $ver)
            $url, $null, $re, $null = $script:TOOLS[$i]
            $url = $url -f $ver
            $file = "${d}/$(Split-Path -Leaf $url)"
            curl -fsSL $url -o $file
            if ($LASTEXITCODE) { throw "${i} download failed: $url" }
            switch -Regex ($url) {
                '\.zip$' { unzip $file $d $re }
                '\.tar\.zst$' {
                    $top = (Split-Path -Leaf $url) -replace '\.tar\.zst$'
                    $take = $script:LLVM_EXES.ForEach{ "${top}/bin/${_}.exe" }
                    $tar = "${d}/llvm.tar"
                    & "${OPT}/zstd/zstd.exe" -q -f -d --long=30 --memory=1024MB $file -o $tar
                    if ($LASTEXITCODE) { throw "${i} zstd decompress failed ($LASTEXITCODE)" }
                    & "$env:SystemRoot/System32/tar.exe" -xf $tar -C $d --strip-components 1 $take "${top}/lib/clang"
                    if ($LASTEXITCODE) { throw "${i} tar extract failed ($LASTEXITCODE)" }
                    Remove-Item $tar -Force
                }
                '\.msi$' {
                    $msi = Start-Process msiexec -ArgumentList "/a `"$($file.Replace('/', '\'))`" /qn TARGETDIR=`"$("${d}/msi".Replace('/', '\'))`"" -Wait -PassThru
                    if ($msi.ExitCode) { throw "msiexec: $($msi.ExitCode)" }
                    if ($i -eq 'pkgconf') {
                        $pk = Get-ChildItem -Recurse "${d}/msi" -Filter 'pkgconf.exe' | Select-Object -First 1
                        $pkc = Get-ChildItem -Recurse "${d}/msi" -Filter 'pkg-config.exe' | Select-Object -First 1
                        New-Item -ItemType Directory -Force "${d}/bin" | Out-Null
                        Copy-Item $pk.FullName "${d}/bin/pkgconf.exe" -Force
                        if ($pkc) { Copy-Item $pkc.FullName "${d}/bin/pkg-config.exe" -Force } else { Copy-Item $pk.FullName "${d}/bin/pkg-config.exe" -Force }
                    } else {
                        # meson.exe is PyInstaller-frozen and needs its sibling _internal folder
                        $mexe = Get-ChildItem -Recurse "${d}/msi" -Filter "${i}.exe" | Select-Object -First 1
                        $parent = $mexe.Directory
                        $parentDir = $parent.FullName
                        # move all contents of parent folder into $d/bin (merge if needed)
                        New-Item -ItemType Directory -Force "${d}/bin" | Out-Null
                        Get-ChildItem $parentDir -Force | Move-Item -Destination "${d}/bin" -Force
                    }
                    Remove-Item -Recurse -Force -ErrorAction Ignore "${d}/msi"
                }
                '\.exe$' {
                    $exeName = if ($i -eq 'rustup') { 'rustup-init.exe' } else { "${i}.exe" }
                    if ((Split-Path -Leaf $file) -ne $exeName) { Move-Item $file "${d}/${exeName}" }
                    $file = $null
                }
            }
            if ($file) { Remove-Item -ErrorAction Ignore $file }
            if ($i -eq 'python') {
                Copy-Item "${d}/python.exe" "${d}/python3.exe" -Force
                # embedded Python's ._pth file disables PYTHONPATH, which Meson projects (e.g. libplacebo) rely on for subproject jinja
                Remove-Item "${d}/python*._pth" -Force -ErrorAction Ignore
            }
            if ($i -eq 'pkgconf') {
                # cmake/meson find 'pkgconf' too; already present next to pkg-config
            }
        }
    }

    if (!(Test-Path "${OPT}/perl/perl/bin/perl.exe")) {
        stage perl {
            $rel = curl -fsSL https://api.github.com/repos/StrawberryPerl/Perl-Dist-Strawberry/releases/latest | ConvertFrom-Json
            $asset = $rel.assets | Where-Object name -like 'strawberry-perl-*-64bit-portable.zip' | Select-Object -First 1
            [regex]::Match($asset.name, 'strawberry-perl-([\d.]+)-64bit-portable').Groups[1].Value
        } {
            param($d, $ver)
            # Strawberry portable zip stores perl/ and c/ at the zip root
            $tag = 'SP_' + ($ver -replace '\.', '') + '_64bit'
            $url = "https://github.com/StrawberryPerl/Perl-Dist-Strawberry/releases/download/${tag}/strawberry-perl-${ver}-64bit-portable.zip"
            & { $PSNativeCommandUseErrorActionPreference = $false; curl -fL --retry 5 --retry-all-errors --speed-limit 2048 --speed-time 20 --connect-timeout 20 -sS $url -o "${d}/perl.zip" }
            if ($LASTEXITCODE) { throw "Strawberry Perl download failed" }
            unzip "${d}/perl.zip" $d '^((?:perl|c)/.+)$'
            Remove-Item "${d}/perl.zip"
        }
    }
    $script:PERL_EXE = find_perl

    stage msvc {
        curl -fsSL https://aka.ms/vs/stable/channel -o "${CACHE}/fc_vs_channel"
        if ($LASTEXITCODE) { throw "VS channel manifest download failed" }
        $url = ((Get-Content -Raw "${CACHE}/fc_vs_channel" | ConvertFrom-Json -AsHashtable).channelItems | Where-Object id -EQ 'Microsoft.VisualStudio.Manifests.VisualStudio').payloads[0].url
        curl -fsSL $url -o "${CACHE}/fc_vs_manifest"
        if ($LASTEXITCODE) { throw "VS package manifest download failed" }
        $script:VSPKGS = (Get-Content -Raw "${CACHE}/fc_vs_manifest" | ConvertFrom-Json -AsHashtable).packages
        Remove-Item "${CACHE}/fc_vs_channel"
        @(($script:VSPKGS | Where-Object id -EQ 'Microsoft.VisualCpp.CRT.Headers').dependencies.Keys)[0] -replace '^Microsoft\.VC\.|\.CRT.*'
    } {
        param($d, $ver)
        foreach ($i in 'CRT.Headers.base', 'CRT.x64.Desktop.base', 'CRT.x64.Store.base', 'Tools.HostX64.TargetX64.base', 'Tools.HostX64.TargetX64.Res.base') {
            $id = "Microsoft.VC.${ver}.${i}"
            $urls = @($script:VSPKGS | Where-Object id -EQ $id | ForEach-Object { $_.payloads | Where-Object fileName -In "${id}.vsix", "${id}.enu.vsix" })
            if (!$urls.Count) { throw "MSVC package not found in manifest: $id" }
            $url = $urls[0].url
            Remove-Item -Force -ErrorAction Ignore "${d}/vsix.zip"
            curl -fsSL $url -o "${d}/vsix.zip"
            if ($LASTEXITCODE) { throw "MSVC package download failed: $id" }
            unzip "${d}/vsix.zip" $d '^Contents/VC/Tools/MSVC/[^/]+/(.+)$'
        }
        Remove-Item "${d}/vsix.zip"
    }
    Remove-Item "${OPT}/python/python*._pth" -Force -ErrorAction Ignore
    $nuget = 'https://api.nuget.org/v3-flatcontainer/microsoft.windows.sdk.cpp'
    stage winsdk {
        (curl -fsSL "${nuget}/index.json" | ConvertFrom-Json).versions -notmatch '-' | Sort-Object { [version]$_ } | Select-Object -Last 1
    } {
        param($d, $ver)
        curl -fsSL "${nuget}/${ver}/microsoft.windows.sdk.cpp.${ver}.nupkg" -o "${d}/nupkg1.zip"
        if ($LASTEXITCODE) { throw "Windows SDK headers download failed ($ver)" }
        unzip "${d}/nupkg1.zip" "${d}/include" '^c/Include/[^/]+/(.+)$'
        curl -fsSL "${nuget}.x64/${ver}/microsoft.windows.sdk.cpp.x64.${ver}.nupkg" -o "${d}/nupkg2.zip"
        if ($LASTEXITCODE) { throw "Windows SDK x64 libs download failed ($ver)" }
        unzip "${d}/nupkg2.zip" "${d}/lib" '^c/((?:ucrt|um)/x64/.+)$'
        Remove-Item "${d}/nupkg1.zip", "${d}/nupkg2.zip"
    }
    $script:MSVC_DIR = "${OPT}/msvc"
    $script:SDK_INC = ("${OPT}/winsdk/include/ucrt", "${OPT}/winsdk/include/um", "${OPT}/winsdk/include/shared", "${OPT}/winsdk/include/winrt") -join ';'
    $script:SDK_LIB = ("${OPT}/winsdk/lib/ucrt/x64", "${OPT}/winsdk/lib/um/x64") -join ';'
}

function install_rust {
    $env:RUSTUP_HOME = "${OPT}/rust/rustup".Replace('/', '\')
    $env:CARGO_HOME = "${OPT}/rust/cargo".Replace('/', '\')
    $rb = "${OPT}/rust/cargo/bin".Replace('/', '\')
    if (!(Test-Path "${rb}/cargo.exe")) {
        & "${OPT}/rustup/rustup-init.exe" -y --no-modify-path --profile minimal --default-host x86_64-pc-windows-msvc --default-toolchain stable-x86_64-pc-windows-msvc
        if ($LASTEXITCODE) { die "rustup-init failed" }
    }
    $env:PATH = "${rb};$env:PATH"
    if (!(Test-Path "${OPT}/cargo-c/bin/cargo-cinstall.exe")) {
        loginf b 'Fetching cargo-c (prebuilt msvc)'
        $rel = curl -fsSL https://api.github.com/repos/lu-zero/cargo-c/releases/latest | ConvertFrom-Json
        $asset = $rel.assets | Where-Object name -EQ 'cargo-c-windows-msvc.zip' | Select-Object -First 1
        if (!$asset) { throw 'cargo-c-windows-msvc.zip asset missing in latest release' }
        $tmp = "${CACHE}/cargo-c.zip"
        curl -fsSL $asset.browser_download_url -o $tmp
        New-Item -ItemType Directory -Force "${OPT}/cargo-c/bin" | Out-Null
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $z = [IO.Compression.ZipFile]::OpenRead($tmp)
        foreach ($e in $z.Entries) {
            if ($e.Name -match '^cargo-.*\.exe$') {
                [IO.Compression.ZipFileExtensions]::ExtractToFile($e, "${OPT}/cargo-c/bin/$($e.Name)", $true)
            }
        }
        $z.Dispose()
        Remove-Item $tmp -Force
    }
}

function setup_msys {
    get_git_usr | Out-Null
    $needSetup = $script:UPDATE -or !(Test-Path "${MSYS}/usr/bin/make.exe") -or !(Test-Path "${MSYS}/usr/bin/autoreconf") -or (Test-Path "${MSYS}/usr/share/aclocal/.fc_oldfstab") -or !(Test-Path "${MSYS}/etc/fstab.good")
    if ($needSetup) {
        loginf b 'Staging clean MSYS host shell (no mingw, no MSYS2 installation)'
        Remove-Item -Recurse -Force -ErrorAction Ignore "$MSYS.part"
        $m = "$MSYS.part"
        New-Item -ItemType Directory -Force "$m/usr", "$m/etc", "$m/tmp" | Out-Null
        $gitUsr = get_git_usr
        foreach ($sub in 'bin', 'lib', 'share') {
            if (Test-Path "${gitUsr}/${sub}") { Copy-Item "${gitUsr}/${sub}" "$m/usr/$sub" -Recurse -Force }
        }
        Remove-Item -Recurse -Force -ErrorAction Ignore "$m/usr/lib/pkgconfig"
        foreach ($p in $script:MSYS_PKGS) {
            $f = "$m/$p"
            curl -fsSL --retry 8 --retry-all-errors -C - --connect-timeout 20 "https://repo.msys2.org/msys/x86_64/$p" -o $f
            if ($LASTEXITCODE) { throw "MSYS2 package download failed: $p" }
            $tar = "$m/$p.tar"
            & "${OPT}/zstd/zstd.exe" -q -f -d $f -o $tar
            if ($LASTEXITCODE) { throw "MSYS2 package decompress failed: $p" }
            if ($p -like 'pkgconf-*') {
                & "$env:SystemRoot/System32/tar.exe" -xf $tar -C $m --exclude='./.PKGINFO' 'usr/share/aclocal' 2>$null
            } else {
                & "$env:SystemRoot/System32/tar.exe" -xf $tar -C $m --exclude='./.PKGINFO' --exclude='usr/lib/pkgconfig' --exclude='usr/lib/libltdl*' --exclude='usr/bin/envsubst.exe' --exclude='usr/bin/msg*.exe' --exclude='usr/bin/xgettext.exe' --exclude='usr/bin/gettext.exe' --exclude='usr/bin/ngettext.exe' 2>$null
            }
            if ($LASTEXITCODE) { throw "MSYS2 package extract failed: $p" }
            Remove-Item $f, $tar -Force -ErrorAction Ignore
        }
        Remove-Item -Recurse -Force -ErrorAction Ignore "$m/usr/lib/pkgconfig"
        # prevent any msys static/shared target libs from shadowing native .libs
        Get-ChildItem "$m/usr/lib" -Filter '*.dll.a' -ErrorAction Ignore | Remove-Item -Force -ErrorAction Ignore

        [IO.File]::WriteAllText("$m/etc/fstab", "none / cygdrive binary,posix=0,noacl,user 0 0`n", [Text.UTF8Encoding]::new($false))
        Set-Content -NoNewline "$m/etc/fstab.good" -Value '1'
        Remove-Item -Recurse -Force -ErrorAction Ignore $MSYS
        Move-Item $m $MSYS
        loginf g 'Host shell staged'
    }

    # host gettext m4 macros (AM_GNU_GETTEXT, AM_ICONV_LINK) and gettext infrastructure data for autoreconf
    if (!(Test-Path "${MSYS}/usr/share/aclocal/gettext.m4")) {
        $gt = "${CACHE}/gettext-full.pkg.tar.zst"
        curl -fsSL --retry 6 --retry-all-errors -C - --connect-timeout 20 "https://repo.msys2.org/msys/x86_64/gettext-0.22.5-1-x86_64.pkg.tar.zst" -o $gt
        if ($LASTEXITCODE -eq 0) {
            expand_pkg $gt $MSYS @('usr/share/aclocal')
            Remove-Item $gt -Force -ErrorAction Ignore
        }
    }
    if (!(Test-Path "${MSYS}/usr/share/gettext/po/Makefile.in.in") -or !(Test-Path "${MSYS}/usr/share/gettext/config.rpath")) {
        $gtd = "${CACHE}/gettext-devel.pkg.tar.zst"
        curl -fsSL --retry 6 --retry-all-errors -C - --connect-timeout 20 "https://repo.msys2.org/msys/x86_64/gettext-devel-0.22.5-1-x86_64.pkg.tar.zst" -o $gtd
        if ($LASTEXITCODE -eq 0) {
            expand_pkg $gtd $MSYS @('usr/share/gettext')
            Remove-Item $gtd -Force -ErrorAction Ignore
        }
    }
    # ensure host gperf (build-time code generator for fontconfig; runs under MSYS host runtime only)
    $fetchMsysPkg = {
        param($pkgName, $outFile, [string[]]$members = @())
        if ($members.Count) {
            $tar = "${outFile}.tar"
            & "${OPT}/zstd/zstd.exe" -q -f -d $outFile -o $tar
            & "$env:SystemRoot/System32/tar.exe" -xf $tar -C $MSYS --exclude='./.PKGINFO' @members
            Remove-Item $tar -Force -ErrorAction Ignore
        } else {
            expand_pkg $outFile $MSYS
        }
        Remove-Item $outFile -Force -ErrorAction Ignore
    }
    if (!(Test-Path "${MSYS}/usr/bin/gperf.exe")) {
        $gp = "${CACHE}/gperf.pkg.tar.zst"
        curl -fsSL --retry 8 --retry-all-errors -C - --connect-timeout 20 "https://repo.msys2.org/msys/x86_64/gperf-3.3-1-x86_64.pkg.tar.zst" -o $gp
        & $fetchMsysPkg 'gperf' $gp
    }
    if (!(Test-Path "${MSYS}/usr/bin/msys-stdc++-6.dll")) {
        $gl = "${CACHE}/gcc-libs.pkg.tar.zst"
        curl -fsSL --retry 8 --retry-all-errors -C - --connect-timeout 20 "https://repo.msys2.org/msys/x86_64/gcc-libs-16.2.0-1-x86_64.pkg.tar.zst" -o $gl
        if ($LASTEXITCODE -eq 0) { & $fetchMsysPkg 'gcc-libs' $gl @('usr/bin/msys-gcc_s-seh-1.dll', 'usr/bin/msys-stdc++-6.dll') }
    }
    if (Test-Path "${MSYS}/usr/bin/gperf.exe") {
        foreach ($bn in 'gperf.exe') { Copy-Item "${MSYS}/usr/bin/$bn" "${OPT}/tools-bin/$bn" -Force }
        foreach ($dll in 'msys-2.0.dll', 'msys-gcc_s-seh-1.dll', 'msys-stdc++-6.dll') {
            if (Test-Path "${MSYS}/usr/bin/$dll") { Copy-Item "${MSYS}/usr/bin/$dll" "${OPT}/tools-bin/$dll" -Force }
        }
    }

    New-Item -ItemType Directory -Force $SHIM | Out-Null
    $map = [ordered]@{
        ar = 'llvm-ar'; ranlib = 'llvm-ranlib'; nm = 'llvm-nm'; strip = 'llvm-strip'
        strings = 'llvm-strings'; objdump = 'llvm-objdump'; objcopy = 'llvm-objcopy'
        dlltool = 'llvm-dlltool'; ld = 'lld-link'
    }
    foreach ($k in $map.Keys) {
        Set-Content -NoNewline "$SHIM/$k" -Value ("#!/bin/sh`nexec " + $map[$k] + " `"`$@`"`n") -Encoding ascii
    }
    $windresScript = @'
#!/bin/sh
out=""
in=""
args=()
while [ $# -gt 0 ]; do
    case "$1" in
        -o) out="$2"; shift 2 ;;
        -o*) out="${1#-o}"; shift ;;
        --output-file=*) out="${1#*=}"; shift ;;
        -i) in="$2"; shift 2 ;;
        -I) args+=("/I" "$2"); shift 2 ;;
        -D) args+=("/D" "$2"); shift 2 ;;
        -D*) args+=("/D" "${1#-D}"); shift ;;
        -I*) args+=("/I" "${1#-I}"); shift ;;
        --include-directory=*) args+=("/I" "${1#*=}"); shift ;;
        --define=*) args+=("/D" "${1#*=}"); shift ;;
        --output-format=*|-O) shift; [ "${1}" = "coff" -o "${1}" = "res" -o "${1}" = "pe" ] 2>/dev/null && shift ;;
        -*)
            shift ;;
        *)
            in="$1"; shift ;;
    esac
done
args+=("/FO" "$out")
args+=("$in")
exec llvm-rc "${args[@]}"
'@
    Set-Content -NoNewline "$SHIM/windres" -Encoding ascii -Value ($windresScript + "`n")
    Set-Content -NoNewline "$SHIM/rc" -Value ((Get-Content -Raw "$SHIM/windres")) -Encoding ascii

    # clang -lstdc++ emits mingw -z-reserved-lib-stdc++ which lld-link rejects in ffmpeg configure probes
    $realLlvmPosix = posix_path "$LLVM_DIR/bin"
    foreach ($drv in 'clang', 'clang++') {
        $drvScript = @"
#!/bin/sh
out=()
for a in "`$@"; do
    case "`$a" in
        -lstdc++) out+=(-lcpmt -lconcrt) ;;
        -lstdc++exp|-lc++abi|-lc++|-pthread|-pthreads|-lpthread*|-lwinpthread*) ;;
        *) out+=("`$a") ;;
    esac
done
exec "$realLlvmPosix/$drv.exe" "`${out[@]}"
"@
        Set-Content -NoNewline "$SHIM/$drv" -Value $drvScript -Encoding ascii
    }

    # empty stubs for unconditional -lm/-ldl/-lpthread probes; symbols come from ucrt or win32 shims
    foreach ($f in 'm.lib', 'dl.lib', 'pthread.lib') {
        if (!(Test-Path "${PREFIX}/lib/$f")) { & "$LLVM_DIR/bin/llvm-lib.exe" "-out:${PREFIX}/lib/$f" '-llvmlibempty' | Out-Null }
    }
    foreach ($p in 'libcpmt.lib:cpmt.lib', 'libconcrt.lib:concrt.lib', 'libvcruntime.lib:vcruntime.lib') {
        $s, $d = $p -split ':'
        if ((Test-Path "${MSVC_DIR}/lib/x64/$s") -and !(Test-Path "${PREFIX}/lib/$d")) {
            Copy-Item "${MSVC_DIR}/lib/x64/$s" "${PREFIX}/lib/$d" -Force
        }
    }
}

function get_msvc_dirs {
    $script:MSVC_DIR = "${OPT}/msvc"
    $script:SDK_INC = (@('ucrt', 'um', 'shared', 'winrt').ForEach{ "${OPT}/winsdk/include/${_}" }) -join ';'
    $script:SDK_LIB = (@('ucrt', 'um').ForEach{ "${OPT}/winsdk/lib/${_}/x64" }) -join ';'
}

function setup_env {
    get_msvc_dirs
    $msvcRoot = $script:MSVC_DIR
    $msvcInc = "${msvcRoot}/include"
    $msvcLib = "${msvcRoot}/lib/x64"
    $sdkInc = $script:SDK_INC
    $sdkLib = $script:SDK_LIB
    $script:MSVC_LIB_WIN = $msvcLib.Replace('/', '\')
    $script:SDK_LIB_WIN_LIST = ($sdkLib -split ';' | Where-Object { $_ } | ForEach-Object { $_.Replace('/', '\') })

    $env:VCINSTALLDIR = $msvcRoot.Replace('/', '\') + '\'
    $env:VCToolsInstallDir = $msvcRoot.Replace('/', '\') + '\'
    $env:INCLUDE = ((@($msvcInc) + ($sdkInc -split ';' | Where-Object { $_ }) | ForEach-Object { $_.Replace('/', '\') }) -join ';') + ";${PREFIX}/include".Replace('/', '\')
    $env:LIB = ((@($msvcLib) + ($sdkLib -split ';' | Where-Object { $_ }) | ForEach-Object { $_.Replace('/', '\') }) -join ';') + ";${PREFIX}/lib".Replace('/', '\')
    $env:EXTERNAL_INCLUDE = $env:CL = $env:_CL_ = $env:LINK = $env:_LINK_ = $null

    $env:RUSTUP_HOME = "${OPT}/rust/rustup".Replace('/', '\')
    $env:CARGO_HOME = "${OPT}/rust/cargo".Replace('/', '\')

    $nativeBins = @(
        "${SHIM}", "${OPT}/tools-bin", "$LLVM_DIR/bin", "${OPT}/nasm", "${OPT}/cmake/bin", "${OPT}/ninja",
        "${OPT}/meson/bin", "${OPT}/pkgconf/bin", "${OPT}/python", "${OPT}/perl/perl/bin", "${OPT}/rust/cargo/bin",
        "${OPT}/cargo-c/bin", "${msvcRoot}/bin/Hostx64/x64",
        $script:GIT_CMD_DIR, "${env:SystemRoot}/System32", "${env:SystemRoot}"
    )
    $env:PATH = ($nativeBins -join ';')

    $env:CC = 'clang'
    $env:CXX = 'clang++'
    $env:CPP = 'clang -E'
    $env:CXXCPP = 'clang++ -E'
    $env:AR = 'llvm-ar'
    $env:NM = 'llvm-nm'
    $env:RANLIB = 'llvm-ranlib'
    $env:STRIP = 'llvm-strip'
    $env:LD = 'lld-link'
    $env:RC = "$LLVM_DIR/bin/llvm-rc.exe"

    $base = "-O3 $(lto_flag) -fms-runtime-lib=static -D_CRT_SECURE_NO_WARNINGS -D_CRT_NONSTDC_NO_WARNINGS -D_CRT_NONSTDC_NO_DEPRECATE -DNDEBUG"
    if ($script:OPTS.native) { $base += ' -march=native' }
    $env:COMMON_CFLAGS = $base
    $env:CFLAGS = $base
    $env:CXXFLAGS = $base
    $env:CPPFLAGS = "-I${PREFIX}/include"
    $env:LDFLAGS = "-L${PREFIX}/lib -fuse-ld=lld -fms-runtime-lib=static $(lto_flag)"

    $env:PKG_CONFIG = "${OPT}/pkgconf/bin/pkg-config.exe".Replace('/', '\')
    $env:PKG_CONFIG_PATH = "${PREFIX}/lib/pkgconfig"
    $env:PKG_CONFIG_LIBDIR = "${PREFIX}/lib/pkgconfig"
    $env:PKG_CONFIG_SYSROOT_DIR = $null
    $env:LC_ALL = 'C.UTF-8'
    $env:MSYSTEM = $null
    $env:CHERE_INVOKING = '1'
}

# POSIX-side env block executed inside clean MSYS bash
function get_msys_env {
    $cflags = if ($env:CFLAGS) { $env:CFLAGS } else { $env:COMMON_CFLAGS }
    $cxxflags = if ($env:CXXFLAGS) { $env:CXXFLAGS } else { $env:COMMON_CFLAGS }
    $optP = posix_path $OPT
    $prefP = posix_path $PREFIX
    $shimP = posix_path $SHIM
    $gitP = posix_path $script:GIT_CMD_DIR
    $tmpP = posix_path "${ROOT}/tmp"
    $libPaths = @("-L${prefP}/lib")
    $libPaths += ($script:SDK_LIB_WIN_LIST | ForEach-Object { "-L$(posix_path $_)" })
    $libPaths += "-L$(posix_path $script:MSVC_LIB_WIN)"
    $llvmP = posix_path $LLVM_DIR
    $sys32P = posix_path "${env:SystemRoot}/System32"
    $lpStr = $libPaths -join ' '
    return @"
export PATH="/usr/bin:/bin:${shimP}:${optP}/tools-bin:${llvmP}/bin:${optP}/nasm:${optP}/cmake/bin:${optP}/ninja:${optP}/meson/bin:${optP}/pkgconf/bin:${optP}/python:${optP}/perl/perl/bin:${optP}/rust/cargo/bin:${optP}/cargo-c/bin:${gitP}:${sys32P}"
export CC=clang CXX=clang++ CPP='clang -E' CXXCPP='clang++ -E'
export AR=ar RANLIB=ranlib NM=nm STRIP=strip LD=ld OBJDUMP=objdump OBJCOPY=objcopy STRINGS=strings DLLTOOL=dlltool WINDRES='$LLVM_DIR/bin/llvm-rc.exe' RC='$LLVM_DIR/bin/llvm-rc.exe'
export CFLAGS='$cflags' CXXFLAGS='$cxxflags'
export CPPFLAGS='-I${prefP}/include'
export LDFLAGS='$lpStr -fuse-ld=lld -fms-runtime-lib=static $(lto_flag)'
export PKG_CONFIG='${OPT}/pkgconf/bin/pkg-config.exe'
export PKG_CONFIG_PATH='${PREFIX}/lib/pkgconfig'
export PKG_CONFIG_LIBDIR='${PREFIX}/lib/pkgconfig'
export LC_ALL=C.UTF-8
export TMPDIR='${tmpP}'
"@
}
