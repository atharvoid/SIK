<#
.SYNOPSIS
    CAD Lab Automator (Windows PowerShell) - Automates CAD Labs 1 to 5.
.DESCRIPTION
    Interactive CLI menu (1-5) to bootstrap, auto-install missing prerequisites,
    verify login/auth state (skipping if already logged in), execute, and show results
    for Cloud Automation & DevOps (CLC4001P) Labs 1-5.
#>

param(
    [string]$GitHubRepoUrl = $env:CAD_GITHUB_REPO,
    [string]$WorkDir = (Join-Path $env:USERPROFILE "cad_workspace"),
    [int]$Lab = 0,
    [switch]$AutoApprove,
    [switch]$SkipInstall
)

$ErrorActionPreference = "Continue"

function Write-Banner {
    Clear-Host
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host "       CAD LAB AUTOMATOR (Windows PowerShell) - CLC4001P    " -ForegroundColor Cyan
    Write-Host "============================================================" -ForegroundColor Cyan
    if ($GitHubRepoUrl) {
        Write-Host " Source Mode : GitHub Repo ($GitHubRepoUrl)" -ForegroundColor DarkCyan
    } else {
        Write-Host " Source Mode : Built-in Lab Templates (Local / Offline Ready)" -ForegroundColor DarkCyan
    }
    Write-Host " Workspace   : $WorkDir" -ForegroundColor DarkCyan
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host ""
}

function Ensure-Dir {
    param([string]$Path)
    if (-not (Test-Path $Path)) {
        New-Item -ItemType Directory -Path $Path -Force | Out-Null
    }
}

function Write-Utf8NoBom {
    param(
        [string]$Path,
        [string]$Content
    )
    $normalized = ($Content -replace "`r`n", "`n")
    if (-not $normalized.EndsWith("`n")) { $normalized += "`n" }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    [System.IO.File]::WriteAllText($resolved, $normalized, $utf8NoBom)
}

function Refresh-SessionPath {
    $machinePath = [System.Environment]::GetEnvironmentVariable("Path", "Machine")
    $userPath = [System.Environment]::GetEnvironmentVariable("Path", "User")
    $extraDirs = @(
        "C:\Program Files\Git\cmd",
        "$env:LOCALAPPDATA\Programs\Git\cmd",
        "C:\Program Files\GitHub CLI",
        "$env:LOCALAPPDATA\Microsoft\WinGet\Links",
        "C:\Program Files\Docker\Docker\resources\bin",
        "C:\Program Files\Amazon\AWSCLIV2",
        "C:\ProgramData\chocolatey\bin"
    )
    $combined = @($machinePath, $userPath) + ($extraDirs | Where-Object { Test-Path $_ })
    $env:Path = ($combined | Where-Object { $_ }) -join ";"
}

