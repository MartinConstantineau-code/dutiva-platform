# Runs tool/deploy_web.sh from Windows PowerShell, through Git Bash, with
# its stderr merged inside bash. Windows PowerShell 5.1 counts any stderr
# text from a program as an error, and the Vercel CLI writes its progress
# there, so a deploy run with `2>&1` in PowerShell looked failed when it
# was not. This passes the script's own exit code through instead.
#
#   tool\deploy_web.ps1 --no-react-build --prod   (same options as the .sh)
$bash = Join-Path $env:ProgramFiles 'Git\bin\bash.exe'
if (-not (Test-Path $bash)) { Write-Error "deploy_web: Git Bash not found at $bash"; exit 1 }
# Windows PowerShell 5.1 breaks double quotes inside a program's
# arguments, so no command line is built here: the repo becomes the working
# directory (CHERE_INVOKING keeps Git Bash's login shell there) and each
# option goes to bash as its own argument.
Set-Location (Split-Path -Parent $PSScriptRoot)
$env:CHERE_INVOKING = '1'
& $bash -lc 'exec tool/deploy_web.sh ${1+$@} 2>&1' deploy_web @args
exit $LASTEXITCODE
