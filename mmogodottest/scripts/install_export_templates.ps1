param(
	[Parameter(Mandatory = $true)]
	[string]$ArchivePath
)

$ErrorActionPreference = "Stop"
$ArchivePath = (Resolve-Path -LiteralPath $ArchivePath).Path
$destination = Join-Path $env:APPDATA "Godot\export_templates\4.7.2.stable"
$neededTemplates = @(
	"version.txt",
	"android_debug.apk",
	"android_release.apk",
	"android_source.zip",
	"linux_debug.x86_64",
	"linux_release.x86_64",
	"web_nothreads_debug.zip",
	"web_nothreads_release.zip",
	"windows_debug_x86_64.exe",
	"windows_debug_x86_64_console.exe",
	"windows_release_x86_64.exe",
	"windows_release_x86_64_console.exe"
)

$archive = [System.IO.Compression.ZipFile]::OpenRead($ArchivePath)
try {
	$versionEntry = $archive.GetEntry("templates/version.txt")
	if (-not $versionEntry) {
		throw "El archivo no contiene templates/version.txt."
	}
	$versionReader = [System.IO.StreamReader]::new($versionEntry.Open())
	try {
		$version = $versionReader.ReadToEnd().Trim()
	} finally {
		$versionReader.Dispose()
	}
	if ($version -notmatch "4\.7\.2") {
		throw "Se esperaba una plantilla Godot 4.7.2; el archivo indica '$version'."
	}

	[System.IO.Directory]::CreateDirectory($destination) | Out-Null
	foreach ($templateName in $neededTemplates) {
		$entry = $archive.GetEntry("templates/$templateName")
		if (-not $entry) {
			throw "La plantilla requerida no está en el archivo: $templateName"
		}
		$destinationPath = Join-Path $destination $templateName
		$sourceStream = $entry.Open()
		try {
			$destinationStream = [System.IO.File]::Open($destinationPath, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
			try {
				$sourceStream.CopyTo($destinationStream)
			} finally {
				$destinationStream.Dispose()
			}
		} finally {
			$sourceStream.Dispose()
		}
	}
} finally {
	$archive.Dispose()
}

Write-Host "Instaladas plantillas Godot $version en $destination"
Get-ChildItem -LiteralPath $destination -File | Select-Object Name, Length