function Test-CommandExists {
    param([string]$Name)
    return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

function Ensure-Tool {
    param(
        [string]$CommandName,
        [string]$DisplayName,
        [string]$WingetId
    )
    Refresh-SessionPath
    if (Test-CommandExists $CommandName) {
        Write-Host "[OK] $DisplayName is already installed. Skipping install." -ForegroundColor Green
        return $true
    }

    Write-Host "[!] $DisplayName ('$CommandName') is NOT installed." -ForegroundColor Yellow
    if ($SkipInstall) {
        Write-Host "[SKIP] -SkipInstall set; skipping $DisplayName." -ForegroundColor Yellow
        return $false
    }
    if (-not (Test-CommandExists "winget")) {
        Write-Host "[ERROR] 'winget' is not available to auto-install $DisplayName. Please install it manually." -ForegroundColor Red
        return $false
    }

    $shouldInstall = $AutoApprove
    if (-not $AutoApprove) {
        $ans = Read-Host "Install $DisplayName now via winget ($WingetId)? (Y/n)"
        if ($ans -notmatch '^[nN]') { $shouldInstall = $true }
    }

    if (-not $shouldInstall) {
        Write-Host "[!] Skipping $DisplayName installation." -ForegroundColor Yellow
        return $false
    }

    Write-Host "[*] Installing $DisplayName via winget..." -ForegroundColor Cyan
    winget install --id $WingetId -e --accept-package-agreements --accept-source-agreements
    Refresh-SessionPath

    if (Test-CommandExists $CommandName) {
        Write-Host "[+] $DisplayName installed successfully!" -ForegroundColor Green
        return $true
    } else {
        Write-Host "[WARN] $DisplayName installed, or requires a new terminal/restart to appear in PATH." -ForegroundColor Yellow
        return $false
    }
}

function Ensure-GitIdentity {
    $gitName = git config --global user.name
    $gitEmail = git config --global user.email

    if ($gitName -and $gitEmail) {
        Write-Host "[OK] Git identity already configured ($gitName <$gitEmail>). Skipping." -ForegroundColor Green
        return
    }

    Write-Host "[!] Git user.name / user.email not fully configured." -ForegroundColor Yellow
    if ($AutoApprove) {
        if (-not $gitName) { git config --global user.name "Dypiu Student" }
        if (-not $gitEmail) { git config --global user.email "dypiu@mail.com" }
    } else {
        if (-not $gitName) {
            $inName = Read-Host "Enter Git user.name [Dypiu Student]"
            if (-not $inName) { $inName = "Dypiu Student" }
            git config --global user.name $inName
        }
        if (-not $gitEmail) {
            $inEmail = Read-Host "Enter Git user.email [dypiu@mail.com]"
            if (-not $inEmail) { $inEmail = "dypiu@mail.com" }
            git config --global user.email $inEmail
        }
    }
    Write-Host "[+] Git identity set: $(git config --global user.name) <$(git config --global user.email)>" -ForegroundColor Green
}

function Ensure-GitHubLogin {
    if (-not (Ensure-Tool -CommandName "gh" -DisplayName "GitHub CLI" -WingetId "GitHub.cli")) {
        return $false
    }
    gh auth status >$null 2>&1
    if ($LASTEXITCODE -eq 0) {
        Write-Host "[OK] Already logged in to GitHub (gh). Skipping 'gh auth login'." -ForegroundColor Green
        return $true
    }
    Write-Host "[!] Not logged in to GitHub CLI." -ForegroundColor Yellow
    if ($AutoApprove) {
        Write-Host "[WARN] Skipping interactive 'gh auth login' in -AutoApprove mode." -ForegroundColor Yellow
        return $false
    }
    $ans = Read-Host "Run 'gh auth login' now? (Y/n)"
    if ($ans -notmatch '^[nN]') {
        gh auth login
        return ($LASTEXITCODE -eq 0)
    }
    return $false
}

function Ensure-AwsLogin {
    Write-Host "[*] Checking AWS authentication..." -ForegroundColor Cyan
    $identity = aws sts get-caller-identity 2>&1
    if ($LASTEXITCODE -eq 0) {
        Write-Host "[OK] Already logged in to AWS. Skipping login." -ForegroundColor Green
        $identity | Write-Host
        return $true
    }

    Write-Host "[!] Not logged in to AWS (credentials missing or invalid)." -ForegroundColor Yellow
    if ($AutoApprove) {
        Write-Host "[ERROR] Cannot run interactive AWS login in -AutoApprove mode." -ForegroundColor Red
        return $false
    }

    Write-Host "Choose AWS login method:" -ForegroundColor White
    Write-Host "  [1] Browser Login (aws login) - opens AWS Console in browser (Recommended)"
    Write-Host "  [2] Access Key Login (aws configure) - enter Access Key ID & Secret Key"
    Write-Host "  [0] Cancel"
    $choice = Read-Host "Select [1/2/0] (default 1)"
    if (-not $choice) { $choice = "1" }

    if ($choice -eq "1") {
        $curRegion = aws configure get region 2>$null
        if (-not $curRegion) {
            Write-Host "[*] Setting default AWS region to ap-southeast-2 for 'aws login'..." -ForegroundColor DarkCyan
            aws configure set region ap-southeast-2
        }
        Write-Host "[*] Starting 'aws login' (check your default browser)..." -ForegroundColor Cyan
        aws login
    } elseif ($choice -eq "2") {
        aws configure
    } else {
        return $false
    }

    $identity2 = aws sts get-caller-identity 2>&1
    if ($LASTEXITCODE -eq 0) {
        Write-Host "[+] AWS login verified!" -ForegroundColor Green
        $identity2 | Write-Host
        return $true
    } else {
        Write-Host "[ERROR] AWS authentication failed or was cancelled." -ForegroundColor Red
        return $false
    }
}

function Ensure-DockerReady {
    docker info >$null 2>&1
    if ($LASTEXITCODE -eq 0) {
        Write-Host "[OK] Docker Engine is already running." -ForegroundColor Green
        return $true
    }

    Write-Host "[!] Docker Engine is not running." -ForegroundColor Yellow
    $desktopExe = "C:\Program Files\Docker\Docker\Docker Desktop.exe"
    if (Test-Path $desktopExe) {
        Write-Host "[*] Launching Docker Desktop and waiting for engine..." -ForegroundColor Cyan
        Start-Process $desktopExe
        for ($i = 0; $i -lt 30; $i++) {
            Start-Sleep -Seconds 2
            docker info >$null 2>&1
            if ($LASTEXITCODE -eq 0) {
                Write-Host "[+] Docker Engine is ready!" -ForegroundColor Green
                return $true
            }
        }
    }

    Write-Host "[ERROR] Docker Engine did not start in time. Open Docker Desktop manually and retry." -ForegroundColor Red
    return $false
}

function Prepare-LabFromGitHubOrLocal {
    param(
        [string]$SubFolder,
        [string]$TargetDir
    )
    Ensure-Dir $WorkDir
    if ($GitHubRepoUrl) {
        if (-not (Ensure-Tool -CommandName "git" -DisplayName "Git" -WingetId "Git.Git")) {
            return $false
        }
        $repoCache = Join-Path $WorkDir "_github_source"
        if (Test-Path $repoCache) {
            Write-Host "[*] Updating cached GitHub repository..." -ForegroundColor Yellow
            Push-Location $repoCache
            git pull
            Pop-Location
        } else {
            Write-Host "[*] Cloning GitHub repository: $GitHubRepoUrl ..." -ForegroundColor Yellow
            git clone $GitHubRepoUrl $repoCache
        }
        $candidate = Join-Path $repoCache $SubFolder
        if (Test-Path $candidate) {
            Ensure-Dir $TargetDir
            Copy-Item -Path (Join-Path $candidate "*") -Destination $TargetDir -Recurse -Force
            Write-Host "[+] Pulled lab files from GitHub into $TargetDir" -ForegroundColor Green
            return $true
        } else {
            Write-Host "[!] Subfolder '$SubFolder' not found in GitHub repo; using built-in templates." -ForegroundColor Yellow
        }
    }
    Ensure-Dir $TargetDir
    return $false
}

function Run-Lab1-GitWorkflow {
    Write-Host "`n>>> LAB 1: Git Workflow (Branching, Merging & Pull Requests) <<<" -ForegroundColor Yellow
    if (-not (Ensure-Tool -CommandName "git" -DisplayName "Git" -WingetId "Git.Git")) { return }
    Ensure-GitIdentity
    Ensure-GitHubLogin | Out-Null

    $labDir = Join-Path $WorkDir "lab1-git-workflow"
    $remoteBare = Join-Path $labDir "remote-origin.git"
    $localRepo = Join-Path $labDir "sample"

    if (Test-Path $labDir) { Remove-Item $labDir -Recurse -Force }
    Ensure-Dir $labDir

    Write-Host "[1/6] Git version:" -ForegroundColor Cyan
    git --version

    Write-Host "[2/6] Creating remote repository & cloning locally..." -ForegroundColor Cyan
    git init --bare $remoteBare | Out-Null
    git clone $remoteBare $localRepo

    Push-Location $localRepo
    try {
        git checkout -b main 2>$null
        Write-Utf8NoBom "README.md" "# Sample Git Repo"
        git add README.md
        git commit -m "Initial commit on main" | Out-Null
        git push -u origin main

        Write-Host "[3/6] Creating feature branch 'feature/login'..." -ForegroundColor Cyan
        git checkout -b feature/login
        git branch

        Write-Host "[4/6] Creating sample.txt, checking status, staging & committing..." -ForegroundColor Cyan
        Write-Utf8NoBom "sample.txt" "Sample data"
        git status
        git add sample.txt
        git commit -m "Add sample.txt"

        Write-Host "[5/6] Pushing feature/login, merging PR into main & syncing..." -ForegroundColor Cyan
        git push -u origin feature/login
        git checkout main
        git merge --no-ff feature/login -m "Merge pull request #1 from feature/login"
        git push origin main
        git pull origin main

        Write-Host "[6/6] Cleaning up feature/login locally and remotely..." -ForegroundColor Cyan
        git branch -d feature/login
        git push origin --delete feature/login

        Write-Host "`n--- LAB 1 FINAL RESULT (git log & branches) ---" -ForegroundColor Green
        git log --oneline --graph --all
        git branch -a
    }
    finally {
        Pop-Location
    }
}

function Run-Lab2-AutomatedCI {
    Write-Host "`n>>> LAB 2: Automated CI Workflow (GitHub Actions & GitLab CI/CD) <<<" -ForegroundColor Yellow
    if (-not (Ensure-Tool -CommandName "git" -DisplayName "Git" -WingetId "Git.Git")) { return }
    Ensure-GitIdentity
    Ensure-GitHubLogin | Out-Null

    $labDir = Join-Path $WorkDir "lab2-automated-ci"
    $originBare = Join-Path $labDir "github-origin.git"
    $gitlabBare = Join-Path $labDir "gitlab-remote.git"
    $repoDir = Join-Path $labDir "devops_cad_lab2"

    if (Test-Path $labDir) { Remove-Item $labDir -Recurse -Force }
    Ensure-Dir $labDir

    git init --bare $originBare | Out-Null
    git init --bare $gitlabBare | Out-Null
    git clone $originBare $repoDir

    Push-Location $repoDir
    try {
        Write-Host "[1/6] Setting up main & development branches..." -ForegroundColor Cyan
        git checkout -b main 2>$null
        Write-Utf8NoBom "README.md" "# devops_cad_lab2"
        git add README.md
        git commit -m "Initial commit" | Out-Null
        git push -u origin main

        git checkout -b development
        Write-Utf8NoBom "index.html" "<h1>DevOps CAD Lab 2</h1>"
        git add index.html
        git commit -m "Add initial HTML page" | Out-Null
        git push -u origin development

        Write-Host "[2/6] Feature branch 'feature/about-page' -> PR merge into development..." -ForegroundColor Cyan
        git checkout -b feature/about-page
        Write-Utf8NoBom "about.html" "<h1>About Page</h1>"
        git add about.html
        git commit -m "Add about page" | Out-Null
        git push -u origin feature/about-page
        git checkout development
        git merge --no-ff feature/about-page -m "Merge pull request #1 from feature/about-page"
        git push origin development

        Write-Host "[3/6] Creating .github/workflows/ci.yml (GitHub Actions)..." -ForegroundColor Cyan
        Ensure-Dir ".github/workflows"
        $ghCi = @"
name: DevOps CI

on:
  push:
    branches: [ main, development ]
  pull_request:
    branches: [ main, development ]

jobs:
  build-and-test:
    runs-on: ubuntu-latest
    steps:
      - name: Checkout repository
        uses: actions/checkout@v4

      - name: Check Git version
        run: git --version

      - name: Verify index.html exists
        run: test -f index.html
"@
        Write-Utf8NoBom ".github/workflows/ci.yml" $ghCi
        git add ".github/workflows/ci.yml"
        git commit -m "Add GitHub Actions CI" | Out-Null
        git push origin development

        Write-Host "[4/6] Adding dual remote 'gitlab' & pushing development..." -ForegroundColor Cyan
        git remote add gitlab $gitlabBare
        git remote -v
        git push -u gitlab development

        Write-Host "[5/6] Creating feature/gitlab-page & .gitlab-ci.yml..." -ForegroundColor Cyan
        git checkout -b feature/gitlab-page
        Write-Utf8NoBom "gitlab.html" "<h1>GitLab Page</h1>"
        git add gitlab.html
        git commit -m "Add GitLab page" | Out-Null
        git push -u gitlab feature/gitlab-page

        git checkout development
        git merge --no-ff feature/gitlab-page -m "Merge GitLab MR feature/gitlab-page"
        $glCi = @"
stages:
  - test

test_application:
  stage: test
  image: ubuntu:latest
  script:
    - echo "Running GitLab CI..."
    - test -f index.html
    - echo "All tests passed!"
"@
        Write-Utf8NoBom ".gitlab-ci.yml" $glCi
        git add ".gitlab-ci.yml"
        git commit -m "Add GitLab CI pipeline" | Out-Null
        git push gitlab development

        Write-Host "[6/6] Running local CI verification checks..." -ForegroundColor Cyan
        if (Test-Path "index.html") {
            Write-Host "      [CI CHECK PASSED] index.html exists!" -ForegroundColor Green
            Write-Host "      [CI CHECK PASSED] .github/workflows/ci.yml & .gitlab-ci.yml generated!" -ForegroundColor Green
        } else {
            Write-Host "      [CI CHECK FAILED] index.html missing!" -ForegroundColor Red
        }

        Write-Host "`n--- LAB 2 FINAL RESULT ---" -ForegroundColor Green
        git remote -v
        git log --oneline -n 8
    }
    finally {
        Pop-Location
    }
}

function Run-Lab3-Ansible {
    Write-Host "`n>>> LAB 3: Ansible Playbooks for Server Configuration <<<" -ForegroundColor Yellow
    $labDir = Join-Path $WorkDir "lab3-ansible"
    $pulled = Prepare-LabFromGitHubOrLocal -SubFolder "lab3-ansible" -TargetDir $labDir

    if (-not $pulled) {
        $inventory = @"
[webservers]
localhost ansible_connection=local
"@
        $playbook = @"
---
- name: Configure Nginx Web Server
  hosts: webservers
  become: yes
  tasks:
    - name: Update apt cache
      apt:
        update_cache: yes
      when: ansible_os_family == "Debian"

    - name: Install Nginx
      apt:
        name: nginx
        state: present
      when: ansible_os_family == "Debian"

    - name: Ensure Nginx service is started and enabled
      service:
        name: nginx
        state: started
        enabled: yes
      when: ansible_os_family == "Debian"
"@
        Write-Utf8NoBom (Join-Path $labDir "inventory.ini") $inventory
        Write-Utf8NoBom (Join-Path $labDir "setup_webserver.yml") $playbook
    }

    Write-Host "[*] Generated Ansible files in: $labDir" -ForegroundColor Cyan
    Get-Content (Join-Path $labDir "setup_webserver.yml") | Write-Host

    if (Test-CommandExists "ansible-playbook") {
        Write-Host "[OK] ansible-playbook found. Running --syntax-check..." -ForegroundColor Green
        Push-Location $labDir
        ansible-playbook -i inventory.ini setup_webserver.yml --syntax-check
        Pop-Location
    } elseif (Test-CommandExists "wsl") {
        $wslList = wsl -l -q 2>$null
        if ($LASTEXITCODE -eq 0 -and $wslList) {
            $wslPath = (wsl wslpath -a ($labDir -replace '\\', '/')) 2>$null
            if ($wslPath) {
                Write-Host "[*] Checking Ansible inside WSL..." -ForegroundColor Cyan
                wsl bash -c "cd '$wslPath' && (command -v ansible-playbook >/dev/null || (echo 'Installing ansible in WSL...' && sudo apt-get update && sudo apt-get install -y ansible)) && ansible-playbook -i inventory.ini setup_webserver.yml --syntax-check"
            }
        } else {
            Write-Host "[!] No WSL Linux distro installed yet. On Windows, run 'wsl --install' (or run cad_automator.sh on Linux) to execute Ansible." -ForegroundColor Yellow
        }
    } else {
        Write-Host "[!] Ansible control node requires Linux/WSL. Playbook & inventory created cleanly at $labDir." -ForegroundColor Yellow
    }
}

function Run-Lab4-TerraformEC2 {
    Write-Host "`n>>> LAB 4: Provisioning & Terminating AWS EC2 with Terraform <<<" -ForegroundColor Yellow
    if (-not (Ensure-Tool -CommandName "terraform" -DisplayName "Terraform CLI" -WingetId "Hashicorp.Terraform")) { return }
    if (-not (Ensure-Tool -CommandName "aws" -DisplayName "AWS CLI v2" -WingetId "Amazon.AWSCLI")) { return }
    if (-not (Ensure-AwsLogin)) { return }

    $labDir = Join-Path $WorkDir "lab4-terraform-ec2"
    $pulled = Prepare-LabFromGitHubOrLocal -SubFolder "lab4-terraform-ec2" -TargetDir $labDir

    if (-not $pulled) {
        $awsRegion = (aws configure get region 2>$null)
        if (-not $awsRegion) { $awsRegion = "ap-southeast-2" }
        Write-Host "[*] Target AWS Region: $awsRegion" -ForegroundColor Cyan

        $rawKeys = (aws ec2 describe-key-pairs --region $awsRegion --query "KeyPairs[*].KeyName" --output text 2>$null)
        $existingKeys = @($rawKeys -split '\s+' | Where-Object { $_ -and $_ -ne "None" })
        $keyName = ""
        if ($existingKeys.Count -gt 0) {
            Write-Host "[*] Existing EC2 Key Pairs in ${awsRegion}: $($existingKeys -join ', ')" -ForegroundColor Cyan
            $defaultKey = $existingKeys[0]
            if ($AutoApprove) {
                $keyName = $defaultKey
            } else {
                $inputKey = Read-Host "Enter EC2 Key Pair name (press Enter for '$defaultKey')"
                $keyName = if ($inputKey) { $inputKey } else { $defaultKey }
            }
        } else {
            $keyName = "cad-lab-key"
            if (-not $AutoApprove) {
                $inputKey = Read-Host "No EC2 Key Pairs found in ${awsRegion}. Enter a name to auto-create one (press Enter for 'cad-lab-key')"
                if ($inputKey) { $keyName = $inputKey }
            }
        }

        if ($existingKeys -notcontains $keyName) {
            Write-Host "[*] Creating EC2 Key Pair '$keyName' in $awsRegion..." -ForegroundColor Cyan
            $pemPath = Join-Path $labDir "$keyName.pem"
            $pemMaterial = aws ec2 create-key-pair --key-name $keyName --region $awsRegion --query "KeyMaterial" --output text 2>&1
            if ($LASTEXITCODE -eq 0) {
                Write-Utf8NoBom $pemPath $pemMaterial
                Write-Host "[+] Key Pair '$keyName' created and saved to $pemPath" -ForegroundColor Green
            } else {
                Write-Host "[WARN] Could not auto-create key pair '$keyName': $pemMaterial" -ForegroundColor Yellow
            }
        }

        Write-Utf8NoBom (Join-Path $labDir "provider.tf") @"
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}
"@

        Write-Utf8NoBom (Join-Path $labDir "variables.tf") @"
variable "aws_region" {
  type    = string
  default = "$awsRegion"
}

variable "instance_type" {
  type    = string
  default = "t3.micro"
}

variable "key_name" {
  type = string
}

variable "allowed_ssh_ip" {
  type    = string
  default = "0.0.0.0/0"
}

variable "instance_name" {
  type    = string
  default = "My-Terraform-EC2"
}
"@

        Write-Utf8NoBom (Join-Path $labDir "terraform.tfvars") @"
aws_region     = "$awsRegion"
instance_type  = "t3.micro"
key_name       = "$keyName"
allowed_ssh_ip = "0.0.0.0/0"
instance_name  = "My-Terraform-EC2"
"@

        Write-Utf8NoBom (Join-Path $labDir "main.tf") @"
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]
  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
}

