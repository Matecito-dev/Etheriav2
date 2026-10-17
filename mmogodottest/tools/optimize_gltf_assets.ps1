[CmdletBinding(SupportsShouldProcess = $true)]
param(
	[Parameter(Mandatory = $true, ValueFromPipeline = $true)]
	[string[]]$InputFiles,
	[string]$OutputRoot = "assets/optimized/gltfpack-v1.3",
	[switch]$Force
)

begin {
	$ErrorActionPreference = "Stop"
	$projectRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot ".."))
	$sourceRoot = [IO.Path]::GetFullPath((Join-Path $projectRoot "assets/3d"))
	$outputRootPath = [IO.Path]::GetFullPath((Join-Path $projectRoot $OutputRoot))
	$toolPath = [IO.Path]::GetFullPath((Join-Path $projectRoot "tools/external/meshoptimizer-v1.3/gltfpack.exe"))
	$expectedToolHash = "a082a0db2332908133100332caeeddaa304afcf5e8094adc755ebdea8c720984"
	$pathSeparator = [string][IO.Path]::DirectorySeparatorChar
	$manifestItems = [Collections.Generic.List[object]]::new()
	$processedCount = 0

	function Get-RelativePath([string]$basePath, [string]$targetPath) {
		$baseWithSeparator = $basePath.TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar) + $pathSeparator
		$baseUri = [Uri]::new($baseWithSeparator)
		$targetUri = [Uri]::new([IO.Path]::GetFullPath($targetPath))
		return [Uri]::UnescapeDataString($baseUri.MakeRelativeUri($targetUri).ToString()).Replace("/", $pathSeparator)
	}

	function Get-RelativeUri([string]$baseDirectory, [string]$targetPath) {
		$baseWithSeparator = [IO.Path]::GetFullPath($baseDirectory).TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar) + $pathSeparator
		$baseUri = [Uri]::new($baseWithSeparator)
		$targetUri = [Uri]::new([IO.Path]::GetFullPath($targetPath))
		return $baseUri.MakeRelativeUri($targetUri).ToString()
	}

	function Read-GlbDocument([string]$path) {
		$bytes = [IO.File]::ReadAllBytes($path)
		if ($bytes.Length -lt 20 -or [BitConverter]::ToUInt32($bytes, 0) -ne [Convert]::ToUInt32("46546C67", 16)) { throw "El GLB tiene una cabecera inválida: $path" }
		if ([BitConverter]::ToUInt32($bytes, 4) -ne 2) { throw "Solo se admite GLB 2.0: $path" }
		$jsonLength = [BitConverter]::ToUInt32($bytes, 12)
		if ([BitConverter]::ToUInt32($bytes, 16) -ne [Convert]::ToUInt32("4E4F534A", 16) -or $jsonLength -le 0 -or $jsonLength -gt ($bytes.Length - 20)) { throw "El primer chunk JSON del GLB es inválido: $path" }
		$json = [Text.Encoding]::UTF8.GetString($bytes, 20, [int]$jsonLength).Trim([char]0, [char]32)
		return ($json | ConvertFrom-Json)
	}

	function Write-GlbDocument([string]$path, $document) {
		$bytes = [IO.File]::ReadAllBytes($path)
		$oldJsonLength = [int][BitConverter]::ToUInt32($bytes, 12)
		$json = ConvertTo-Json -InputObject $document -Depth 100 -Compress
		$jsonBytes = [Text.Encoding]::UTF8.GetBytes($json)
		$paddedJsonLength = [int]([Math]::Ceiling($jsonBytes.Length / 4.0) * 4)
		$oldJsonEnd = 20 + $oldJsonLength
		$tailLength = $bytes.Length - $oldJsonEnd
		$newBytes = [byte[]]::new(20 + $paddedJsonLength + $tailLength)
		[BitConverter]::GetBytes([Convert]::ToUInt32("46546C67", 16)).CopyTo($newBytes, 0)
		[BitConverter]::GetBytes([uint32]2).CopyTo($newBytes, 4)
		[BitConverter]::GetBytes([uint32]$newBytes.Length).CopyTo($newBytes, 8)
		[BitConverter]::GetBytes([uint32]$paddedJsonLength).CopyTo($newBytes, 12)
		[BitConverter]::GetBytes([Convert]::ToUInt32("4E4F534A", 16)).CopyTo($newBytes, 16)
		[Array]::Copy($jsonBytes, 0, $newBytes, 20, $jsonBytes.Length)
		for ($index = 20 + $jsonBytes.Length; $index -lt 20 + $paddedJsonLength; $index++) { $newBytes[$index] = 0x20 }
		if ($tailLength -gt 0) { [Array]::Copy($bytes, $oldJsonEnd, $newBytes, 20 + $paddedJsonLength, $tailLength) }
		[IO.File]::WriteAllBytes($path, $newBytes)
	}

	function Assert-ProjectPath([string]$path, [string]$dependencyKind) {
		$fullPath = [IO.Path]::GetFullPath($path)
		$relativePath = Get-RelativePath $projectRoot $fullPath
		if ([IO.Path]::IsPathRooted($relativePath) -or $relativePath -eq ".." -or $relativePath.StartsWith("..$pathSeparator", [StringComparison]::Ordinal)) {
			throw "La dependencia $dependencyKind debe estar dentro del proyecto Godot: $fullPath"
		}
		return $fullPath
	}

	function Remove-StagingDirectory([string]$stagingPath) {
		if ([string]::IsNullOrWhiteSpace($stagingPath) -or -not (Test-Path -LiteralPath $stagingPath -PathType Container)) { return }
		$fullPath = [IO.Path]::GetFullPath($stagingPath)
		$tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)
		$parent = [IO.Path]::GetDirectoryName($fullPath).TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)
		$name = [IO.Path]::GetFileName($fullPath)
		if (-not [string]::Equals($parent, $tempRoot, [StringComparison]::OrdinalIgnoreCase) -or $name -notmatch '^etheria-gltfpack-v1\.3-[0-9a-f]{32}$') {
			throw "No se limpió una carpeta temporal fuera del destino validado: $fullPath"
		}
		[IO.Directory]::Delete($fullPath, $true)
	}

	function Resolve-ExternalUri([string]$uri, [string]$baseDirectory) {
		if ([string]::IsNullOrWhiteSpace($uri) -or $uri.StartsWith("data:", [StringComparison]::OrdinalIgnoreCase)) { return $null }
		$cleanUri = [Uri]::UnescapeDataString(($uri -split '[?#]', 2)[0])
		$parsedUri = $null
		if ([Uri]::TryCreate($cleanUri, [UriKind]::Absolute, [ref]$parsedUri)) {
			if ($parsedUri.IsFile) { return [IO.Path]::GetFullPath($parsedUri.LocalPath) }
			throw "No se procesa una dependencia remota del modelo: $uri"
		}
		$localPath = $cleanUri.Replace('/', [IO.Path]::DirectorySeparatorChar)
		return [IO.Path]::GetFullPath((Join-Path $baseDirectory $localPath))
	}

	if (-not (Test-Path -LiteralPath $toolPath -PathType Leaf)) { throw "No se encontró gltfpack v1.3 en $toolPath" }
	$actualToolHash = (Get-FileHash -LiteralPath $toolPath -Algorithm SHA256).Hash.ToLowerInvariant()
	if ($actualToolHash -ne $expectedToolHash) { throw "El hash de gltfpack.exe no coincide con la versión verificada v1.3." }

	$relativeOutputRoot = Get-RelativePath $projectRoot $outputRootPath
	if ([IO.Path]::IsPathRooted($relativeOutputRoot) -or $relativeOutputRoot -eq ".." -or $relativeOutputRoot.StartsWith("..$pathSeparator", [StringComparison]::Ordinal)) {
		throw "La carpeta de salida debe permanecer dentro del proyecto Godot."
	}
	if ($outputRootPath -eq $sourceRoot -or $outputRootPath.StartsWith("$sourceRoot$pathSeparator", [StringComparison]::OrdinalIgnoreCase)) {
		throw "La salida no puede estar dentro de assets/3d, que contiene los originales."
	}

	$manifestPath = Join-Path $outputRootPath "manifest.json"
	if (Test-Path -LiteralPath $manifestPath -PathType Leaf) {
		$existingManifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
		foreach ($existingItem in @($existingManifest.assets)) {
			if ($null -ne $existingItem) { $manifestItems.Add($existingItem) }
		}
	}
}

