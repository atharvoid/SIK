param(
    [string]$WorkDir = (Join-Path $env:USERPROFILE 'ceis_workspace'),
    [ValidateRange(0,5)][int]$Lab = 0
)
$ErrorActionPreference = 'Stop'
$base = 'https://raw.githubusercontent.com/atharvoid/SIK/main/ceis-terraform'
if ($Lab -eq 0) {
    Write-Host '[1] IAM role and policies'
    Write-Host '[2] SageMaker notebook environment'
    Write-Host '[3] Regression on SageMaker notebook'
    Write-Host '[4] Data preprocessing on SageMaker notebook'
    Write-Host '[5] Hyperparameter tuning on SageMaker notebook'
    $Lab = [int](Read-Host 'Lab [1-5]')
}
if ($Lab -lt 1 -or $Lab -gt 5) { throw 'Select a lab from 1 to 5.' }
foreach ($cmd in @('terraform','aws')) {
    if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) { throw "$cmd is required. Install it and retry." }
}
aws sts get-caller-identity --output json
if ($LASTEXITCODE -ne 0) { throw 'AWS authentication failed. Run aws login and retry.' }
$region = if ($env:AWS_DEFAULT_REGION) { $env:AWS_DEFAULT_REGION } else { aws configure get region }
if (-not $region) { $region = 'ap-southeast-2' }
$runId = 'ceis-' + (Get-Date -Format 'yyyyMMddHHmmss') + '-' + (Get-Random -Minimum 1000 -Maximum 9999)
$runDir = Join-Path $WorkDir $runId
$tfDir = Join-Path $runDir 'terraform'
New-Item -ItemType Directory -Path $tfDir -Force | Out-Null
function Get-Source([string]$source,[string]$target) {
    $dir = Split-Path -Parent $target
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    Invoke-WebRequest -UseBasicParsing -Uri "$base/$source" -OutFile $target
}
if ($Lab -eq 1) {
    Get-Source 'lab1/main.tf' (Join-Path $tfDir 'main.tf')
    Get-Source 'lab1/.terraform.lock.hcl' (Join-Path $tfDir '.terraform.lock.hcl')
} else {
    Get-Source 'notebook-labs/main.tf' (Join-Path $tfDir 'main.tf')
    Get-Source 'notebook-labs/.terraform.lock.hcl' (Join-Path $tfDir '.terraform.lock.hcl')
    Get-Source 'notebook-labs/bootstrap.sh.tftpl' (Join-Path $tfDir 'bootstrap.sh.tftpl')
    foreach ($n in 2..5) { Get-Source "notebook-labs/scripts/lab$n.py" (Join-Path $tfDir "scripts/lab$n.py") }
    Write-Host 'Running on a SageMaker notebook instance (not a managed training or tuning job).'
}
terraform "-chdir=$tfDir" init -input=false -no-color
if ($LASTEXITCODE -ne 0) { throw 'Terraform initialization failed.' }
$vars = if ($Lab -eq 1) { @("-var=role_name=$runId-role", "-var=region=$region") } else { @("-var=prefix=$runId", "-var=selected_labs=$Lab", "-var=region=$region") }
$resultText = $null
$resultLocation = $null
try {
    terraform "-chdir=$tfDir" apply -auto-approve -input=false -no-color @vars
    if ($LASTEXITCODE -ne 0) { throw 'Terraform apply failed.' }
    if ($Lab -eq 1) {
        $resultText = (aws iam list-attached-role-policies --role-name "$runId-role" --output table | Out-String)
        if ($LASTEXITCODE -ne 0) { throw 'Role verification failed.' }
    } else {
        $bucket = terraform "-chdir=$tfDir" output -raw bucket
        if ($LASTEXITCODE -ne 0 -or -not $bucket) { throw 'Could not obtain results bucket.' }
        $results = Join-Path $runDir 'results'
        New-Item -ItemType Directory -Force -Path $results | Out-Null
        $statusPath = Join-Path $runDir 'status.txt'
        $deadline = (Get-Date).AddMinutes(25)
        do {
            $previousPreference = $ErrorActionPreference
            $ErrorActionPreference = 'Continue'
            try { aws s3 cp "s3://$bucket/status.txt" $statusPath --only-show-errors 2>$null; $statusExit = $LASTEXITCODE }
            finally { $ErrorActionPreference = $previousPreference }
            if ($statusExit -eq 0) { break }
            Start-Sleep -Seconds 15
        } while ((Get-Date) -lt $deadline)
        if (-not (Test-Path $statusPath)) { throw 'Notebook execution timed out; check the SageMaker lifecycle logs.' }
        aws s3 sync "s3://$bucket/results/" $results --only-show-errors
        if ($LASTEXITCODE -ne 0) { throw 'Could not download results.' }
        $log = Join-Path $results "lab$Lab.txt"
        if (Test-Path $log) { $resultText = Get-Content $log -Raw }
        $setup = Join-Path $results 'setup.log'
        if ((Get-Content $statusPath -Raw).Trim() -ne 'success') {
            if ($resultText) { Write-Host $resultText }
            if (Test-Path $setup) { Get-Content $setup -Tail 25 }
            throw "Notebook execution failed. Logs: $results"
        }
        $resultLocation = $results
    }
} finally {
    Write-Host 'Removing Terraform-managed AWS resources...'
    terraform "-chdir=$tfDir" destroy -auto-approve -input=false -no-color @vars
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "Cleanup failed. Run terraform -chdir=`"$tfDir`" destroy and check AWS for running resources."
    } elseif ($Lab -ne 1) {
        $previousPreference = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            foreach ($suffix in @('LifecycleConfigOnStart','LifecycleConfigOnCreate','jupyter.log')) {
                aws logs delete-log-stream --region $region --log-group-name '/aws/sagemaker/NotebookInstances' --log-stream-name "$runId/$suffix" 2>$null
            }
        } finally { $ErrorActionPreference = $previousPreference }
    }
}

if ($resultLocation) { Write-Host "Results saved: $resultLocation" }
if ($resultText) { Write-Host $resultText }