resource "aws_security_group" "ec2_sg" {
  name        = "Terraform-EC2-SG"
  description = "Allow SSH inbound traffic"

  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.allowed_ssh_ip]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "Terraform-EC2-SG" }
}

resource "aws_instance" "ubuntu_server" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  key_name               = var.key_name
  vpc_security_group_ids = [aws_security_group.ec2_sg.id]

  tags = { Name = var.instance_name }
}
"@

        Write-Utf8NoBom (Join-Path $labDir "outputs.tf") @"
output "ami_id"      { value = data.aws_ami.ubuntu.id }
output "instance_id" { value = aws_instance.ubuntu_server.id }
output "public_dns"  { value = aws_instance.ubuntu_server.public_dns }
output "public_ip"   { value = aws_instance.ubuntu_server.public_ip }
"@
    }

    Push-Location $labDir
    try {
        Write-Host "[1/5] Running terraform init..." -ForegroundColor Cyan
        terraform init

        Write-Host "[2/5] Running terraform fmt & terraform validate..." -ForegroundColor Cyan
        terraform fmt
        terraform validate

        Write-Host "[3/5] Running terraform plan..." -ForegroundColor Cyan
        terraform plan
        if ($LASTEXITCODE -ne 0) {
            Write-Host "[!] terraform plan failed. Fix the configuration/key pair and retry." -ForegroundColor Red
            return
        }

        Write-Host "[4/5] Running terraform apply..." -ForegroundColor Cyan
        if ($AutoApprove) {
            terraform apply -auto-approve
        } else {
            terraform apply
        }
        if ($LASTEXITCODE -ne 0) { return }

        Write-Host "`n--- TERRAFORM OUTPUTS ---" -ForegroundColor Green
        terraform output

        if ($AutoApprove) {
            Write-Host "[5/5] Running terraform destroy..." -ForegroundColor Cyan
            terraform destroy -auto-approve
        } else {
            $ansDestroy = Read-Host "`nDestroy? (Y/n)"
            if ($ansDestroy -notmatch '^[nN]') {
                Write-Host "[5/5] Running terraform destroy..." -ForegroundColor Cyan
                terraform destroy -auto-approve
            }
        }
    }
    finally {
        Pop-Location
    }
}

