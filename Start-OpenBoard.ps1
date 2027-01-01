$ErrorActionPreference = 'Stop'
Push-Location $PSScriptRoot
try {
    if (-not (Get-Command docker -ErrorAction SilentlyContinue)) { throw 'Docker mit Compose fehlt.' }
    if (-not (Test-Path -LiteralPath .env)) {
        $bytes = New-Object byte[] 24
        $generator = [Security.Cryptography.RandomNumberGenerator]::Create()
        try { $generator.GetBytes($bytes) } finally { $generator.Dispose() }
        $key = [BitConverter]::ToString($bytes).Replace('-', '')
        New-Item -ItemType File -Path .env -Value "ADMIN_PASSWORD=$key`nMIN_PASSWORD_LENGTH=10" | Out-Null
    }
    if (-not (Select-String -LiteralPath .env -Pattern '^ADMIN_PASSWORD=.' -Quiet) -and -not $env:ADMIN_PASSWORD) {
        throw 'Bitte ein neues ADMIN_PASSWORD in .env ergänzen. Das bisherige gemeinsame BOARD_PASSWORD nicht übernehmen.'
    }
    docker compose up -d --build --wait
    if ($LASTEXITCODE -ne 0) { throw 'Start fehlgeschlagen. Bitte Build-Ausgabe und docker compose logs ansehen.' }
    Write-Output 'OpenBoard gestartet. Standardadresse http://localhost:8090. Erstanmeldung mit admin und ADMIN_PASSWORD aus .env.'
} finally { Pop-Location }
