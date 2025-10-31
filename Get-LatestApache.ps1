<#
.SYNOPSIS
    Download and verify Apache Lounge VS17 Win64 zip.
.DESCRIPTION
    - Skips HTML scraping (works around Cloudflare/redirect issues).
    - Uses BITS for reliable download on PowerShell 5.1.
    - Verifies the downloaded file is a valid ZIP.
.PARAMETER Version
    Apache version in format '2.4.65-250724' (default: latest known).
.PARAMETER OutputPath
    Path to save the ZIP (default: ./apache.zip).
#>

param(
    [string]$Version = "2.4.65-250724",
    [string]$OutputPath = (Join-Path -Path $PSScriptRoot -ChildPath "apache.zip")
)

# Ensure BitsTransfer module is loaded
Import-Module BitsTransfer -ErrorAction Stop

# Build full download URL
$BaseUrl = "https://www.apachelounge.com/download/VS17/binaries/"
$ZipName = "httpd-$Version-Win64-VS17.zip"
$Url = "$BaseUrl$ZipName"

Write-Host "Downloading Apache $Version from $Url"

function Download-And-Verify {
    param(
        [string]$Url,
        [string]$Destination
    )

    try {
        # Synchronous BITS download
        Start-BitsTransfer -Source $Url -Destination $Destination -Description "Downloading Apache via BITS"
    }
    catch {
        Write-Error ("BITS download failed: {0}" -f $_)
        return $false
    }

    if (-not (Test-Path $Destination)) {
        Write-Error "Download failed; file does not exist."
        return $false
    }

    # Verify ZIP signature (PK\x03\x04)
    $signature = Get-Content -Path $Destination -Encoding Byte -TotalCount 4
    if ($signature[0] -eq 80 -and $signature[1] -eq 75 -and $signature[2] -eq 3 -and $signature[3] -eq 4) {
        Write-Host "✅ Download successful and verified ZIP: $Destination"
        return $true
    } else {
        Write-Warning "⚠ File is not a valid ZIP, removing..."
        Remove-Item $Destination -Force
        return $false
    }
}

# Download and verify
$success = Download-And-Verify -Url $Url -Destination $OutputPath

if ($success) {
    Write-Host "File ready for feed automation: $OutputPath"
    $OutputPath  # Return path for downstream automation
} else {
    Write-Error "❌ Download or verification failed."
    exit 1
}
