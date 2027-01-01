param(
    [string]$ApiBaseUrl = "https://pmms-api-w6at.vercel.app/",
    [string]$AndroidSigningKeyPath = (Join-Path $env:USERPROFILE ".android\debug.keystore")
)

$ErrorActionPreference = "Stop"
$projectRoot = (Resolve-Path -LiteralPath $PSScriptRoot).Path
$projectDrive = (Split-Path -Qualifier $projectRoot).ToUpperInvariant()
if ($projectDrive -ne "D:") {
    throw "APK builds are restricted to D:. Project path resolved to $projectRoot"
}

$buildHome = Join-Path $projectRoot ".codex-build"
$pubCache = Join-Path $buildHome "pub-cache"
$gradleHome = Join-Path $buildHome "gradle-home"
$tempHome = Join-Path $buildHome "temp"
$javaHome = Join-Path $buildHome "java-home"
$androidUserHome = Join-Path $buildHome "android-user-home"

foreach ($directory in @($buildHome, $pubCache, $gradleHome, $tempHome, $javaHome, $androidUserHome)) {
    New-Item -ItemType Directory -Path $directory -Force | Out-Null
}

if (-not (Test-Path -LiteralPath $AndroidSigningKeyPath -PathType Leaf)) {
    throw "Android signing key was not found at $AndroidSigningKeyPath. Use the key whose SHA-256 fingerprint is registered by the PMMS API."
}
Copy-Item -LiteralPath $AndroidSigningKeyPath -Destination (Join-Path $androidUserHome "debug.keystore") -Force
$gradleAndroidHome = Join-Path $javaHome ".android"
New-Item -ItemType Directory -Path $gradleAndroidHome -Force | Out-Null
# Android Gradle Plugin resolves its default debug signing key from Java's user.home.
Copy-Item -LiteralPath $AndroidSigningKeyPath -Destination (Join-Path $gradleAndroidHome "debug.keystore") -Force

$env:PUB_CACHE = $pubCache
$env:GRADLE_USER_HOME = $gradleHome
$env:TEMP = $tempHome
$env:TMP = $tempHome
$env:ANDROID_USER_HOME = $androidUserHome
$env:JAVA_TOOL_OPTIONS = "-Duser.home=`"$javaHome`""

$localProperties = Join-Path $projectRoot "android\local.properties"
$sdkLine = Get-Content -LiteralPath $localProperties | Where-Object { $_ -match '^sdk\.dir=' } | Select-Object -First 1
if ($sdkLine) {
    $env:ANDROID_HOME = ($sdkLine -replace '^sdk\.dir=', '').Replace('\\', '\')
    $env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
}

$flutterLine = Get-Content -LiteralPath $localProperties | Where-Object { $_ -match '^flutter\.sdk=' } | Select-Object -First 1
if (-not $flutterLine) {
    throw "flutter.sdk is missing from android/local.properties."
}
$flutterSdk = ($flutterLine -replace '^flutter\.sdk=', '').Replace('\\', '\')
$flutterCommand = Join-Path $flutterSdk "bin\flutter.bat"
if (-not (Test-Path -LiteralPath $flutterCommand)) {
    throw "Flutter SDK was not found at $flutterSdk"
}

Push-Location $projectRoot
try {
    & $flutterCommand pub get
    if ($LASTEXITCODE -ne 0) {
        throw "flutter pub get failed with exit code $LASTEXITCODE"
    }

    & $flutterCommand build apk --release --dart-define="PMMS_API_BASE_URL=$ApiBaseUrl"
    if ($LASTEXITCODE -ne 0) {
        throw "Release APK build failed with exit code $LASTEXITCODE"
    }

    $apkPath = Join-Path $projectRoot "build\app\outputs\flutter-apk\app-release.apk"
    Write-Output "Release APK: $apkPath"
} finally {
    Pop-Location
}
