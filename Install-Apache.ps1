# Apache Server Installer Script for Windows
# Uses BITS Transfer for reliable downloads from Apache Lounge

param(
    [string]$InstallPath = "D:\Apache24",
    [switch]$SkipVCRedist = $false,
    [switch]$ForceDownload = $false
)

# Set security protocol to support TLS 1.2
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# Variables
$DownloadUrl = "https://www.apachelounge.com/download/VS17/binaries/httpd-2.4.65-250724-Win64-VS17.zip"
$VCRedistUrl = "https://aka.ms/vs/17/release/vc_redist.x64.exe"
$ZipFile = "httpd.zip"
$VCRedistFile = "vc_redist.x64.exe"

function Write-ColorOutput {
    param(
        [string]$Message,
        [string]$Color = "White"
    )
    Write-Host $Message -ForegroundColor $Color
}

function Test-Admin {
    $currentUser = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    return $currentUser.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Download-File-BITS {
    param(
        [string]$Url,
        [string]$OutputPath,
        [string]$Description = "File"
    )
    
    try {
        Write-ColorOutput "Downloading $Description..." "Yellow"
        Write-ColorOutput "Source: $Url" "Gray"
        Write-ColorOutput "Destination: $OutputPath" "Gray"
        
        # Remove existing file if force download is specified
        if ($ForceDownload -and (Test-Path $OutputPath)) {
            Remove-Item $OutputPath -Force
        }
        
        # Use BITS Transfer for reliable download
        $bitsJob = Start-BitsTransfer -Source $Url -Destination $OutputPath -DisplayName "Downloading $Description" -Priority High -ErrorAction Stop
        
        if (Test-Path $OutputPath) {
            $fileSize = (Get-Item $OutputPath).Length / 1MB
            Write-ColorOutput "Download completed: $([math]::Round($fileSize, 2)) MB" "Green"
            return $true
        } else {
            Write-ColorOutput "Download failed - file not found" "Red"
            return $false
        }
    }
    catch {
        Write-ColorOutput "Error downloading file: $($_.Exception.Message)" "Red"
        
        # Fallback to WebClient if BITS fails
        Write-ColorOutput "Trying fallback download method..." "Yellow"
        try {
            $webClient = New-Object System.Net.WebClient
            $webClient.DownloadFile($Url, $OutputPath)
            if (Test-Path $OutputPath) {
                Write-ColorOutput "Fallback download successful!" "Green"
                return $true
            }
        }
        catch {
            Write-ColorOutput "Fallback download also failed: $($_.Exception.Message)" "Red"
        }
        
        return $false
    }
}

function Test-BITS {
    # Check if BITS is available
    try {
        $bitsService = Get-Service -Name BITS -ErrorAction Stop
        if ($bitsService.Status -ne 'Running') {
            Write-ColorOutput "Starting BITS service..." "Yellow"
            Start-Service BITS -ErrorAction SilentlyContinue
        }
        return $true
    }
    catch {
        Write-ColorOutput "BITS service not available, will use fallback methods" "Yellow"
        return $false
    }
}

function Extract-Zip {
    param(
        [string]$ZipPath,
        [string]$ExtractPath
    )
    
    try {
        Write-ColorOutput "Extracting Apache server to $ExtractPath..." "Yellow"
        
        if (-not (Test-Path $ExtractPath)) {
            New-Item -ItemType Directory -Path $ExtractPath -Force | Out-Null
        }
        
        # Check if file is a valid zip
        if (-not (Test-Path $ZipPath)) {
            Write-ColorOutput "Zip file not found: $ZipPath" "Red"
            return $false
        }
        
        # Try using Expand-Archive first (PowerShell 5+)
        try {
            Expand-Archive -Path $ZipPath -DestinationPath $ExtractPath -Force
            Write-ColorOutput "Extraction completed successfully using Expand-Archive!" "Green"
            return $true
        }
        catch {
            Write-ColorOutput "Expand-Archive failed, trying .NET method..." "Yellow"
        }
        
        # Fallback to .NET for extraction
        try {
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            [System.IO.Compression.ZipFile]::ExtractToDirectory($ZipPath, $ExtractPath)
            Write-ColorOutput "Extraction completed successfully using .NET method!" "Green"
            return $true
        }
        catch {
            Write-ColorOutput "All extraction methods failed: $($_.Exception.Message)" "Red"
            return $false
        }
    }
    catch {
        Write-ColorOutput "Error extracting zip: $($_.Exception.Message)" "Red"
        return $false
    }
}

function Install-VCRedist {
    try {
        Write-ColorOutput "Installing Visual C++ Redistributable..." "Yellow"
        
        if (-not (Test-Path $VCRedistFile)) {
            Write-ColorOutput "VC Redist file not found, skipping..." "Yellow"
            return $false
        }
        
        $process = Start-Process -FilePath $VCRedistFile -ArgumentList "/install", "/quiet", "/norestart" -Wait -PassThru
        
        if ($process.ExitCode -eq 0 -or $process.ExitCode -eq 3010) {
            Write-ColorOutput "Visual C++ Redistributable installed successfully" "Green"
            return $true
        } else {
            Write-ColorOutput "VC Redist installation completed (Exit code: $($process.ExitCode))" "Yellow"
            return $true  # Still return true as many exit codes are acceptable
        }
    }
    catch {
        Write-ColorOutput "Error installing VC Redist: $($_.Exception.Message)" "Red"
        return $false
    }
}

function Configure-Apache {
    param(
        [string]$ApachePath
    )
    
    try {
        $httpdConf = Join-Path $ApachePath "conf\httpd.conf"
        
        if (Test-Path $httpdConf) {
            Write-ColorOutput "Configuring Apache..." "Yellow"
            
            # Backup original config
            $backupConf = $httpdConf + ".backup"
            Copy-Item $httpdConf $backupConf -Force
            Write-ColorOutput "Backup created: $backupConf" "Green"
            
            # Read and modify configuration
            $content = Get-Content $httpdConf -Encoding UTF8
            
            # Update ServerRoot
            $content = $content -replace "^\s*ServerRoot\s+\`".*\`"", "ServerRoot `"$ApachePath`""
            
            # Update DocumentRoot
            $docRoot = Join-Path $ApachePath "htdocs"
            $content = $content -replace "^\s*DocumentRoot\s+\`".*\`"", "DocumentRoot `"$docRoot`""
            $content = $content -replace "<Directory\s+\`"c:/Apache24/htdocs\`">", "<Directory `"$docRoot`">"
            
            # Write modified content back
            $content | Set-Content $httpdConf -Encoding UTF8
            
            Write-ColorOutput "Basic Apache configuration completed!" "Green"
            return $true
        } else {
            Write-ColorOutput "Apache configuration file not found: $httpdConf" "Red"
            return $false
        }
    }
    catch {
        Write-ColorOutput "Error configuring Apache: $($_.Exception.Message)" "Red"
        return $false
    }
}

function Test-Apache {
    param(
        [string]$ApachePath
    )
    
    try {
        $httpdExe = Join-Path $ApachePath "bin\httpd.exe"
        
        if (Test-Path $httpdExe) {
            Write-ColorOutput "Testing Apache configuration..." "Yellow"
            
            & $httpdExe -t
            if ($LASTEXITCODE -eq 0) {
                Write-ColorOutput "Apache configuration test passed!" "Green"
                return $true
            } else {
                Write-ColorOutput "Apache configuration test failed!" "Red"
                return $false
            }
        } else {
            Write-ColorOutput "Apache executable not found: $httpdExe" "Red"
            return $false
        }
    }
    catch {
        Write-ColorOutput "Error testing Apache: $($_.Exception.Message)" "Red"
        return $false
    }
}

# Main execution
Write-ColorOutput "=== Apache HTTP Server Installer ===" "Cyan"
Write-ColorOutput "Using BITS Transfer for reliable downloads" "Green"
Write-ColorOutput "Installation path: $InstallPath" "White"

# Check BITS availability
Test-BITS | Out-Null

# Check if running as administrator
if (-not (Test-Admin)) {
    Write-ColorOutput "Warning: Not running as administrator. Service installation may fail." "Yellow"
}

try {
    # Step 1: Download Apache
    Write-ColorOutput "`nStep 1: Downloading Apache HTTP Server..." "Cyan"
    if (-not (Download-File-BITS -Url $DownloadUrl -OutputPath $ZipFile -Description "Apache HTTP Server")) {
        throw "Failed to download Apache"
    }
    
    # Step 2: Download VC Redist (if not skipped)
    if (-not $SkipVCRedist) {
        Write-ColorOutput "`nStep 2: Downloading Visual C++ Redistributable..." "Cyan"
        Download-File-BITS -Url $VCRedistUrl -OutputPath $VCRedistFile -Description "VC++ Redistributable" | Out-Null
    }
    
    # Step 3: Extract Apache
    Write-ColorOutput "`nStep 3: Extracting Apache files..." "Cyan"
    if (-not (Extract-Zip -ZipPath $ZipFile -ExtractPath $InstallPath)) {
        throw "Failed to extract Apache"
    }
    
    # Step 4: Install VC Redist (if downloaded and not skipped)
    if ((-not $SkipVCRedist) -and (Test-Path $VCRedistFile)) {
        Write-ColorOutput "`nStep 4: Installing Visual C++ Redistributable..." "Cyan"
        Install-VCRedist | Out-Null
    }
    
    # Step 5: Configure Apache
    Write-ColorOutput "`nStep 5: Configuring Apache..." "Cyan"
    if (-not (Configure-Apache -ApachePath $InstallPath)) {
        Write-ColorOutput "Configuration had issues, but continuing..." "Yellow"
    }
    
    # Step 6: Test Apache configuration
    Write-ColorOutput "`nStep 6: Testing Apache configuration..." "Cyan"
    Test-Apache -ApachePath $InstallPath | Out-Null
    
    # Display completion message
    Write-ColorOutput "`n=== Installation Completed ===" "Green"
    Write-ColorOutput "Apache has been installed to: $InstallPath" "White"
    Write-ColorOutput "`nNext steps:" "Yellow"
    Write-ColorOutput "1. Review configuration: $InstallPath\conf\httpd.conf" "White"
    Write-ColorOutput "2. Install Apache as service: '$InstallPath\bin\httpd.exe -k install'" "White"
    Write-ColorOutput "3. Start Apache service: '$InstallPath\bin\httpd.exe -k start'" "White"
    Write-ColorOutput "4. Open browser and navigate to: http://localhost" "White"
    
    # Optional: Cleanup downloaded files
    Write-ColorOutput "`nCleaning up temporary files..." "Gray"
    if (Test-Path $ZipFile) { 
        Remove-Item $ZipFile -Force -ErrorAction SilentlyContinue
        Write-ColorOutput "Removed: $ZipFile" "Gray"
    }
    if (Test-Path $VCRedistFile) { 
        Remove-Item $VCRedistFile -Force -ErrorAction SilentlyContinue
        Write-ColorOutput "Removed: $VCRedistFile" "Gray"
    }
    
}
catch {
    Write-ColorOutput "`nError during installation: $($_.Exception.Message)" "Red"
    Write-ColorOutput "Installation failed!" "Red"
    Write-ColorOutput "You can try running with -ForceDownload to retry downloads" "Yellow"
}

Write-ColorOutput "`nScript execution completed." "Cyan"