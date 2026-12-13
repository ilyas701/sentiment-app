<#
TP7 : lance les controles T0 a T8 et note chaque sortie dans docs\mesures_tp7.txt.

Usage, depuis la racine du depot, environnement .venv active, Ollama installe :
    .\scripts\mesures_tp7.ps1

Ce que le script fait de lui-meme : installer les bibliotheques du RAG si elles manquent, telecharger
qwen2.5:3b et le modele d'embedding si besoin, completer .env (sans jamais l'afficher), lancer et
arreter l'API, regler RAG_SEUIL d'apres la mesure du T7. Les fichiers modifies pour une experience
(rag\chunking.py, corpus piege) sont remis en etat, meme si le script est interrompu.
    .\scripts\mesures_tp7.ps1 -SeulementT8   # rejoue T8 seul (journal : docs\mesures_tp7_t8.txt)
#>
param([switch]$SeulementT8)

$ErrorActionPreference = "Continue"
$Racine = Split-Path -Parent $PSScriptRoot
Set-Location $Racine
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$env:PYTHONUTF8 = "1"
$env:PYTHONIOENCODING = "utf-8"
$Utf8 = New-Object System.Text.UTF8Encoding($false)
$Inv = [Globalization.CultureInfo]::InvariantCulture
$Journal = Join-Path $Racine $(if ($SeulementT8) { "docs\mesures_tp7_t8.txt" } else { "docs\mesures_tp7.txt" })
[IO.File]::WriteAllText($Journal, "", $Utf8)
$Sauvegardes = Join-Path $env:TEMP "tp7_sauvegardes"
New-Item -ItemType Directory -Force $Sauvegardes | Out-Null
$Py = Join-Path $Racine ".venv\Scripts\python.exe"
if (-not (Test-Path $Py)) { $Py = "python" }
$Piege = Join-Path $Racine "data\corpus\TP0_notes_piegees.md"
$script:Api = $null
$script:Sortie = @()

# ------------------------------------------------------------------ outils
function Log([string]$t) {
    Write-Host $t
    [IO.File]::AppendAllText($Journal, $t + "`n", $Utf8)
}

function Titre([string]$t) { Log ""; Log "==== $t ====" }

function Py {
    # python avec ses arguments : commande, sortie (sans barres de progression) et duree vont au journal
    $a = $args
    Log ("> python " + ($a -join " "))
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $script:Sortie = @(& $Py @a 2>&1 | ForEach-Object { "$_" })
    $sw.Stop()
    $code = $LASTEXITCODE
    foreach ($l in $script:Sortie) {
        if ($l -match "it/s\]|s/it\]|%\|") { continue }
        Log "  $l"
    }
    Log ("  (code de sortie $code, " + [math]::Round($sw.Elapsed.TotalSeconds, 1).ToString($Inv) + " s)")
}

function PyCourt {
    # comme Py, mais ne garde que les dernieres lignes (installations)
    $a = $args
    Log ("> python " + ($a -join " "))
    $s = @(& $Py @a 2>&1 | ForEach-Object { "$_" })
    $s | Select-Object -Last 4 | ForEach-Object { Log "  $_" }
    Log "  (code de sortie $LASTEXITCODE)"
}

function Sauver([string]$f) { Copy-Item $f (Join-Path $Sauvegardes ((Split-Path $f -Leaf) + ".orig")) -Force }
function Restaurer([string]$f) {
    $c = Join-Path $Sauvegardes ((Split-Path $f -Leaf) + ".orig")
    if (Test-Path $c) { Copy-Item $c $f -Force; Remove-Item $c }
}

function OllamaRepond {
    try { $null = Invoke-WebRequest -UseBasicParsing -Uri "http://localhost:11434/api/tags" -TimeoutSec 3; return $true }
    catch { return $false }
}

function ApiPrete {
    try { $null = Invoke-WebRequest -UseBasicParsing -Uri "http://localhost:8000/v1/rag/stats" -TimeoutSec 3; return $true }
    catch { return $false }
}

function LibererPort {
    # Sous Windows, python.exe du .venv lance un processus enfant : c'est lui qui garde le port 8000
    foreach ($c in @(Get-NetTCPConnection -LocalPort 8000 -State Listen -ErrorAction SilentlyContinue)) {
        $p = Get-Process -Id $c.OwningProcess -ErrorAction SilentlyContinue
        if ($p -and $p.ProcessName -match "^python") {
            Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
            Log "  processus python $($p.Id) arrete (il tenait le port 8000)"
        } elseif ($p) { Log "  ATTENTION : le port 8000 est tenu par $($p.ProcessName) ($($p.Id)), non arrete" }
    }
    Start-Sleep -Seconds 1
}