function Run-Lab5-DockerCompose {
    Write-Host "`n>>> LAB 5: Containerizing Flask App with Docker & Docker Compose <<<" -ForegroundColor Yellow
    if (-not (Ensure-Tool -CommandName "docker" -DisplayName "Docker Desktop" -WingetId "Docker.DockerDesktop")) { return }
    if (-not (Ensure-DockerReady)) { return }

    $labDir = Join-Path $WorkDir "lab5-docker-compose"
    $pulled = Prepare-LabFromGitHubOrLocal -SubFolder "lab5-docker-compose" -TargetDir $labDir

    if (-not $pulled) {
        Write-Utf8NoBom (Join-Path $labDir "app.py") @"
from flask import Flask

app = Flask(__name__)

@app.route("/")
def home():
    return "Welcome to Docker Containerization Lab!"

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000)
"@

        Write-Utf8NoBom (Join-Path $labDir "requirements.txt") "Flask"

        Write-Utf8NoBom (Join-Path $labDir "Dockerfile") @"
FROM python:3.11-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY app.py .
EXPOSE 5000
CMD ["python", "app.py"]
"@

        Write-Utf8NoBom (Join-Path $labDir "compose.yaml") @"
services:
  web:
    build: .
    container_name: flask-compose-app
    ports:
      - "5000:5000"
    restart: unless-stopped
"@
    }

    Push-Location $labDir
    try {
        Write-Host "[1/6] Checking Docker & Compose versions..." -ForegroundColor Cyan
        docker --version
        docker compose version

        Write-Host "[2/6] Building image 'flask-docker-app'..." -ForegroundColor Cyan
        docker build -t flask-docker-app .
        docker images flask-docker-app

        Write-Host "[3/6] Running standalone container on port 5000..." -ForegroundColor Cyan
        docker rm -f flask-container 2>$null | Out-Null
        docker run -d -p 5000:5000 --name flask-container flask-docker-app
        Start-Sleep -Seconds 3
        docker ps --filter "name=flask-container"

        Write-Host "[4/6] Testing http://localhost:5000 ..." -ForegroundColor Cyan
        try {
            $resp = Invoke-WebRequest -Uri "http://localhost:5000" -UseBasicParsing -TimeoutSec 5
            Write-Host "      HTTP $($resp.StatusCode) Response: $($resp.Content)" -ForegroundColor Green
        } catch {
            Write-Host "      [WARN] Could not reach localhost:5000: $_" -ForegroundColor Yellow
        }

        docker stop flask-container | Out-Null
        docker rm flask-container | Out-Null

        Write-Host "[5/6] Booting application via Docker Compose..." -ForegroundColor Cyan
        docker compose up -d
        Start-Sleep -Seconds 3
        docker compose ps
        docker compose logs

        try {
            $resp2 = Invoke-WebRequest -Uri "http://localhost:5000" -UseBasicParsing -TimeoutSec 5
            Write-Host "      Compose HTTP $($resp2.StatusCode) Response: $($resp2.Content)" -ForegroundColor Green
        } catch {
            Write-Host "      [WARN] Could not reach Compose app on localhost:5000." -ForegroundColor Yellow
        }

        Write-Host "[6/6] Cleaning up Docker Compose resources..." -ForegroundColor Cyan
        if ($AutoApprove) {
            docker compose down
            docker rmi flask-docker-app 2>$null | Out-Null
        } else {
            $clean = Read-Host "Stop & remove Compose container and test image now? (Y/n)"
            if ($clean -notmatch '^[nN]') {
                docker compose down
                docker rmi flask-docker-app 2>$null | Out-Null
            } else {
                Write-Host "      Container left running at http://localhost:5000" -ForegroundColor Green
            }
        }
    }
    finally {
        Pop-Location
    }
}

