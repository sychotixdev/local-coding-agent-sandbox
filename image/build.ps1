# Builds the sandbox image on a computer with Docker Desktop. Only the person who maintains the kit runs this.
# It makes image\agent-base.tar, and shows the two lines for team.env.
$ErrorActionPreference = 'Stop'
trap { Write-Host "`nStopped: $_" -ForegroundColor Red; exit 1 }
$name = "agent-base:$(Get-Date -Format 'yyyyMMdd-HHmm')"
$file = "$PSScriptRoot\agent-base.tar"
docker build --pull --no-cache -t $name $PSScriptRoot
if ($LASTEXITCODE) { throw 'The image could not be built. Is Docker Desktop running?' }
docker save -o $file $name
if ($LASTEXITCODE) { throw "The image could not be saved to $file." }
Write-Host "`nMade $file. Put these lines in team.env:`n" -ForegroundColor Green
Write-Host "SBX_IMAGE=$name"
Write-Host "SBX_IMAGE_SHA256=$((Get-FileHash $file).Hash.ToLower())"