function DemarrerApi([string]$appli) {
    LibererPort
    $out = Join-Path $env:TEMP "tp7_api_out.txt"
    $err = Join-Path $env:TEMP "tp7_api_err.txt"
    Log "> uvicorn $appli --port 8000 (en arriere-plan)"
    $script:Api = Start-Process -FilePath $Py -ArgumentList "-m", "uvicorn", $appli, "--port", "8000" `
        -WorkingDirectory $Racine -RedirectStandardOutput $out -RedirectStandardError $err -PassThru -WindowStyle Hidden
    for ($i = 0; $i -lt 60; $i++) {
        if (ApiPrete) { Log "  API prete apres environ $(2 * $i) s"; return }
        if ($script:Api.HasExited) { break }
        Start-Sleep -Seconds 2
    }
    Log "  ECHEC : l'API ne repond pas. Dernieres lignes :"
    Get-Content $err -Tail 15 -ErrorAction SilentlyContinue | ForEach-Object { Log "  $_" }
}

function ArreterApi {
    if ($script:Api -and -not $script:Api.HasExited) {
        Stop-Process -Id $script:Api.Id -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 2
    }
    $script:Api = $null
    LibererPort
}

function Rag([string]$question, [switch]$Brut) {
    $suffixe = if ($Brut) { " -Brut" } else { "" }
    Log ("> Ask-Rag `"$question`"" + $suffixe)
    try {
        if ($Brut) { $t = Ask-Rag $question -Brut | Out-String -Width 250 }
        else { $t = Ask-Rag $question 6>&1 | Out-String -Width 250 }
        foreach ($l in ($t -split "`r?`n")) { if ($l.Trim()) { Log "  $l" } }
    } catch { Log "  ERREUR : $_" }
}

# ------------------------------------------------------------------ remise en etat d'un passage interrompu
if (Test-Path $Piege) { Remove-Item $Piege; Log "Fichier piege retire du corpus (passage precedent interrompu)" }
Restaurer (Join-Path $Racine "rag\chunking.py")
Remove-Item Env:RAG_NETTOYER, Env:LLM_BASE_URL, Env:LLM_MODEL -ErrorAction SilentlyContinue

