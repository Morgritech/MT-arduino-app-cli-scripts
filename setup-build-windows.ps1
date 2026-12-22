Write-Host ""

# Check admin privileges.
<#
$Identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$Principal = [Security.Principal.WindowsPrincipal]::new($Identity)
if (-not $Principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator))
{
  Write-Error "Please run as administrator."
  Write-Host ""
  exit 1
}
#>

# Check the script is being run from the project root directory (contains the python folder).
if (-not (Test-Path "python")) {
  Write-Error "This script must be run from the project root directory."
  Write-Host ""
  exit 1
}

# Colours.

$ErrorColour = [ConsoleColor]::Red
$SuccessColour = [ConsoleColor]::Green
#$WarningColour = [ConsoleColor]::Yellow
$SubHeadingColour = [ConsoleColor]::Blue
#$DebugColour = [ConsoleColor]::Magenta
$HeadingColour = [ConsoleColor]::Cyan

# Directories and files.
# Use Join-Path as it handles path separators automatically,
# e.g., "out\arduino.cfg" (Linux) or "out/arduino.cfg" (Windows).
# Except for host paths since that requires /.

$ScriptName = Split-Path $PSCommandPath -Leaf

$ProjectName = Split-Path (Get-Location) -Leaf

$ConfigDir = "out"
$ConfigFile = Join-Path $ConfigDir "arduino.cfg"

$SshDir = Join-Path $HOME ".ssh" # C:\Users\<username>\.ssh
$DefaultKey = Join-Path $SshDir "arduino_key"

$PythonRequirements = "requirements.txt"
$PythonDir = "python"
$SketchDir = "sketch"
$BuildDir = "build"

# File listing the arduino boards (in the form of FQBN). Cores will be extracted from the FQBN.
$BoardsFile = "arduino-boards.txt"

# File listing the arduino libraries (in the form of "library_name@version_number").
$LibrariesFile = "arduino-libs.txt"

# /home/arduino is the default home directory on the Arduino host.
# This value will be updated dynamically based on the config file created during setup.
$script:HostAppDir = "/home/arduino/ArduinoApps"
$script:HostProjectDir = "$HostAppDir/$($ProjectName.ToLower())"
$script:HostProjectPythonDir = "$HostProjectDir/$PythonDir"
$script:HostProjectSketchDir = "$HostProjectDir/$SketchDir"

# Command-line parameters.

$CmdSetup   = "-setup"
$InputUsername = "<username>"
$InputHost  = "<host IP address or name>"
$CmdBuild  = "-build"
$CmdRun     = "-run"
$ArgLogs    = "--logs"
$ArgMonitor = "--monitor"
$CmdStop    = "-stop"
$CmdStatus  = "-status"
$CmdLogs    = "-logs"
$CmdMonitor = "-monitor"
$CmdClear   = "-clear"
$CmdCli  = "-cli"
$CmdHelp    = "-help"

# Functions.

