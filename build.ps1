# Builds Hog into app\build\windows\x64\runner\Release.
# Keep that whole folder together: hog.exe needs the files beside it.
#
#   .\build.ps1              build the app
#   .\build.ps1 -EngineOnly  build just engine.exe, before "flutter run"
param([switch]$EngineOnly)
$ErrorActionPreference = 'Stop'

Push-Location "$PSScriptRoot\engine"
try {
    # windowsgui stops a console window opening with the app.
    go build -ldflags '-H=windowsgui' -o build\engine.exe .
    if ($LASTEXITCODE -ne 0) { throw 'The engine did not build.' }
} finally { Pop-Location }
if ($EngineOnly) { return }

Push-Location "$PSScriptRoot\app"
try {
    # The Windows build copies engine.exe beside the app (windows\CMakeLists.txt).
    flutter build windows --release
    if ($LASTEXITCODE -ne 0) { throw 'The app did not build.' }
} finally { Pop-Location }

$release = "$PSScriptRoot\app\build\windows\x64\runner\Release"
foreach ($file in 'hog.exe', 'engine.exe') {
    if (-not (Test-Path "$release\$file")) { throw "$file is missing from $release" }
}
Write-Output "Built $release\hog.exe"
