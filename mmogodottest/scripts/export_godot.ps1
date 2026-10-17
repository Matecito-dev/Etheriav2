param(
	[Parameter(Mandatory = $true)]
	[ValidateSet("Windows Desktop", "Linux Desktop", "Web", "Android APK", "Android AAB")]
	[string]$Preset,
	[ValidateSet("debug", "release")]
	[string]$Configuration = "debug",
	[string]$OutputPath,
	[string]$GodotPath = $env:GODOT_BIN
)

$ErrorActionPreference = "Stop"
$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path

if ([string]::IsNullOrWhiteSpace($GodotPath)) {
	$godotCommand = Get-Command "godot" -ErrorAction SilentlyContinue
	if ($godotCommand) {
		$GodotPath = $godotCommand.Source
	} else {
		$downloadDirectory = Join-Path $env:USERPROFILE "Downloads\Godot_v4.7.2-stable_win64.exe"
		$downloadedConsole = Join-Path $downloadDirectory "Godot_v4.7.2-stable_win64_console.exe"
		$downloadedBinary = Join-Path $downloadDirectory "Godot_v4.7.2-stable_win64.exe"
		if (Test-Path -LiteralPath $downloadedConsole -PathType Leaf) {
			$GodotPath = $downloadedConsole
		} elseif (Test-Path -LiteralPath $downloadedBinary -PathType Leaf) {
			$GodotPath = $downloadedBinary
		} elseif (Test-Path -LiteralPath $downloadDirectory -PathType Leaf) {
			$GodotPath = $downloadDirectory
		} else {
			throw "Godot no está en PATH. Define GODOT_BIN o pasa -GodotPath con el ejecutable Godot 4.7.2."
		}
	}
}
if (Test-Path -LiteralPath $GodotPath -PathType Container) {
	$consoleCandidate = Join-Path $GodotPath "Godot_v4.7.2-stable_win64_console.exe"
	$binaryCandidate = Join-Path $GodotPath "Godot_v4.7.2-stable_win64.exe"
	if (Test-Path -LiteralPath $consoleCandidate -PathType Leaf) {
		$GodotPath = $consoleCandidate
	} else {
		$GodotPath = $binaryCandidate
	}
} elseif ((Split-Path -Leaf $GodotPath) -eq "Godot_v4.7.2-stable_win64.exe") {
	$consoleCandidate = Join-Path (Split-Path -Parent $GodotPath) "Godot_v4.7.2-stable_win64_console.exe"
	if (Test-Path -LiteralPath $consoleCandidate -PathType Leaf) {
		$GodotPath = $consoleCandidate
	}
}
if (-not (Test-Path -LiteralPath $GodotPath -PathType Leaf)) {
	throw "No existe el ejecutable Godot indicado: $GodotPath"
}

$presetConfig = Join-Path $projectRoot "export_presets.cfg"
if (-not (Test-Path -LiteralPath $presetConfig -PathType Leaf)) {
	throw "Falta export_presets.cfg en $projectRoot"
}
if (-not (Select-String -Path $presetConfig -SimpleMatch ('name="' + $Preset + '"') -Quiet)) {
	throw "El preset '$Preset' no está definido en export_presets.cfg."
}

$versionedTemplateRoot = Join-Path $env:APPDATA "Godot\export_templates\4.7.2.stable"
$templateFile = switch ($Preset) {
	"Windows Desktop" { if ($Configuration -eq "release") { "windows_release_x86_64.exe" } else { "windows_debug_x86_64.exe" } }
	"Linux Desktop" { if ($Configuration -eq "release") { "linux_release.x86_64" } else { "linux_debug.x86_64" } }
	"Web" { if ($Configuration -eq "release") { "web_nothreads_release.zip" } else { "web_nothreads_debug.zip" } }
	"Android APK" { if ($Configuration -eq "release") { "android_release.apk" } else { "android_debug.apk" } }
	"Android AAB" { if ($Configuration -eq "release") { "android_release.apk" } else { "android_debug.apk" } }
}
if (-not (Test-Path -LiteralPath (Join-Path $versionedTemplateRoot $templateFile) -PathType Leaf)) {
	throw "Falta la plantilla Godot 4.7.2 '$templateFile'. Instálala desde Editor > Manage Export Templates (solo plataformas necesarias)."
}

