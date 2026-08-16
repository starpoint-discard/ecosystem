# Runs the app with its configuration.
#
# `flutter run` on its own starts a build with no Supabase settings, which now
# shows a clear configuration screen rather than hanging. This wrapper exists so
# nobody has to remember the flag in the first place.
param([string]$Mode = "debug")

if (-not (Test-Path "env.json")) {
    Write-Host "env.json is missing. Copying env.example.json..." -ForegroundColor Yellow
    Copy-Item "env.example.json" "env.json"
    Write-Host "Fill in env.json, then run this again." -ForegroundColor Yellow
    exit 1
}

flutter run --$Mode --dart-define-from-file=env.json
