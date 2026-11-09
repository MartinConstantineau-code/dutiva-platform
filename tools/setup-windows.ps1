# One-time setup for building the Android apps on Windows.
#
# The encrypted store (SQLCipher) builds OpenSSL from source for each
# Android ABI. OpenSSL's build runs Git for Windows' Perl, which lacks
# three pure-Perl modules it needs. This copies them from a full Perl
# (Strawberry or Scoop's `perl`) into a private folder and tells Cargo's
# build scripts to load it. Nothing system-wide changes.
#
# Run once:  powershell -ExecutionPolicy Bypass -File tools\setup-windows.ps1

$ErrorActionPreference = 'Stop'

$fullPerl = @(
  "$env:USERPROFILE\scoop\apps\perl\current\perl\lib",
  'C:\Strawberry\perl\lib'
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $fullPerl) {
  throw 'No full Perl found. Install one: scoop install perl (or Strawberry Perl), then rerun.'
}

$lib = "$env:USERPROFILE\dev\perl5lib"
New-Item -ItemType Directory -Force "$lib\Locale\Maketext" | Out-Null
Copy-Item "$fullPerl\Locale\Maketext\Simple.pm" "$lib\Locale\Maketext\" -Force
Copy-Item "$fullPerl\ExtUtils" $lib -Recurse -Force
Copy-Item "$fullPerl\Pod" $lib -Recurse -Force

# MSYS-style path: Git's Perl reads it; a drive-letter colon would split it.
$msysLib = '/' + $lib.Substring(0, 1).ToLower() + ($lib.Substring(2) -replace '\\', '/')

$gitPerl = 'C:\Program Files\Git\usr\bin\perl.exe'
if (-not (Test-Path $gitPerl)) { throw "Git for Windows' Perl not found at $gitPerl." }

$cargoConfig = "$env:USERPROFILE\.cargo\config.toml"
# OPENSSL_SRC_PERL: OpenSSL's Unix-style build needs Git's (MSYS) Perl, not a
# native Windows Perl that may come first on PATH (Scoop, Strawberry).
$line = "OPENSSL_SRC_PERL = '$gitPerl'`nPERL5OPT = `"-I$msysLib`""
$existing = if (Test-Path $cargoConfig) { Get-Content $cargoConfig -Raw } else { '' }
if ($existing -match 'PERL5OPT') {
  Write-Host "PERL5OPT already set in $cargoConfig; left as is."
} elseif ($existing -match '(?m)^\[env\]') {
  throw "$cargoConfig already has an [env] table: add this line under it by hand: $line"
} else {
  New-Item -ItemType Directory -Force (Split-Path $cargoConfig) | Out-Null
  [IO.File]::AppendAllText($cargoConfig, "`n[env]`n$line`n")
}

$make = Get-Command make -ErrorAction SilentlyContinue
if (-not $make) { Write-Warning 'GNU make not on PATH. Install it: scoop install mingw' }

Write-Host "Perl modules in $lib; Cargo build scripts get PERL5OPT=-I$msysLib."
Write-Host 'Also needed once: Windows Developer Mode (Settings > System > For developers), for Flutter plugins.'
