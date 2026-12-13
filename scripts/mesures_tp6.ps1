<#
TP6 : lance les controles T3 a T12 et note chaque mesure dans docs\mesures_tp6.txt.

Usage, depuis la racine du depot, environnement .venv active, Docker Desktop demarre :
    .\scripts\mesures_tp6.ps1               # tout (MLflow compris : telechargement d'environ 1,25 Go)
    .\scripts\mesures_tp6.ps1 -SansMlflow   # saute T11

Chaque fichier modifie pour une experience (Dockerfile ignore, api\main.py, requirements-api.txt,
docker-compose.yml, .env) est sauvegarde puis restaure, meme si le script est interrompu.
Le journal ne recopie jamais le contenu de .env (cles d'API).
#>
param([switch]$SansMlflow)

$ErrorActionPreference = "Continue"
$Racine = Split-Path -Parent $PSScriptRoot
Set-Location $Racine
$Utf8 = New-Object System.Text.UTF8Encoding($false)
$Journal = Join-Path $Racine "docs\mesures_tp6.txt"
$Sauvegardes = Join-Path $env:TEMP "tp6_sauvegardes"
New-Item -ItemType Directory -Force $Sauvegardes | Out-Null
[IO.File]::WriteAllText($Journal, "", $Utf8)
$script:Code = 0

$Py = Join-Path $Racine ".venv\Scripts\python.exe"
if (-not (Test-Path $Py)) { $Py = "python" }
$Modeles = (Join-Path $Racine "models") -replace "\\", "/"

# ------------------------------------------------------------------ outils
function Log([string]$t) {
    Write-Host $t
    [IO.File]::AppendAllText($Journal, $t + "`n", $Utf8)
}

function Titre([string]$t) { Log ""; Log "==== $t ====" }

function D {
    # docker avec ses arguments : la commande et toute sa sortie vont dans le journal
    $a = $args
    Log ("> docker " + ($a -join " "))
    $sortie = & docker.exe @a 2>&1 | ForEach-Object { "$_" }
    $script:Code = $LASTEXITCODE
    foreach ($l in $sortie) { Log "  $l" }
    Log "  (code de sortie $script:Code)"
}

function Chrono([string]$libelle) {
    # docker build chronometre : on ne garde que la duree, le contexte et l'etape pip
    $a = $args
    Log ("> docker " + ($a -join " "))
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $sortie = & docker.exe @a 2>&1 | ForEach-Object { "$_" }
    $sw.Stop()
    $code = $LASTEXITCODE
    $s = [math]::Round($sw.Elapsed.TotalSeconds, 1)
    Log "  MESURE [$libelle] : $s s (code de sortie $code)"
    $lignes = @($sortie | Where-Object { $_ -match "transferring context|pip install|CACHED" })
    foreach ($l in $lignes) { Log "  $l" }
    if ($code -ne 0) {
        Log "  ECHEC du build, dernieres lignes :"
        $sortie | Select-Object -Last 30 | ForEach-Object { Log "  $_" }
    }
}

function Http([string]$url) {
    $r = & curl.exe -s -m 5 -w " [HTTP %{http_code}]" $url 2>&1 | ForEach-Object { "$_" }
    Log "> curl.exe $url"
    Log ("  " + ($r -join " ") + " (code de sortie curl $LASTEXITCODE)")
}

function Predire([string]$texte) {
    $corps = $Utf8.GetBytes((@{ text = $texte } | ConvertTo-Json -Compress))
    Log "> POST /predict : $texte"
    try {
        $rep = Invoke-RestMethod -Uri "http://localhost:8000/predict" -Method Post `
            -ContentType "application/json; charset=utf-8" -Body $corps -TimeoutSec 10
        Log ("  " + ($rep | ConvertTo-Json -Compress))
    } catch { Log "  ERREUR : $_" }
}

function AttendreSain([string]$nom) {
    $etat = ""
    for ($i = 0; $i -lt 30; $i++) {
        $etat = (& docker.exe inspect $nom --format "{{.State.Health.Status}}" 2>$null)
        if ($etat -eq "healthy") { break }
        Start-Sleep -Seconds 2
    }
    Log "  etat HEALTHCHECK de $nom : $etat"
}

function Sauver([string]$fichier) {
    Copy-Item $fichier (Join-Path $Sauvegardes ((Split-Path $fichier -Leaf) + ".orig")) -Force
}

function Restaurer([string]$fichier) {
    $copie = Join-Path $Sauvegardes ((Split-Path $fichier -Leaf) + ".orig")
    if (Test-Path $copie) { Copy-Item $copie $fichier -Force; Remove-Item $copie }
}

function Remplacer([string]$fichier, [string]$avant, [string]$apres) {
    $t = [IO.File]::ReadAllText((Join-Path $Racine $fichier))
    [IO.File]::WriteAllText((Join-Path $Racine $fichier), $t.Replace($avant, $apres), $Utf8)
}

# ------------------------------------------------------------------ prerequis
Titre "Prerequis"
Log ("Date : " + (Get-Date -Format "yyyy-MM-dd HH:mm") + " ; PowerShell " + $PSVersionTable.PSVersion)
if (Test-Path ".dockerignore.desactive") { Move-Item ".dockerignore.desactive" ".dockerignore" -Force }
foreach ($f in "api\main.py", "requirements-api.txt", "docker-compose.yml", ".env") { Restaurer $f }

& docker.exe info *> $null
if ($LASTEXITCODE -ne 0) {
    $exe = Join-Path $env:ProgramFiles "Docker\Docker\Docker Desktop.exe"
    if (Test-Path $exe) {
        Log "Docker Desktop n'est pas demarre : lancement, attente de 3 minutes au plus..."
        Start-Process $exe
        for ($i = 0; $i -lt 90; $i++) {
            Start-Sleep -Seconds 2
            & docker.exe info *> $null
            if ($LASTEXITCODE -eq 0) { break }
        }
    }
    & docker.exe info *> $null
    if ($LASTEXITCODE -ne 0) { Log "ARRET : Docker ne repond pas. Lancez Docker Desktop, attendez 'Engine running', relancez."; exit 1 }
}
D version --format "client {{.Client.Version}} / moteur {{.Server.Version}} ({{.Server.Os}})"
D compose version

if (-not (Test-Path "models\sentiment.joblib")) { Log "ARRET : models\sentiment.joblib absent (python src\train.py)."; exit 1 }
if (-not (Test-Path ".env")) { Copy-Item ".env.example" ".env"; Log ".env cree a partir de .env.example" }
if (-not (Select-String -Path ".env" -Pattern "^API_PORT=" -Quiet)) {
    [IO.File]::AppendAllText((Join-Path $Racine ".env"),
        "`n# TP6 : ports publies et niveau de journalisation, lus par docker-compose.yml`nAPI_PORT=8000`nUI_PORT=8501`nUVICORN_LOG_LEVEL=info`nMLFLOW_PORT=5000`n", $Utf8)
    Log ".env : variables du TP6 ajoutees (API_PORT, UI_PORT, UVICORN_LOG_LEVEL, MLFLOW_PORT)"
}
foreach ($port in 8000, 8001, 8501) {
    $occupe = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue
    if ($occupe -and -not (& docker.exe ps -q)) {
        Log "ARRET : le port $port est deja occupe (un uvicorn ou streamlit lance a la main ?). Fermez-le puis relancez."
        exit 1
    }
}
& docker.exe rm -f api-tp6 api-v3 local-only sans-volume *> $null
& docker.exe compose --profile tracking down *> $null

try {
    # -------------------------------------------------------------- T3
    Titre "T3 : Dockerfile v1 et contexte de build"
    Move-Item ".dockerignore" ".dockerignore.desactive" -Force
    try {
        Log "Build v1 SANS .dockerignore (peut etre long : tout le dossier est envoye a Docker)"
        Chrono "v1 sans .dockerignore" build --progress=plain -f etapes/Dockerfile.v1 -t sentiment-api:v1 .
        D image ls sentiment-api:v1
        D run --rm --entrypoint sh sentiment-api:v1 -c "ls -a /app"
    } finally {
        Move-Item ".dockerignore.desactive" ".dockerignore" -Force
    }
    Log "Build v1 AVEC .dockerignore (= build v1 a froid : la copie a change, pip est rejoue)"
    Chrono "v1 a froid, avec .dockerignore" build --progress=plain -f etapes/Dockerfile.v1 -t sentiment-api:v1 .
    D run --rm --entrypoint sh sentiment-api:v1 -c "ls -a /app"
    D image prune -f

    # -------------------------------------------------------------- T4
    Titre "T4 : mesures de la v1"
    D image ls sentiment-api
    D history sentiment-api:v1
    Chrono "v1 relance sans changement" build --progress=plain -f etapes/Dockerfile.v1 -t sentiment-api:v1 .
    Sauver "api\main.py"
    try {
        Add-Content "api\main.py" "# test du cache"
        Chrono "v1 apres modification de api/main.py" build --progress=plain -f etapes/Dockerfile.v1 -t sentiment-api:v1 .
    } finally { Restaurer "api\main.py" }

    # -------------------------------------------------------------- T5
    Titre "T5 : Dockerfile v2"
    Chrono "v2 a froid" build --progress=plain -f etapes/Dockerfile.v2 -t sentiment-api:v2 .
    Sauver "api\main.py"
    try {
        Add-Content "api\main.py" "# test du cache"
        Chrono "v2 apres modification de api/main.py" build --progress=plain -f etapes/Dockerfile.v2 -t sentiment-api:v2 .
    } finally { Restaurer "api\main.py" }
    Sauver "requirements-api.txt"
    try {
        Add-Content "requirements-api.txt" "# test"
        Chrono "v2 apres modification de requirements-api.txt" build --progress=plain -f etapes/Dockerfile.v2 -t sentiment-api:v2 .
    } finally { Restaurer "requirements-api.txt" }
    Chrono "v2 reconstruite apres restauration" build --progress=plain -f etapes/Dockerfile.v2 -t sentiment-api:v2 .
    D image prune -f
    D image ls sentiment-api

    # -------------------------------------------------------------- T6
    Titre "T6 : conteneur lance a la main"
    D run -d --name api-tp6 -p 8000:8000 -v "${Modeles}:/models:ro" sentiment-api:v2
    AttendreSain "api-tp6"
    D ps
    Http "http://localhost:8000/health"
    Predire "Excellent produit je recommande vivement"
    D logs api-tp6
    D exec api-tp6 id
    D inspect api-tp6 --format "{{.State.Health.Status}}"
    D stop api-tp6
    D rm api-tp6

    Log "Panne 1 : modele absent (pas de volume)"
    D run --rm --name sans-volume sentiment-api:v2

    Log "Panne 2 : uvicorn lie a 127.0.0.1 dans le conteneur"
    D run -d --rm --name local-only -p 8001:8000 -v "${Modeles}:/models:ro" sentiment-api:v2 uvicorn api.main:app --host 127.0.0.1 --port 8000
    Start-Sleep -Seconds 8
    D ps --filter name=local-only
    Http "http://localhost:8001/health"
    D stop local-only

    # -------------------------------------------------------------- T7
    Titre "T7 : construction en deux etapes (v3)"
    Chrono "v3 multi-etapes" build --progress=plain -t sentiment-api:v3 .
    D image ls sentiment-api
    D history sentiment-api:v3
    D run -d --name api-v3 -p 8000:8000 -v "${Modeles}:/models:ro" sentiment-api:v3
    AttendreSain "api-v3"
    Http "http://localhost:8000/health"
    D stop api-v3
    D rm api-v3

    # -------------------------------------------------------------- T8
    Titre "T8 : Compose, service api"
    D compose config --quiet
    D compose up -d --build --wait api
    D compose ps
    Http "http://localhost:8000/health"
    D compose logs api --tail 15
    D compose down

    # -------------------------------------------------------------- T9
    Titre "T9 : services api et ui"
    D compose up -d --build --wait
    D compose ps
    Http "http://localhost:8501/_stcore/health"
    Predire "Livraison rapide, produit conforme, tres satisfait"

    Log "Experience : MODEL_PATH vers un fichier absent"
    D compose down
    Sauver "docker-compose.yml"
    try {
        Remplacer "docker-compose.yml" "MODEL_PATH: /models/sentiment.joblib" "MODEL_PATH: /models/absent.joblib"
        D compose up -d --wait --wait-timeout 40
        D compose ps -a
        D compose logs api --tail 3
    } finally { Restaurer "docker-compose.yml" }
    D compose up -d --wait
    D compose ps

    # -------------------------------------------------------------- T10
    Titre "T10 : niveau de log par .env"
    Sauver ".env"
    try {
        Remplacer ".env" "UVICORN_LOG_LEVEL=info" "UVICORN_LOG_LEVEL=warning"
        D compose up -d --wait
        Http "http://localhost:8000/health"
        D compose logs api --since 1m
        Log "> docker compose exec -T api env (seules MODEL_PATH et UVICORN_* sont recopiees)"
        & docker.exe compose exec -T api env 2>&1 | ForEach-Object { "$_" } |
            Where-Object { $_ -match "^(MODEL_PATH|UVICORN_)" } | ForEach-Object { Log "  $_" }
    } finally { Restaurer ".env" }
    D compose up -d --wait

    # -------------------------------------------------------------- T11
    if ($SansMlflow) {
        Titre "T11 : saute (-SansMlflow)"
    } else {
        Titre "T11 : profil tracking (MLflow)"
        D compose ps
        D compose --profile tracking up -d mlflow
        $codeHttp = ""
        for ($i = 0; $i -lt 60; $i++) {
            $codeHttp = & curl.exe -s -o NUL -w "%{http_code}" http://localhost:5000/
            if ($codeHttp -eq "200") { break }
            Start-Sleep -Seconds 2
        }
        Log "  code HTTP de MLflow : $codeHttp"
        D compose --profile tracking ps
        D compose --profile tracking down
        D volume ls
    }

    # -------------------------------------------------------------- T12
    Titre "T12 : test de reception et tests"
    Log "> python scripts\smoke_test.py"
    & $Py scripts\smoke_test.py 2>&1 | ForEach-Object { Log "  $_" }
    Log "> python -m pytest -q"
    & $Py -m pytest -q 2>&1 | ForEach-Object { "$_" } | Select-Object -Last 15 | ForEach-Object { Log "  $_" }
} finally {
    if (Test-Path ".dockerignore.desactive") { Move-Item ".dockerignore.desactive" ".dockerignore" -Force }
    foreach ($f in "api\main.py", "requirements-api.txt", "docker-compose.yml", ".env") { Restaurer $f }
    & docker.exe rm -f api-tp6 api-v3 local-only sans-volume *> $null
    & docker.exe compose --profile tracking down *> $null
    Titre "Fin"
    D image ls sentiment-api
    D image ls sentiment-ui
    D system df
    Log "Journal complet : docs\mesures_tp6.txt"
}
