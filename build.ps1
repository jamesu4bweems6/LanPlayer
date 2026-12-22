[CmdletBinding()]
param(
    [switch]$WithFFmpeg,
    [switch]$Zip,
    [switch]$SkipInstall
)
$ErrorActionPreference = 'Stop'
Push-Location -LiteralPath $PSScriptRoot
try {
    if (-not $SkipInstall) {
        npm.cmd --prefix web ci --prefer-offline --no-audit --no-fund
        if ($LASTEXITCODE) { throw 'npm ci failed' }
    }
    npm.cmd --prefix web run build
    if ($LASTEXITCODE) { throw 'Vite build failed' }

    $dist = Join-Path $PSScriptRoot 'dist'
    $outDir = Join-Path $dist 'LanPlayer'
    [void][IO.Directory]::CreateDirectory($outDir)
    $fileNames = @('LanPlayer.exe', 'README.md', 'NOTICES.txt')
    go build -trimpath -ldflags '-s -w' -o (Join-Path $outDir 'LanPlayer.exe') .
    if ($LASTEXITCODE) { throw 'Go build failed' }
    Copy-Item -LiteralPath 'README.md' -Destination $outDir -Force

    $notices = [Text.StringBuilder]::new()
    function Add-ProjectLicense([string]$Name, [string]$Directory) {
        foreach ($file in @('LICENSE','LICENSE.md','LICENSE.txt','COPYING')) {
            $path = Join-Path $Directory $file
            if (Test-Path -LiteralPath $path -PathType Leaf) {
                [void]$notices.AppendLine("`r`n--- $Name ---`r`n")
                [void]$notices.AppendLine([IO.File]::ReadAllText($path))
                return
            }
        }
    }
    Add-ProjectLicense 'Go' (go env GOROOT)
    $deps = go list -deps -f '{{with .Module}}{{if not .Main}}{{.Path}} {{.Version}}|{{.Dir}}{{end}}{{end}}' . | Sort-Object -Unique
    if ($LASTEXITCODE) { throw 'go list failed' }
    foreach ($dep in $deps) {
        if ($dep) {
            $name, $dir = $dep.Split('|')
            Add-ProjectLicense $name $dir
        }
    }
    Add-ProjectLicense 'Vue' (Join-Path $PSScriptRoot 'web\node_modules\vue')
    Add-ProjectLicense 'Lucide' (Join-Path $PSScriptRoot 'web\node_modules\@lucide\vue')
    Add-ProjectLicense 'hls.js' (Join-Path $PSScriptRoot 'web\node_modules\hls.js')
    Add-ProjectLicense 'fyne.io/systray' (go env GOPATH | ForEach-Object { Join-Path $_ 'pkg\mod\fyne.io\systray@v1.12.2' })
    Add-ProjectLicense 'github.com/atotto/clipboard' (go env GOPATH | ForEach-Object { Join-Path $_ 'pkg\mod\github.com\atotto\clipboard@v0.1.4' })
    Add-ProjectLicense 'golang.org/x/image' (go env GOPATH | ForEach-Object { Join-Path $_ 'pkg\mod\golang.org\x\image@v0.48.0' })

    if ($WithFFmpeg) {
        [void][IO.Directory]::CreateDirectory((Join-Path $outDir 'bin'))
        foreach ($tool in @('ffmpeg.exe','ffprobe.exe')) {
            $file = Get-Item -LiteralPath (Get-Command -Name $tool -CommandType Application | Select-Object -First 1).Source
            if ($file.LinkType -eq 'SymbolicLink') {
                $target = @($file.Target)[0]
                if (-not [IO.Path]::IsPathRooted($target)) { $target = Join-Path $file.Directory.FullName $target }
                $file = Get-Item -LiteralPath $target
            }
            $rel = "bin/$tool"
            [IO.File]::Copy($file.FullName, (Join-Path $outDir $rel), $true)
            $fileNames += $rel
            if ($tool -eq 'ffmpeg.exe') {
                $ffroot = $file.Directory.Parent.FullName
                Add-ProjectLicense 'FFmpeg' $ffroot
                $info = Join-Path $ffroot 'README.txt'
                if (Test-Path -LiteralPath $info) {
                    Copy-Item -LiteralPath $info -Destination (Join-Path $outDir 'bin\FFmpeg-README.txt') -Force
                    $fileNames += 'bin/FFmpeg-README.txt'
                }
            }
        }
    }
    [IO.File]::WriteAllText((Join-Path $outDir 'NOTICES.txt'),$notices.ToString())
    Write-Output "Built $outDir\LanPlayer.exe"

    if ($Zip) {
        # Package only this build's files. Existing user data must never enter a release.
        Add-Type -AssemblyName System.IO.Compression
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $archivePath = Join-Path $dist 'LanPlayer-v1.1.7-windows-x64.zip'
        $stream = [IO.File]::Create($archivePath)
        try {
            $archive = [IO.Compression.ZipArchive]::new($stream, [IO.Compression.ZipArchiveMode]::Create)
            try {
                foreach ($name in $fileNames) {
                    [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                        $archive, (Join-Path $outDir $name), "LanPlayer/$name", [IO.Compression.CompressionLevel]::Fastest)
                }
            } finally { $archive.Dispose() }
        } finally { $stream.Dispose() }
        Write-Output "Packed $archivePath"
    }
} finally {
    Pop-Location
}
