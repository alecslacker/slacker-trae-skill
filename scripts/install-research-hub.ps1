#requires -Version 7
<#
  install-research-hub.ps1 — memasang runtime research-hub (keluarga ai-research-skills)
  Author: Mas Wondho — Duta Corpora Indonesia (DCI)
  Copyright © 2026 Duta Corpora Indonesia

  Runtime dipasang di venv terisolasi (~/research-hub-venv), BUKAN global:
  - C:\Python312\Scripts tidak bisa ditulis user non-admin (ACL),
  - paket mcp 2.x dari research-hub menimpa mcp 1.x global dan mematahkan mcp-server-time.

  Bawaan: DRY-RUN. Mode:
    -Apply    : buat venv, install research-hub-pipeline[mcp], init config + vault.
    -Register : daftarkan MCP "research-hub" ke TRAE, TRAE SOLO, Z Code, Claude Code.
    -Doctor   : jalankan research-hub doctor setelah terpasang.
#>
[CmdletBinding()]
param(
    [switch]$Apply,
    [switch]$Register,
    [switch]$Doctor,
    [string]$Python = 'C:\Python312\python.exe',
    [string]$Venv = (Join-Path $HOME 'research-hub-venv'),
    [string]$Vault = (Join-Path $HOME 'knowledge-base'),
    [string]$Persona = 'analyst'
)
$ErrorActionPreference = 'Stop'

$exe = Join-Path $Venv 'Scripts\research-hub.exe'
$exeMcp = Join-Path $Venv 'Scripts\research-hub-mcp.exe'
$config = Join-Path $env:LOCALAPPDATA 'research-hub\research-hub\config.json'

Write-Host "Venv   : $Venv"
Write-Host "Vault  : $Vault"
Write-Host "Config : $config"

if (-not ($Apply -or $Register -or $Doctor)) {
    Write-Host 'DRY-RUN: tidak ada yang diubah. Jalankan dengan -Apply, -Register, atau -Doctor.' -ForegroundColor Yellow
    return
}

if ($Apply) {
    if (-not (Test-Path $Python)) { throw "Python tidak ditemukan di $Python" }
    if (-not (Test-Path $exe)) {
        & $Python -m venv $Venv
        if ($LASTEXITCODE -ne 0) { throw "Gagal membuat venv (kode $LASTEXITCODE)" }
    }
    & (Join-Path $Venv 'Scripts\python.exe') -m pip install --disable-pip-version-check --upgrade "research-hub-pipeline[mcp]"
    if ($LASTEXITCODE -ne 0) { throw "Gagal install research-hub-pipeline[mcp] (kode $LASTEXITCODE)" }
    if (-not (Test-Path $config)) {
        & $exe init --non-interactive --persona $Persona --vault $Vault
        if ($LASTEXITCODE -ne 0) { throw "Gagal init research-hub (kode $LASTEXITCODE)" }
    }
    & $exe --version
}

if ($Register) {
    if (-not (Test-Path $exe)) { throw "research-hub.exe tidak ditemukan di $exe — jalankan -Apply dulu." }
    $targets = @(
        @{ Nama = 'TRAE'; Path = (Join-Path $env:APPDATA 'Trae\User\mcp.json'); Mode = 'trae' },
        @{ Nama = 'TRAE SOLO'; Path = (Join-Path $env:APPDATA 'TRAE SOLO\User\mcp.json'); Mode = 'trae' },
        @{ Nama = 'ZCODE'; Path = (Join-Path $HOME '.zcode\cli\config.json'); Mode = 'zcode' },
        @{ Nama = 'CLAUDE'; Path = (Join-Path $HOME '.claude.json'); Mode = 'claude' }
    )
    foreach ($t in $targets) {
        if (-not (Test-Path $t.Path)) { Write-Host "[skip] $($t.Nama): $($t.Path) tidak ada" -ForegroundColor Yellow; continue }
        $j = Get-Content $t.Path -Raw | ConvertFrom-Json
        if ($t.Mode -eq 'zcode') {
            if (-not $j.mcp) { $j | Add-Member -NotePropertyName mcp -NotePropertyValue ([pscustomobject]@{ servers = [pscustomobject]@{} }) }
            if (-not $j.mcp.servers) { $j.mcp | Add-Member -NotePropertyName servers -NotePropertyValue ([pscustomobject]@{}) }
            $container = $j.mcp.servers
            $entry = [pscustomobject]@{ type = 'stdio'; command = $exe; args = @('serve') }
        } elseif ($t.Mode -eq 'claude') {
            if (-not $j.mcpServers) { $j | Add-Member -NotePropertyName mcpServers -NotePropertyValue ([pscustomobject]@{}) }
            $container = $j.mcpServers
            $entry = [pscustomobject]@{ type = 'stdio'; command = $exe; args = @('serve'); env = [pscustomobject]@{} }
        } else {
            if (-not $j.mcpServers) { $j | Add-Member -NotePropertyName mcpServers -NotePropertyValue ([pscustomobject]@{}) }
            $container = $j.mcpServers
            $entry = [pscustomobject]@{ command = $exe; args = @('serve') }
        }
        if ($container.PSObject.Properties.Name -contains 'research-hub') {
            $container.'research-hub' = $entry
        } else {
            $container | Add-Member -NotePropertyName 'research-hub' -NotePropertyValue $entry
        }
        $tmp = "$($t.Path).tmp"
        $j | ConvertTo-Json -Depth 100 | Set-Content -Path $tmp -Encoding utf8
        $null = Get-Content $tmp -Raw | ConvertFrom-Json   # validasi JSON sebelum menimpa
        Move-Item $tmp $t.Path -Force
        Write-Host "[ok] $($t.Nama) -> $exe" -ForegroundColor Green
    }
}

if ($Doctor) {
    if (-not (Test-Path $exe)) { throw "research-hub.exe tidak ditemukan di $exe — jalankan -Apply dulu." }
    & $exe doctor
}