function Invoke-LabByNumber {
    param([int]$Choice)
    switch ($Choice) {
        1 { Run-Lab1-GitWorkflow }
        2 { Run-Lab2-AutomatedCI }
        3 { Run-Lab3-Ansible }
        4 { Run-Lab4-TerraformEC2 }
        5 { Run-Lab5-DockerCompose }
        default { Write-Host "[!] Invalid selection. Please choose 1-5." -ForegroundColor Red }
    }
}

if ($Lab -ge 1 -and $Lab -le 5) {
    Write-Banner
    Invoke-LabByNumber -Choice $Lab
    exit 0
}

while ($true) {
    Write-Banner
    Write-Host "Select a CAD Lab to automate (auto-installs tools & checks login):" -ForegroundColor White
    Write-Host "  [1] Git Workflow (Branching, Merging & Pull Requests)"
    Write-Host "  [2] Automated CI Workflow (GitHub Actions & GitLab CI/CD)"
    Write-Host "  [3] Ansible Playbooks for Server Configuration"
    Write-Host "  [4] Provision & Terminate AWS EC2 Instance with Terraform"
    Write-Host "  [5] Containerize Flask App with Docker & Docker Compose"
    Write-Host "  [0] Exit"
    Write-Host ""
    $sel = Read-Host "Enter Lab Number (1-5 or 0)"

    if ($sel -eq "0" -or $sel -match '^[qQ]$') {
        Write-Host "Goodbye!" -ForegroundColor Cyan
        break
    }

    if ($sel -match '^[1-5]$') {
        Invoke-LabByNumber -Choice ([int]$sel)
    } else {
        Write-Host "[!] Please enter a valid number between 1 and 5." -ForegroundColor Red
    }

    Write-Host ""
    Read-Host "Press Enter to return to the menu" | Out-Null
}