function Start-Setup {
  param(
    [string]$Username,
    [string]$HostId
  )

  if ((-not $Username) -or (-not $HostId)) {
    Write-Host "Error: Missing mandatory inputs: $InputUsername $InputHost." -ForegroundColor $ErrorColour
    Write-Host ""
    Show-Help
    exit 1
  }

  Write-Host "...Setting up SSH connection to the Arduino..." -ForegroundColor $HeadingColour
  Write-Host ""

  Write-Host "...Installing SSHPass..."
  Write-Host ""

  winget install --accept-package-agreements --accept-source-agreements -e --id chuccp.win-sshpass
  Write-Host ""

  # C:\Users\<username>\AppData\Local\Microsoft\WinGet\Packages\chuccp.win-sshpass_Microsoft.Winget.Source_8wekyb3d8bbwe
  # is the last known install directory of win-sshpass.
  # $SshPassExe = Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Packages\chuccp.win-sshpass_Microsoft.Winget.Source_8wekyb3d8bbwe\win-sshpass.exe"

  # Dynamically obtain the win-sshpass path. Adjust search path if needed.
  $SshPassExe = Get-ChildItem `
    "$env:LOCALAPPDATA\Microsoft\WinGet\Packages" `
    -Recurse `
    -Filter "win-sshpass.exe" `
    -ErrorAction SilentlyContinue |
    Select-Object -First 1 -ExpandProperty FullName

  if (-not $SshPassExe) {
    Write-Host "Error: win-sshpass.exe not found." -ForegroundColor $ErrorColour
    Write-Host ""
    exit 1
  }

  if (-not (Test-Path $DefaultKey -PathType Leaf)) {
    New-Item $SshDir -ItemType Directory -Force | Out-Null
    
    Write-Host "...Generating SSH key '$DefaultKey'..."
    Write-Host ""

    #& ssh-keygen -t ed25519 -N "" -f $DefaultKey
    cmd /c "ssh-keygen -t ed25519 -N """" -f ""$DefaultKey"""
    Write-Host ""
  }

  $SecurePassword = Read-Host "Password" -AsSecureString
  Write-Host ""

  $Ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($SecurePassword)

  Write-Host "...Copying SSH key to the host..."
  Write-Host ""

  try {
    $Password = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($Ptr)

    $PublicKey = (Get-Content "$DefaultKey.pub" -Raw).Trim()

    & $SshPassExe -p $Password ssh "$Username@$HostId" `
      "mkdir -p ~/.ssh && chmod 700 ~/.ssh && echo '$PublicKey' >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys"

    & ssh -i $DefaultKey "$Username@$HostId" true

    if ($LASTEXITCODE -ne 0) {
      throw "Error: SSH key authentication failed."
    }

    New-Item $ConfigDir -ItemType Directory -Force | Out-Null

    Set-Content $ConfigFile @"
USERNAME=$Username
HOST=$HostId
KEY=$DefaultKey
"@

    Write-Host "...Setup successful..." -ForegroundColor $SuccessColour
    Write-Host ""
  }
  catch {
    Write-Host $_ -ForegroundColor $ErrorColour
    Write-Host ""
    exit 1
  }
  finally {
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($Ptr)
  }
}

function Get-Config {
  if (-not (Test-Path $ConfigFile -PathType Leaf)) {
    Write-Host "Error: Setup has not been run." -ForegroundColor $ErrorColour
    Write-Host ""
    Show-Help
    exit 1
  }

  # Create a hashtable/dictionary to load the configuration file into.
  $Config = @{}

  # Get the key ($matches[1]) - value ($matches[2]) pair from each line into the hashtable.
  foreach ($Line in Get-Content $ConfigFile) {
    if ($Line -match '^(.*?)=(.*)$') {
      $Config[$matches[1]] = $matches[2]
    }
  }

  return $Config
}

function Update-HostAppDirs {
  $Config = Get-Config
  
  $script:HostAppDir = "/home/$($Config.USERNAME)/ArduinoApps"
  $script:HostProjectDir = "$HostAppDir/$($ProjectName.ToLower())"
  $script:HostProjectPythonDir = "$HostProjectDir/$PythonDir"
  $script:HostProjectSketchDir = "$HostProjectDir/$SketchDir"
}

function Invoke-AppCli {
  param([string[]]$HostCommand)

  $Config = Get-Config

  & ssh -i $Config.KEY "$($Config.USERNAME)@$($Config.HOST)" "arduino-app-cli $HostCommand"
}

function Send-Project {
  param(
    [switch]$UploadOnly,
    [string]$ReleaseLabel
  )

  $Config = Get-Config
  Update-HostAppDirs

  Write-Host "...Uploading project to the Arduino..." -ForegroundColor $HeadingColour
  Write-Host ""

  Write-Host "...Creating project directory..."
  Write-Host ""

  & ssh -i $Config.KEY "$($Config.USERNAME)@$($Config.HOST)" `
    "([[ ! -d "$HostProjectDir" ]] || (arduino-app-cli app destroy "$HostProjectDir" && rm -rf "$HostProjectDir")) && arduino-app-cli app new "$ProjectName""
  Write-Host ""

  Write-Host "...Copying Python files..."
  Write-Host ""

  # Create array of Python files to be sent.
  $PythonFiles = @(Join-Path $PythonDir "*")

  if (Test-Path $PythonRequirements -PathType Leaf) {
    $PythonFiles += $PythonRequirements
  }

  & scp -r -i $Config.KEY $PythonFiles "$($Config.USERNAME)@$($Config.HOST):$HostProjectPythonDir"
  Write-Host ""

  Write-Host "...Copying Sketch files..."
  Write-Host ""

  $SketchFiles = Join-Path $SketchDir "*"

  & scp -r -i $Config.KEY $SketchFiles "$($Config.USERNAME)@$($Config.HOST):$HostProjectSketchDir"
  Write-Host ""

  if (-not (Test-Path $LibrariesFile -PathType Leaf)) { return }

  Write-Host "...Adding Arduino libraries..."
  Write-Host ""

  # Get all lines except blank lines.
  $Libraries = Get-Content $LibrariesFile | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }

  # Add single quotes to each line. 
  $LibArgs = $Libraries | ForEach-Object { "'$_'" }

  & ssh -i $Config.KEY "$($Config.USERNAME)@$($Config.HOST)" `
    "arduino-cli profile lib add $($LibArgs -join ' ') --sketch-path $HostProjectSketchDir"
  Write-Host ""

  if ($UploadOnly) { return }

  Write-Host "...Building the project..."
  Write-Host ""

  $Board = Get-Content $BoardsFile | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }  | Select-Object -First 1
  $BuildArgs = "app build $HostProjectDir --overwrite --output $HostAppDir"
  $HostProjectBuildArchive = ""

  if ($ReleaseLabel) {
    $BuildArgs += " --release-label $ReleaseLabel"
    $SanitisedLabel = $ReleaseLabel.Replace('.', '-')
    $HostProjectBuildArchive = "$HostProjectDir-$SanitisedLabel-$Board.ard"
  }
  else {
    $HostProjectBuildArchive = "$HostProjectDir-$Board.ard"
  }
  
  Invoke-AppCli $BuildArgs
  Write-Host ""

  Write-Host "...Downloading Build archive..."
  Write-Host ""

  New-Item -ItemType Directory -Path $BuildDir -Force | Out-Null

  & scp -i $Config.KEY "$($Config.USERNAME)@$($Config.HOST):$HostProjectBuildArchive" $BuildDir
  Write-Host ""
}

function Start-App {
  Update-HostAppDirs
  Invoke-AppCli "app restart $HostProjectDir"
  Write-Host ""
}

function Start-Run {
  param(
    [switch]$ShowLogs,
    [switch]$ShowMonitor
  )

  Send-Project -UploadOnly true # Upload only, no build.
  Start-App

  if ($ShowLogs) {
    Show-Logs
  }
  elseif ($ShowMonitor) {
    Show-Monitor
  } 
}

function Stop-App {
  Update-HostAppDirs
  Invoke-AppCli "app stop $HostProjectDir"
  Write-Host ""
}

function Show-Status {
  Update-HostAppDirs
  #Invoke-AppCli "app list"
  #Invoke-AppCli "app ps"
  Invoke-AppCli "app details $HostProjectDir"
  Write-Host ""
}

function Show-Logs {
  Update-HostAppDirs
  Invoke-AppCli "app logs --follow $HostProjectDir"
  Write-Host ""
}

function Show-Monitor {
  Update-HostAppDirs
  Invoke-AppCli "monitor"
  Write-Host ""
}

function Clear-Setup {
  Remove-Item $ConfigFile -ErrorAction SilentlyContinue
  $answer = Read-Host "Delete SSH key pair (y/n)"
  if ($answer -eq "y") {
    Remove-Item "$DefaultKey*" -Force -ErrorAction SilentlyContinue
  }

  Write-Host ""
}

function Show-Help {
  Write-Host "...Help..." -ForegroundColor $HeadingColour
  Write-Host ""
  Write-Host "Available commands are:" -ForegroundColor $SubHeadingColour
@"
$CmdSetup   Setup SSH connection to the Arduino using an SSH key. Add mandatory inputs: $InputUsername $InputHost.
$CmdBuild   Upload and build the project on the Arduino. Add optional release label input, e.g., v1.0.0. The build is exported to this projects build folder.
$CmdRun     Upload, build, and run the project on the Arduino. Add optional flag $ArgLogs or $ArgMonitor to view the Python logs or Sketch logs/Serial monitor respectively.
$CmdStop    Stop the project on the Arduino.
$CmdStatus  Show the status of the project on the Arduino.
$CmdLogs    Show the python logs of the running application on the Arduino.
$CmdMonitor Show the sketch/serial logs of the running application on the Arduino.
$CmdClear   Delete the config file in the out folder, and delete SSH keys.
$CmdCli     Invoke arduino-app-cli on the Arduino. Add arduino-app-cli flags (e.g., to perform a system update, etc.).
$CmdHelp    Show available commands.
"@ | Write-Host
  Write-Host ""
  Write-Host "Usage:" -ForegroundColor $SubHeadingColour
@"
$ScriptName <command>
$ScriptName $CmdSetup $InputUsername $InputHost
$ScriptName $CmdBuild [optional release label]
$ScriptName $CmdRun [optional flag: $ArgLogs or $ArgMonitor]
$ScriptName $CmdStop
$ScriptName $CmdStatus
$ScriptName $CmdLogs
$ScriptName $CmdMonitor
$ScriptName $CmdClear
$ScriptName $CmdCli [optional arduino-app-cli flags]
$ScriptName $CmdHelp
"@ | Write-Host
  Write-Host ""
  Write-Host "Examples:" -ForegroundColor $SubHeadingColour
@"
$ScriptName $CmdSetup arduino 192.168.0.1
$ScriptName $CmdBuild
$ScriptName $CmdBuild v1.0.0-rc1
$ScriptName $CmdRun
$ScriptName $CmdRun $ArgLogs
$ScriptName $CmdRun $ArgMonitor
$ScriptName $CmdCli app list
$ScriptName $CmdCli app ps
$ScriptName $CmdCli system update
"@ | Write-Host
  Write-Host ""
}

# Script.

switch ($args[0]) {
  $CmdSetup { Start-Setup $args[1] $args[2] }
  $CmdBuild {
    if ($args.Count -gt 1) {
      $Label = $args[1]
    }
    else {
      $Label = $null
    }

    Send-Project -ReleaseLabel $Label
  }
  $CmdRun {
    if ($args.Count -gt 1) {
      if ($args[1] -eq $ArgLogs) {
        Start-Run -ShowLogs true
      }
      elseif ($args[1] -eq $ArgMonitor) {
        Start-Run -ShowMonitor true
      }
    }
    else {
      Start-Run
    }
  }
  $CmdStop { Stop-App }
  $CmdStatus { Show-Status }
  $CmdLogs { Show-Logs }
  $CmdMonitor { Show-Monitor }
  $CmdClear { Clear-Setup }
  $CmdCli { Invoke-AppCli -HostCommand @($args | Select-Object -Skip 1) }
  $CmdHelp { Show-Help }
  default {
    Write-Host "Error: Invalid command." -ForegroundColor $ErrorColour
    Write-Host ""
    Show-Help
    exit 1
  }
}

Write-Host "...End..." -ForegroundColor $HeadingColour
Write-Host ""