process {
	foreach ($inputFile in $InputFiles) {
		$sourcePath = if ([IO.Path]::IsPathRooted($inputFile)) {
			[IO.Path]::GetFullPath($inputFile)
		} else {
			[IO.Path]::GetFullPath((Join-Path $projectRoot $inputFile))
		}
		if (-not (Test-Path -LiteralPath $sourcePath -PathType Leaf)) { throw "No existe el modelo indicado: $inputFile" }
		$extension = [IO.Path]::GetExtension($sourcePath).ToLowerInvariant()
		if ($extension -notin @(".glb", ".gltf")) { throw "Solo se aceptan archivos .glb o .gltf: $sourcePath" }

		$relativeSource = Get-RelativePath $sourceRoot $sourcePath
		if ([IO.Path]::IsPathRooted($relativeSource) -or $relativeSource -eq ".." -or $relativeSource.StartsWith("..$pathSeparator", [StringComparison]::Ordinal)) {
			throw "El original debe pertenecer a assets/3d: $sourcePath"
		}

		$relativeDirectory = [IO.Path]::GetDirectoryName($relativeSource)
		$outputDirectory = if ([string]::IsNullOrEmpty($relativeDirectory)) { $outputRootPath } else { Join-Path $outputRootPath $relativeDirectory }
		$outputExtension = if ($extension -eq ".gltf") { ".gltf" } else { ".glb" }
		$outputPath = Join-Path $outputDirectory (([IO.Path]::GetFileNameWithoutExtension($sourcePath)) + ".opt" + $outputExtension)
		$outputBinaryPath = if ($extension -eq ".gltf") { [IO.Path]::ChangeExtension($outputPath, ".bin") } else { $null }
		if ((Test-Path -LiteralPath $outputPath) -and -not $Force) { throw "La copia optimizada ya existe; usá -Force para reemplazar solo esa salida: $outputPath" }
		New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null

		$sourceDependencies = [Collections.Generic.List[string]]::new()
		$sourceDependencies.Add($sourcePath)
		$inputDocument = $null
		if ($extension -eq ".gltf") {
			$inputDocument = Get-Content -LiteralPath $sourcePath -Raw | ConvertFrom-Json
		} else {
			$inputDocument = Read-GlbDocument $sourcePath
		}
		if ($extension -eq ".gltf") {
			foreach ($buffer in @($inputDocument.buffers)) {
				$dependencyPath = Resolve-ExternalUri ([string]$buffer.uri) ([IO.Path]::GetDirectoryName($sourcePath))
				if ($null -ne $dependencyPath) {
					$dependencyPath = Assert-ProjectPath $dependencyPath "binario"
					if (-not (Test-Path -LiteralPath $dependencyPath -PathType Leaf)) { throw "Falta el buffer del modelo: $dependencyPath" }
					$sourceDependencies.Add($dependencyPath)
				}
			}
		}
		foreach ($image in @($inputDocument.images)) {
			$imagePath = Resolve-ExternalUri ([string]$image.uri) ([IO.Path]::GetDirectoryName($sourcePath))
			if ($null -ne $imagePath) { $imagePath = Assert-ProjectPath $imagePath "textura" }
			if ($null -ne $imagePath -and -not (Test-Path -LiteralPath $imagePath -PathType Leaf)) { throw "Falta una textura del modelo: $imagePath" }
			if ($null -ne $imagePath -and -not $sourceDependencies.Contains($imagePath)) { $sourceDependencies.Add($imagePath) }
		}

		if (-not $PSCmdlet.ShouldProcess($outputPath, "Optimizar una copia de $relativeSource con gltfpack v1.3")) { continue }
		$tempWorkDirectory = Join-Path ([IO.Path]::GetTempPath()) ("etheria-gltfpack-v1.3-" + [Guid]::NewGuid().ToString("N"))
		$tempBase = Join-Path $tempWorkDirectory (([IO.Path]::GetFileNameWithoutExtension($sourcePath)) + ".opt.working")
		$tempPath = $tempBase + $outputExtension
		$tempBinaryPath = if ($extension -eq ".gltf") { [IO.Path]::ChangeExtension($tempPath, ".bin") } else { $null }
		New-Item -ItemType Directory -Path $tempWorkDirectory -Force | Out-Null
		try {

		$gltfpackArgs = @("-i", $sourcePath, "-o", $tempPath, "-noq", "-kn", "-km", "-ke")
		if ($extension -eq ".gltf") { $gltfpackArgs += "-tr" }
		& $toolPath @gltfpackArgs
		if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $tempPath -PathType Leaf)) {
			throw "gltfpack falló al procesar $relativeSource (código $LASTEXITCODE). Se conservaron intactos el original y cualquier copia publicada."
		}

		$outputDependencies = [Collections.Generic.List[string]]::new()
		if ($extension -eq ".gltf") {
			$outputDocument = Get-Content -LiteralPath $tempPath -Raw | ConvertFrom-Json
			if (@($outputDocument.buffers).Count -ne 1) { throw "Se esperaba un buffer binario en la salida optimizada de $relativeSource." }
			if (@($outputDocument.images).Count -ne @($inputDocument.images).Count) { throw "Cambió la lista de texturas de $relativeSource; no se publica la copia por seguridad." }
			for ($imageIndex = 0; $imageIndex -lt @($outputDocument.images).Count; $imageIndex++) {
				$outputImage = $outputDocument.images[$imageIndex]
				$sourceImage = $inputDocument.images[$imageIndex]
				if ($null -eq $outputImage.uri -or [string]$outputImage.uri -match '^data:') { continue }
				$sourceImagePath = Resolve-ExternalUri ([string]$sourceImage.uri) ([IO.Path]::GetDirectoryName($sourcePath))
				if ($null -eq $sourceImagePath) { throw "No se pudo resolver una textura externa de $relativeSource." }
				$outputImage.uri = Get-RelativeUri $outputDirectory $sourceImagePath
				if (-not $outputDependencies.Contains($sourceImagePath)) { $outputDependencies.Add($sourceImagePath) }
			}
			$outputDocument.buffers[0].uri = [IO.Path]::GetFileName($outputBinaryPath)
			$json = ConvertTo-Json -InputObject $outputDocument -Depth 100 -Compress
			[IO.File]::WriteAllText($tempPath, $json, [Text.UTF8Encoding]::new($false))
			if (-not (Test-Path -LiteralPath $tempBinaryPath -PathType Leaf)) { throw "gltfpack no generó el buffer esperado para $relativeSource." }
			$outputDependencies.Add($tempPath)
			$outputDependencies.Add($tempBinaryPath)
		} else {
			$outputDocument = Read-GlbDocument $tempPath
			if (@($outputDocument.images).Count -ne @($inputDocument.images).Count) { throw "Cambió la lista de texturas de $relativeSource; no se publica la copia por seguridad." }
			for ($imageIndex = 0; $imageIndex -lt @($outputDocument.images).Count; $imageIndex++) {
				$outputImage = $outputDocument.images[$imageIndex]
				$sourceImage = $inputDocument.images[$imageIndex]
				if ($null -eq $outputImage.uri -or [string]$outputImage.uri -match '^data:') { continue }
				$sourceImagePath = Resolve-ExternalUri ([string]$sourceImage.uri) ([IO.Path]::GetDirectoryName($sourcePath))
				if ($null -eq $sourceImagePath) { throw "No se pudo resolver una textura externa de $relativeSource." }
				$outputImage.uri = Get-RelativeUri $outputDirectory $sourceImagePath
				if (-not $outputDependencies.Contains($sourceImagePath)) { $outputDependencies.Add($sourceImagePath) }
			}
			Write-GlbDocument $tempPath $outputDocument
			$outputDependencies.Add($tempPath)
		}

		if ((Test-Path -LiteralPath $outputPath) -and -not $Force) { throw "La salida apareció durante el proceso y no se sobrescribió: $outputPath" }
		if ($extension -eq ".gltf") {
			if ((Test-Path -LiteralPath $outputBinaryPath) -and -not $Force) { throw "El buffer de salida ya existe; usá -Force: $outputBinaryPath" }
			if (Test-Path -LiteralPath $outputBinaryPath) { Move-Item -LiteralPath $tempBinaryPath -Destination $outputBinaryPath -Force } else { Move-Item -LiteralPath $tempBinaryPath -Destination $outputBinaryPath }
		}
		if (Test-Path -LiteralPath $outputPath) { Move-Item -LiteralPath $tempPath -Destination $outputPath -Force } else { Move-Item -LiteralPath $tempPath -Destination $outputPath }

		$sourceBytes = [long]0
		foreach ($dependency in $sourceDependencies) { $sourceBytes += (Get-Item -LiteralPath $dependency).Length }
		$outputBytes = [long]0
		$publishedDependencies = if ($extension -eq ".gltf") { @($outputPath, $outputBinaryPath) + @($outputDependencies | Where-Object { $_ -notin @($tempPath, $tempBinaryPath) }) } else { @($outputPath) + @($outputDependencies | Where-Object { $_ -ne $tempPath }) }
		foreach ($dependency in $publishedDependencies) { $outputBytes += (Get-Item -LiteralPath $dependency).Length }
		$savingsPercent = if ($sourceBytes -gt 0) { [Math]::Round((1.0 - ($outputBytes / [double]$sourceBytes)) * 100.0, 2) } else { 0.0 }
		$sourceFileRecords = @($sourceDependencies | ForEach-Object { [PSCustomObject]@{ path = (Get-RelativePath $projectRoot $_).Replace("\", "/"); sha256 = (Get-FileHash -LiteralPath $_ -Algorithm SHA256).Hash.ToLowerInvariant() } })
		$outputFileRecords = @($publishedDependencies | ForEach-Object { [PSCustomObject]@{ path = (Get-RelativePath $projectRoot $_).Replace("\", "/"); sha256 = (Get-FileHash -LiteralPath $_ -Algorithm SHA256).Hash.ToLowerInvariant() } })
		$record = [PSCustomObject]@{
			source = $relativeSource.Replace("\", "/")
			sourceFiles = $sourceFileRecords
			optimized = (Get-RelativePath $projectRoot $outputPath).Replace("\", "/")
			optimizedFiles = $outputFileRecords
			sourceBytes = $sourceBytes
			optimizedBytes = $outputBytes
			sizeChangePercent = $savingsPercent
			tool = "meshoptimizer/gltfpack v1.3"
			toolSha256 = $actualToolHash
			arguments = @("-noq", "-kn", "-km", "-ke") + $(if ($extension -eq ".gltf") { @("-tr") } else { @() })
			createdAtUtc = [DateTime]::UtcNow.ToString("o")
		}
		foreach ($previousRecord in @($manifestItems.ToArray())) { if ($previousRecord.source -eq $record.source) { [void]$manifestItems.Remove($previousRecord) } }
		$manifestItems.Add($record)
		$processedCount++

		[PSCustomObject]@{
			source = $record.source
			optimized = $record.optimized
			sourceMiB = [Math]::Round($sourceBytes / 1MB, 3)
			optimizedMiB = [Math]::Round($outputBytes / 1MB, 3)
			sizeChangePercent = $savingsPercent
		}
		} finally {
			Remove-StagingDirectory $tempWorkDirectory
		}
	}
}

end {
	if ($processedCount -gt 0) {
		New-Item -ItemType Directory -Path $outputRootPath -Force | Out-Null
		$manifest = [PSCustomObject]@{ tool = "meshoptimizer/gltfpack v1.3"; format = 2; assets = @($manifestItems.ToArray()) }
		$json = ConvertTo-Json -InputObject $manifest -Depth 100
		[IO.File]::WriteAllText($manifestPath, $json + [Environment]::NewLine, [Text.UTF8Encoding]::new($false))
	}
}