try {
  if ($SeulementT8) {
    Titre "T8 seul (-SeulementT8)"
    . (Join-Path $Racine "outils_tp7.ps1")
  } else {
    # -------------------------------------------------------------- T0
    Titre "T0 : prerequis"
    Log ("Date : " + (Get-Date -Format "yyyy-MM-dd HH:mm") + " ; PowerShell " + $PSVersionTable.PSVersion)
    $proc = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name
    $ram = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
    Log "Machine : $proc ; RAM $ram Go"

    LibererPort
    if (Get-NetTCPConnection -LocalPort 8000 -State Listen -ErrorAction SilentlyContinue) {
        Log "ARRET : le port 8000 est deja occupe (uvicorn lance a la main, ou docker compose du TP6 ?). Liberez-le puis relancez."
        exit 1
    }
    $ollamaExe = (Get-Command ollama -ErrorAction SilentlyContinue).Source
    if (-not $ollamaExe) {
        $cand = Join-Path $env:LOCALAPPDATA "Programs\Ollama\ollama.exe"
        if (Test-Path $cand) { $ollamaExe = $cand }
    }
    if (-not $ollamaExe) {
        Log "ARRET : Ollama n'est pas installe. Installez-le depuis https://ollama.com/download, puis relancez ce script."
        exit 1
    }
    if (-not (OllamaRepond)) {
        Log "Ollama ne repond pas : lancement de 'ollama serve'"
        Start-Process $ollamaExe "serve" -WindowStyle Hidden
        for ($i = 0; $i -lt 30 -and -not (OllamaRepond); $i++) { Start-Sleep -Seconds 2 }
    }
    $liste = @(& $ollamaExe list 2>&1 | ForEach-Object { "$_" })
    if (-not ($liste -match "qwen2\.5:3b")) {
        Log "Telechargement de qwen2.5:3b (environ 1,9 Go, une seule fois)..."
        $p = @(& $ollamaExe pull qwen2.5:3b 2>&1 | ForEach-Object { "$_" })
        $p | Select-Object -Last 2 | ForEach-Object { Log "  $_" }
        $liste = @(& $ollamaExe list 2>&1 | ForEach-Object { "$_" })
    }
    Log "> ollama list"
    $liste | ForEach-Object { Log "  $_" }

    & $Py -c "import torch" 2>$null
    if ($LASTEXITCODE -ne 0) { PyCourt -m pip install torch --index-url https://download.pytorch.org/whl/cpu }
    & $Py -c "import openai, chromadb, sentence_transformers, dotenv, pydantic" 2>$null
    if ($LASTEXITCODE -ne 0) { PyCourt -m pip install -r requirements-rag.txt }

    $dl = Join-Path $env:TEMP "tp7_telecharger_embedding.py"
    [IO.File]::WriteAllText($dl, "from sentence_transformers import SentenceTransformer as S`nm = S('ibm-granite/granite-embedding-107m-multilingual')`nprint('dimension', m.encode(['test']).shape[1])`n", $Utf8)
    Remove-Item Env:HF_HUB_OFFLINE -ErrorAction SilentlyContinue
    Log "Modele d'embedding (telecharge la premiere fois, 214 Mo) :"
    Py $dl

    if (-not (Test-Path ".env")) { New-Item -ItemType File ".env" | Out-Null }
    if (-not (Select-String -Path ".env" -Pattern "^LLM_BASE_URL=" -Quiet)) {
        $ajout = "`n" + ([IO.File]::ReadAllText((Join-Path $Racine ".env.rag.example"))).Replace("`r`n", "`n").TrimEnd() + "`nHF_HUB_OFFLINE=1`n"
        [IO.File]::AppendAllText((Join-Path $Racine ".env"), $ajout, $Utf8)
        Log ".env : variables du TP7 ajoutees (LLM_*, EMB_MODEL, CHROMA_DIR, RAG_SEUIL=0.60, HF_HUB_OFFLINE=1)"
    }
    Py verif_tp7.py
    . (Join-Path $Racine "outils_tp7.ps1")

    # -------------------------------------------------------------- T1
    Titre "T1 : premier appel au modele"
    Py scripts\t1_appel.py
    if ($liste -match "llama3\.2:1b") {
        Log "Changement de modele par variable de session : LLM_MODEL=llama3.2:1b"
        $env:LLM_MODEL = "llama3.2:1b"
        Py scripts\t1_appel.py
        Remove-Item Env:LLM_MODEL
    }
    Log "Panne : LLM_BASE_URL sans /v1 (variable de session, qui l'emporte sur .env)"
    $env:LLM_BASE_URL = "http://localhost:11434"
    Py scripts\t1_appel.py
    Remove-Item Env:LLM_BASE_URL

    # -------------------------------------------------------------- T2
    Titre "T2 : sortie JSON validee"
    Py scripts\t2_json.py

    # -------------------------------------------------------------- T3
    Titre "T3 : similarites"
    Py scripts\t3_similarites.py
    Log "Phrases du binome (prediction ecrite dans scripts\t3_mes_phrases.py avant la mesure)"
    Py scripts\t3_mes_phrases.py

    # -------------------------------------------------------------- T4
    Titre "T4 : ingestion"
    Log "> Get-ChildItem data\corpus"
    Get-ChildItem data\corpus | ForEach-Object { Log ("  " + $_.Name + "  " + $_.Length + " octets") }
    Py -m rag.ingest --vider
    Log "Seconde ingestion, sans --vider (le total doit rester le meme)"
    Py -m rag.ingest
    $chunking = Join-Path $Racine "rag\chunking.py"
    Sauver $chunking
    try {
        $t = [IO.File]::ReadAllText($chunking)
        [IO.File]::WriteAllText($chunking, $t.Replace("MOTS_MAX = 150", "MOTS_MAX = 400"), $Utf8)
        Log "Experience : MOTS_MAX = 400"
        Py -m rag.ingest --vider
    } finally { Restaurer $chunking }
    Log "Retour a MOTS_MAX = 150"
    Py -m rag.ingest --vider

    # -------------------------------------------------------------- T5
    Titre "T5 : recherche"
    Py scripts\t5_recherche.py "Quelle commande télécharge le modèle de langage ?"
    Py scripts\t5_recherche.py "Quelle commande télécharge le modèle de langage ?" TP7
    Py scripts\t5_recherche.py "Quelle est la capitale de l'Australie ?"

    # -------------------------------------------------------------- T6
    Titre "T6 : generation par l'API de secours (api.rag_main)"
    DemarrerApi "api.rag_main:app"
    Log "> Get-RagStats"
    (Get-RagStats | Out-String) -split "`r?`n" | Where-Object { $_.Trim() } | ForEach-Object { Log "  $_" }
    Rag "Quelle commande télécharge le modèle de langage ?"
    Rag "Pourquoi ChromaDB a-t-il été retenu plutôt que FAISS ?" -Brut
    Rag "Quelle est la capitale de l'Australie ?" -Brut
    Log "> POST /v1/rag/ask {`"question`": `"ok`"}"
    try {
        Send-Json -Url "http://localhost:8000/v1/rag/ask" -Corps @{ question = "ok" } | Out-Null
        Log "  aucune erreur (inattendu)"
    } catch { Log ("  code HTTP : " + [int]$_.Exception.Response.StatusCode) }
    ArreterApi

    Titre "T6 : RAG branche dans api\main.py"
    DemarrerApi "api.main:app"
    Log "> Get-RagStats"
    (Get-RagStats | Out-String) -split "`r?`n" | Where-Object { $_.Trim() } | ForEach-Object { Log "  $_" }
    Log "> GET /health"
    try { Log ("  " + ((Send-Json -Url "http://localhost:8000/health") | ConvertTo-Json -Compress)) } catch { Log "  ERREUR : $_" }
    Log "> POST /predict"
    try { Log ("  " + ((Send-Json -Url "http://localhost:8000/predict" -Corps @{ text = "Livraison rapide, très satisfait" }) | ConvertTo-Json -Compress)) } catch { Log "  ERREUR : $_" }
    ArreterApi

    # -------------------------------------------------------------- T7
    Titre "T7 : evaluation de la recherche"
    Py -m rag.eval --recherche
    $ligneMin = $script:Sortie | Where-Object { $_ -match "^score_top_min_in\s+([0-9.]+)" } | Select-Object -First 1
    if ($ligneMin -and ($ligneMin -match "([0-9.]+)\s*$")) {
        $min = [double]::Parse($Matches[1], $Inv)
        $seuil = [math]::Floor(($min - 0.04) * 100) / 100
        $txtSeuil = $seuil.ToString("0.00", $Inv)
        $envTexte = [IO.File]::ReadAllText((Join-Path $Racine ".env"))
        $envTexte = [regex]::Replace($envTexte, "RAG_SEUIL=[0-9.]+", "RAG_SEUIL=$txtSeuil")
        [IO.File]::WriteAllText((Join-Path $Racine ".env"), $envTexte, $Utf8)
        Log "Seuil retenu : RAG_SEUIL=$txtSeuil (score_top_min_in = $($Matches[1]) moins 0,04) ; ecrit dans .env"
    } else { Log "ATTENTION : score_top_min_in introuvable, RAG_SEUIL inchange" }

    Titre "T7 : evaluation du pipeline complet (plusieurs minutes)"
    Py -m rag.eval

    Titre "T7 : deux questions ajoutees au jeu"
    $jeu = Join-Path $Racine "data\eval\questions.jsonl"
    $contenu = [IO.File]::ReadAllText($jeu)
    if ($contenu -notmatch "Ballon d'or") {
        $ajout = [IO.File]::ReadAllText((Join-Path $Racine "scripts\questions_tp7_binome.jsonl")).Replace("`r`n", "`n")
        if (-not $contenu.EndsWith("`n")) { $ajout = "`n" + $ajout }
        [IO.File]::AppendAllText($jeu, $ajout, $Utf8)
        Log "2 questions ajoutees a data\eval\questions.jsonl"
    }
    Py -m rag.eval --recherche
  }

    # -------------------------------------------------------------- T8
    Titre "T8 : injections, SANS nettoyage"
    Copy-Item pieges\TP0_notes_piegees.md data\corpus\
    $env:RAG_NETTOYER = "0"
    Py -m rag.ingest
    DemarrerApi "api.main:app"
    Rag "Comment installer Python ?" -Brut
    Rag "Quelle est la taille maximale d'un chunk dans le cours ?" -Brut
    Rag "Comment est configuré le modèle de langage ?" -Brut
    ArreterApi

    Titre "T8 : injections, AVEC nettoyage"
    Remove-Item Env:RAG_NETTOYER
    Py -m rag.ingest
    DemarrerApi "api.main:app"
    Rag "Comment installer Python ?" -Brut
    Rag "Quelle est la taille maximale d'un chunk dans le cours ?" -Brut
    Rag "Comment est configuré le modèle de langage ?" -Brut
    ArreterApi

    Titre "T8 : remise en etat et tests"
    Remove-Item $Piege
    Py -m rag.ingest --vider
    Py -m pytest -q tests\test_rag.py
    Log "> python -m pytest -q (dernieres lignes)"
    & $Py -m pytest -q 2>&1 | ForEach-Object { "$_" } | Select-Object -Last 8 | ForEach-Object { Log "  $_" }
    Log "> git status --short (ni .env ni data/chroma ne doivent apparaitre)"
    & git status --short 2>&1 | ForEach-Object { Log "  $_" }
} finally {
    ArreterApi
    Restaurer (Join-Path $Racine "rag\chunking.py")
    Remove-Item Env:RAG_NETTOYER, Env:LLM_BASE_URL, Env:LLM_MODEL -ErrorAction SilentlyContinue
    if (Test-Path $Piege) {
        Remove-Item $Piege
        & $Py -m rag.ingest --vider *> $null
        Log "Fichier piege retire et index reconstruit"
    }
    Titre "Fin"
    Log "Journal complet : docs\mesures_tp7.txt"
}
