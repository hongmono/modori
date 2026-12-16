$ErrorActionPreference = 'Stop'
$base = '@BASE@'
if ($base -eq ('@' + 'BASE@')) {
    Push-Location (Join-Path $PSScriptRoot '..')
    try {
        cargo build --locked --release -p modori-hub
        if ($LASTEXITCODE -ne 0) { throw 'Build failed' }
        & .\target\release\modori.exe install
        if ($LASTEXITCODE -ne 0) { throw 'Install failed' }
    } finally { Pop-Location }
} else {
    $expected = '@WINDOWS_X64@'
    if ($expected.Length -ne 64 -or ![Environment]::Is64BitOperatingSystem) { throw 'Missing Windows x64 build' }
    $file = Join-Path ([IO.Path]::GetTempPath()) ("@SLUG@-" + [guid]::NewGuid() + ".exe")
    try {
        Invoke-WebRequest -UseBasicParsing -Uri "$base/@SLUG@-windows-x64.exe" -OutFile $file
        if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $expected) { throw '@PRODUCT@ checksum mismatch' }
        & $file install
        if ($LASTEXITCODE -ne 0) { throw 'Install failed' }
    } finally { Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue }
}
