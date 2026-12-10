param([string]$Repository)
$ErrorActionPreference = 'Stop'
function Invoke-Checked([string]$Program, [string[]]$CommandArgs) {
    & $Program @CommandArgs
    if ($LASTEXITCODE -ne 0) { throw ('Polecenie ' + $Program + ' nie powiodło się. Kod: ' + $LASTEXITCODE) }
}
$initialLocation = Get-Location
try {
    $root = $PSScriptRoot
    $version = (Get-Content -LiteralPath (Join-Path $root 'VERSION') -Raw).Trim()
    if ($version -ne '2.6.0' -or -not (Test-Path -LiteralPath (Join-Path $root 'ELEKTROVOLT\App.swift'))) { throw 'Rozpakuj CAŁY projekt EV iOS 2.6.0 i uruchom skrypt z jego głównego folderu.' }
    if (-not (Get-Command gh -ErrorAction SilentlyContinue) -or -not (Get-Command git -ErrorAction SilentlyContinue)) {
        throw 'Wymagane są GitHub CLI (https://cli.github.com) i Git for Windows (https://gitforwindows.org). Zainstaluj je, otwórz nowe okno i uruchom ten skrypt ponownie.'
    }
    Write-Host ('EV iOS ' + $version + ' - aktualizacja źródeł i zbudowanie IPA')
    Write-Host 'Skrypt podmieni pliki projektu w wybranym repozytorium, utworzy commit i uruchomi GitHub Actions.'
    Write-Host 'Nie zmienia ustawień dostępu repozytorium ani danych w Twojej aplikacji.'
    if (-not $Repository) { $Repository = Read-Host 'Podaj repozytorium aplikacji (właściciel/nazwa lub pełny link github.com)' }
    $Repository = $Repository.Trim() -replace '^https://github\.com/', '' -replace '\.git/?$', ''
    $Repository = $Repository.TrimEnd('/')
    if ($Repository -notmatch '^[A-Za-z0-9][A-Za-z0-9_.-]*/[A-Za-z0-9][A-Za-z0-9_.-]*$') { throw 'Podaj dokładnie właściciel/nazwa repozytorium GitHub.' }
    & gh auth status --hostname github.com
    if ($LASTEXITCODE -ne 0) { Invoke-Checked 'gh' @('auth','login','--hostname','github.com','--web','--git-protocol','https','--scopes','workflow') }
    $repoText = & gh repo view $Repository --json nameWithOwner,defaultBranchRef
    if ($LASTEXITCODE -ne 0) { throw 'Brak dostępu do wskazanego repozytorium. Sprawdź konto GitHub i jego uprawnienia.' }
    $repoInfo = $repoText | ConvertFrom-Json
    $branch = $repoInfo.defaultBranchRef.name
    if (-not $branch) { throw 'Repozytorium musi mieć główną gałąź z projektem aplikacji.' }
    $Repository = $repoInfo.nameWithOwner
    Write-Host ('Repozytorium: ' + $Repository + '; gałąź: ' + $branch)
    if ((Read-Host 'Wpisać tam źródła EV iOS 2.6.0 i zbudować IPA? Wpisz TAK') -cne 'TAK') { Write-Host 'Anulowano. Nie zmieniono repozytorium.'; exit 0 }
    $checkout = Join-Path $env:TEMP ('EV-iOS-build-' + [guid]::NewGuid().ToString('N'))
    Invoke-Checked 'gh' @('repo','clone',$Repository,$checkout,'--','--depth=1')
    if (-not (Test-Path -LiteralPath (Join-Path $checkout 'ELEKTROVOLT')) -and -not (Test-Path -LiteralPath (Join-Path $checkout 'project.yml'))) { throw 'To repozytorium nie wygląda jak projekt ELEKTROVOLT. Nie podmieniono jego zawartości.' }
    $folders = @('ELEKTROVOLT','ELEKTROVOLTWidget','Shared','UITests','scripts','tests','.github')
    foreach ($folder in $folders) {
        $sourceFolder = Join-Path $root $folder
        foreach ($file in (Get-ChildItem -LiteralPath $sourceFolder -Recurse -File -Force)) {
            $relative = $file.FullName.Substring($sourceFolder.Length).TrimStart('\')
            if ($relative -match '(^|\\)__pycache__(\\|$)') { continue }
            $destination = Join-Path (Join-Path $checkout $folder) $relative
            New-Item -ItemType Directory -Path ([System.IO.Path]::GetDirectoryName($destination)) -Force | Out-Null
            Copy-Item -LiteralPath $file.FullName -Destination $destination -Force
        }
    }
    $topFiles = @('VERSION','project.yml','project-data.yml','README.md','WERYFIKACJA.md','.gitignore')
    foreach ($file in $topFiles) { Copy-Item -LiteralPath (Join-Path $root $file) -Destination (Join-Path $checkout $file) -Force }
    Set-Location -LiteralPath $checkout
    Invoke-Checked 'git' (@('add','--') + $folders + $topFiles)
    & git diff --cached --quiet
    if ($LASTEXITCODE -eq 1) {
        $userText = & gh api user
        if ($LASTEXITCODE -ne 0) { throw 'Nie udało się odczytać profilu GitHub do podpisania commita.' }
        $userInfo = $userText | ConvertFrom-Json
        $authorName = $userInfo.login
        $authorMail = [string]$userInfo.id + '+' + $authorName + '@users.noreply.github.com'
        Invoke-Checked 'git' @('-c',('user.name=' + $authorName),'-c',('user.email=' + $authorMail),'commit','-m',('EV iOS ' + $version + ': wszystkie funkcje i kontrola wydania'))
        Invoke-Checked 'gh' @('auth','setup-git','--hostname','github.com')
        Invoke-Checked 'git' @('push','origin',('HEAD:' + $branch))
    } elseif ($LASTEXITCODE -ne 0) { throw 'Nie udało się sprawdzić zmian Git.' }
    $revision = (& git rev-parse HEAD).Trim()
    if ($LASTEXITCODE -ne 0) { throw 'Nie udało się ustalić rewizji kodu.' }
    $started = [DateTimeOffset]::UtcNow.AddSeconds(-5)
    Invoke-Checked 'gh' @('workflow','run','build-ipa.yml','--repo',$Repository,'--ref',$branch,'--field','widget_data=false')
    $run = $null
    for ($attempt = 0; $attempt -lt 15; $attempt++) {
        $runText = & gh run list --repo $Repository --workflow build-ipa.yml --branch $branch --commit $revision --event workflow_dispatch --limit 10 --json databaseId,headSha,createdAt
        if ($LASTEXITCODE -ne 0) { throw 'Nie udało się odczytać uruchomionego budowania.' }
        $runs = $runText | ConvertFrom-Json
        $run = @($runs | Where-Object { $_.headSha -eq $revision -and [DateTimeOffset]::Parse($_.createdAt) -ge $started } | Sort-Object createdAt -Descending | Select-Object -First 1)
        if ($run.Count -gt 0) { $run = $run[0]; break }
        Start-Sleep -Seconds 2
    }
    if (-not $run -or -not $run.databaseId) { throw 'GitHub nie zwrócił nowego zadania. Otwórz Actions i sprawdź EV iOS - zbuduj IPA.' }
    Write-Host 'Trwa kompilacja oraz testy iPhone. Przy błędzie IPA nie zostanie pobrane jako gotowe.'
    Invoke-Checked 'gh' @('run','watch',[string]$run.databaseId,'--repo',$Repository,'--exit-status')
    $output = Join-Path ([Environment]::GetFolderPath('Desktop')) ('EV iOS ' + $version + ' - build ' + $run.databaseId)
    Invoke-Checked 'gh' @('run','download',[string]$run.databaseId,'--repo',$Repository,'--name',('EV app iOS ' + $version),'--dir',$output)
    $ipa = Join-Path $output ('EV app iOS ' + $version + '.ipa')
    $receipt = Get-Content -LiteralPath (Join-Path $output 'WYDANIE.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($receipt.version -ne $version -or $receipt.sourceCommit -ne $revision -or (Get-FileHash -LiteralPath $ipa -Algorithm SHA256).Hash -ne $receipt.ipaSHA256) { throw 'Pobrany plik nie odpowiada właśnie zbudowanej wersji. Nie instaluj go.' }
    Write-Host ('GOTOWE: ' + $ipa) -ForegroundColor Green
    Write-Host 'Zainstaluj ten plik IPA przez Sideloadly. Nie usuwaj obecnej aplikacji. Przy logo sprawdź numer bieżącego wydania.'
    Invoke-Item -LiteralPath $output
} catch {
    Write-Host ('BŁĄD: ' + $_.Exception.Message) -ForegroundColor Red
    Write-Host 'Nie traktuj poprzedniego IPA jako wyniku tego budowania. Prześlij pełny komunikat błędu.'
    exit 1
} finally { Set-Location -LiteralPath $initialLocation.Path }
