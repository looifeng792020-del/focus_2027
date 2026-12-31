$ErrorActionPreference = 'Stop'
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
  Write-Host 'Flutter was not found. Install Flutter and add it to PATH first.' -ForegroundColor Yellow
  exit 1
}
flutter create . --platforms=android,ios
flutter pub get
Write-Host 'Project setup complete. Read README.md for Supabase configuration and device build steps.' -ForegroundColor Green