if ($Preset -like "Android *") {
	if ([string]::IsNullOrWhiteSpace($env:ANDROID_HOME) -and [string]::IsNullOrWhiteSpace($env:ANDROID_SDK_ROOT)) {
		throw "Configura ANDROID_HOME o ANDROID_SDK_ROOT con la ruta del Android SDK."
	}
	if ([string]::IsNullOrWhiteSpace($env:JAVA_HOME) -or -not (Test-Path -LiteralPath (Join-Path $env:JAVA_HOME "bin\java.exe"))) {
		throw "Configura JAVA_HOME con un JDK válido (JDK 17 o superior)."
	}
	if ($Preset -eq "Android AAB" -and -not (Test-Path -LiteralPath (Join-Path $projectRoot "android\build\build.gradle"))) {
		throw "Falta el proyecto Gradle de Android. En Godot usa Project > Install Android Build Template y vuelve a exportar."
	}
	if ($Preset -eq "Android AAB" -and -not (Test-Path -LiteralPath (Join-Path $projectRoot "android\build\assetPackInstallTime\build.gradle"))) {
		throw "Falta android/build/assetPackInstallTime/build.gradle. Vuelve a instalar el Android Build Template completo antes de exportar el AAB."
	}
	if ($Configuration -eq "release") {
		$releaseKeystore = $env:GODOT_ANDROID_KEYSTORE_RELEASE_PATH
		if ([string]::IsNullOrWhiteSpace($releaseKeystore) -or -not (Test-Path -LiteralPath $releaseKeystore -PathType Leaf)) {
			throw "El export de Android release requiere GODOT_ANDROID_KEYSTORE_RELEASE_PATH apuntando a un keystore existente."
		}
		if ([string]::IsNullOrWhiteSpace($env:GODOT_ANDROID_KEYSTORE_RELEASE_USER) -or [string]::IsNullOrWhiteSpace($env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD)) {
			throw "El export de Android release requiere GODOT_ANDROID_KEYSTORE_RELEASE_USER y GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD."
		}
	}
}

if ([string]::IsNullOrWhiteSpace($OutputPath)) {
	$OutputPath = switch ($Preset) {
		"Windows Desktop" { "builds/windows/Etheria.exe" }
		"Linux Desktop" { "builds/linux/Etheria.x86_64" }
		"Web" { "builds/web/index.html" }
		"Android APK" { if ($Configuration -eq "release") { "builds/android/Etheria.apk" } else { "builds/android/Etheria-debug.apk" } }
		"Android AAB" { if ($Configuration -eq "release") { "builds/android/Etheria.aab" } else { "builds/android/Etheria-debug.aab" } }
	}
}
if (-not [System.IO.Path]::IsPathRooted($OutputPath)) {
	$OutputPath = Join-Path $projectRoot $OutputPath
}
$outputDirectory = Split-Path -Parent $OutputPath
if (-not (Test-Path -LiteralPath $outputDirectory)) {
	New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
}

$exportFlag = if ($Configuration -eq "release") { "--export-release" } else { "--export-debug" }
Write-Host "Exportando '$Preset' ($Configuration) con Godot 4.7.2..."
& $GodotPath --quiet --headless --path $projectRoot $exportFlag $Preset $OutputPath
if ($LASTEXITCODE -ne 0) {
	throw "Godot terminó con código $LASTEXITCODE; no se considera un export válido."
}
if (-not (Test-Path -LiteralPath $OutputPath -PathType Leaf)) {
	throw "Godot terminó sin error pero no creó el archivo esperado: $OutputPath"
}
if ((Get-Item -LiteralPath $OutputPath).Length -le 0) {
	throw "Godot creó un archivo vacío, no se considera un export válido: $OutputPath"
}
Write-Host "Export correcto: $OutputPath"
