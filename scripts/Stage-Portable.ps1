# Run only after building a trusted local release.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$source = Join-Path $root 'src-tauri/target/release/serverpulse-tauri.exe'
$destination = Join-Path $root 'ServerPulse-Portable.exe'
$expected = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash
$stage = Join-Path $root ("ServerPulse-{0}.exe" -f [guid]::NewGuid())

# Copy into a fresh file so the previous executable stays intact on failure.
[IO.File]::Copy($source, $stage)
try {
    if ((Get-FileHash -LiteralPath $stage -Algorithm SHA256).Hash -ne $expected) {
        throw 'Staged executable hash mismatch'
    }
    # A Low label inherited from the checkout blocks WebView2 and history writes.
    # Set normal desktop integrity on this copy only, never on the directory.
    & "$env:SystemRoot\System32\icacls.exe" $stage /setintegritylevel M
    if ($LASTEXITCODE -ne 0) { throw 'Cannot set portable executable integrity level' }
    Move-Item -LiteralPath $stage -Destination $destination -Force
} finally {
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage }
}

$actual = (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash
if ($actual -ne $expected) { throw 'Portable executable hash mismatch' }
Write-Host "Verified portable SHA256: $actual"
