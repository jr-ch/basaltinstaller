param([ValidateSet('Setup','Start','Engine','Stop','Check','RestoreDefaults')][string]$Mode='Setup')
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
. (Join-Path $PSScriptRoot 'Runtime.ps1')
$script:ApiPort=8080; $script:WebPort=8081
function Full([string]$p) { [IO.Path]::GetFullPath([Environment]::ExpandEnvironmentVariables($p.Trim('"'))) }
function Ask($label,$default) { $v=Read-Host "$label [$default]"; if ([string]::IsNullOrWhiteSpace($v)) { return $default }; return $v }
function Native($exe,[string[]]$arguments) { & $exe @arguments; if($LASTEXITCODE -ne 0){throw "$exe failed: $LASTEXITCODE"} }
function Download($url,$dest,$sha='') {
  if(([uri]$url).Scheme -ne 'https'){throw 'HTTPS required'}
  if(!(Test-Path -LiteralPath $dest)) {
    Native 'curl.exe' @('--fail','--location','--retry','3','--continue-at','-','--output',"$dest.part",$url)
    if($sha -and (Get-FileHash -LiteralPath "$dest.part" -Algorithm SHA256).Hash -ne $sha){throw "Checksum mismatch: $dest.part (delete before retry)"}
    Move-Item -LiteralPath "$dest.part" -Destination $dest
  }
  if($sha -and (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash -ne $sha){throw "Checksum mismatch: $dest"}
}
function Assert-ModelFile($path,$profile=$null,[string]$sha='') {
  $f=Get-Item -LiteralPath $path -ErrorAction Stop
  if($f.PSIsContainer -or $f.Length -lt 65536){throw 'Model file is missing or too small.'}
  $stream=[IO.File]::OpenRead($f.FullName)
  try {
    $b=New-Object byte[] 64
    if($stream.Read($b,0,64) -ne 64){throw 'Incomplete model header.'}
    if([Text.Encoding]::ASCII.GetString($b,0,8) -cne 'BASALTMF'){throw 'Not a Basalt model (invalid magic; possibly an HTML page).'}
    $version=[BitConverter]::ToUInt32($b,8)
    if($version -ne 2){throw "Unsupported model format $version. This installer supports single-file V2 packs only."}
    $sections=[BitConverter]::ToUInt32($b,12)
    if($sections -lt 1 -or $sections -gt 511){throw 'Invalid section count.'}
    if([BitConverter]::ToUInt64($b,16) -ne [uint64]$f.Length){throw 'Model length does not match header; file truncated or invalid.'}
  } finally {$stream.Dispose()}
  if($profile){
    if([Math]::Abs($f.Length / 1GB - [double]$profile.sizeGiB) -gt 0.02){throw 'Model size differs from catalogue.'}
    if($sha -and $sha -ne $profile.sha256){throw 'Provided SHA256 differs from catalogue.'}
    $sha=$profile.sha256
  }
  if($sha){
    Write-Host 'Verifying model SHA256...'
    if((Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash -ne $sha){throw 'Model SHA256 mismatch.'}
  }
}
function Download-Model($url,$dest,$profile,$sha) {
  if(Test-Path -LiteralPath $dest){Assert-ModelFile $dest $profile $sha; return}
  $part="$dest.part"
  # Keep partial downloads separate by source URL, including custom revisions.
  $side="$part.url"
  if(Test-Path -LiteralPath $part){
    if(!(Test-Path -LiteralPath $side) -or (Get-Content -Raw -LiteralPath $side) -cne $url){throw 'Partial file belongs to an unknown/different URL. Move it aside before retrying.'}
  } else {[IO.File]::WriteAllText($side,$url)}
  if(Test-Path -LiteralPath $part){
    $complete=$false
    try{Assert-ModelFile $part $profile $sha; $complete=$true}catch{}
    if($complete){Move-Item -LiteralPath $part -Destination $dest;Remove-Item -LiteralPath $side -ErrorAction SilentlyContinue;return}
  }
  $headers="$part.headers"
  Native 'curl.exe' @('--fail','--location','--proto','=https','--proto-redir','=https','--retry','3','--continue-at','-','--dump-header',$headers,'--output',$part,$url)
  $types=@(Get-Content -LiteralPath $headers | Where-Object {$_ -match '^Content-Type:'})
  if($types.Count -gt 0 -and $types[-1] -match '^Content-Type:\s*(text/html|application/xhtml\+xml)'){throw 'Server returned HTML rather than model data. Move the failed .part aside before retrying.'}
  Assert-ModelFile $part $profile $sha
  Move-Item -LiteralPath $part -Destination $dest
  Remove-Item -LiteralPath $side,$headers -ErrorAction SilentlyContinue
}
function Ask-Port($label,[int]$default) {
  while($true){
    [int]$port=0
    if([int]::TryParse([string](Ask $label $default),[ref]$port) -and $port -ge 1024 -and $port -le 65535){return $port}
    Write-Host 'Enter a port from 1024 to 65535.' -ForegroundColor Yellow
  }
}

function ReleaseAsset($repo,$tag,$pattern) {
  $r=Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases/tags/$tag" -Headers @{'User-Agent'='BasaltPortableInstaller'}
  $a=@($r.assets | Where-Object {$_.name -like $pattern})
  if($a.Count -ne 1){throw "Expected exactly one release asset: $repo $tag $pattern"}
  return $a[0]
}
function Digest($a) { if($a.digest -match '^sha256:([a-fA-F0-9]{64})$'){return $Matches[1]}; return '' }
function EnvSetup($root,$engine) {
  $env:UV_PYTHON_INSTALL_DIR=Join-Path $root 'runtime\python'
  $env:UV_CACHE_DIR=Join-Path $root 'runtime\cache'
  $env:UV_PYTHON_PREFERENCE='only-managed'
  $env:UV_PYTHON_INSTALL_REGISTRY='0'
  $env:UV_PYTHON_INSTALL_BIN='0'
  $env:Path=(Join-Path $engine 'bin')+';'+$env:Path
}
# Defaults are configuration, not executable commands. Unknown models keep neutral chat settings.
function Get-ModelProfile($catalog,$model) {
  if(!$model){return $null}
  $name=[IO.Path]::GetFileName($model) -replace '^[a-fA-F0-9]{12}-',''
  return ($catalog.models | Where-Object {$_.name -eq $name} | Select-Object -First 1)
}
function Get-ProfileDefaults($profile) {
  if($profile -and $profile.runtimeDefaults){return $profile.runtimeDefaults}
  return [pscustomobject]@{contextSize=32768;kvCache='nvfp4';pleIO='direct';scriptFilter='auto';expertCache='auto';drafter=''}
}
function Get-ChatDefaults($profile) {
  if($profile -and $profile.chatDefaults){return $profile.chatDefaults}
  return [pscustomobject]@{reasoning_effort=$null;temperature=$null;top_p=$null;top_k=$null;max_tokens=$null;seed=$null}
}
function Set-ConfigField($cfg,[string]$name,$value) {
  $cfg | Add-Member -NotePropertyName $name -NotePropertyValue $value -Force
}
function Write-LocalJson($file,$data) {
  $tmp="$file.tmp"
  [IO.File]::WriteAllText($tmp,($data | ConvertTo-Json -Depth 10),[Text.UTF8Encoding]::new($false))
  Move-Item -LiteralPath $tmp -Destination $file -Force
}
function Publish-ChatDefaults($root,$cfg,$profile) {
  $defaults=Get-ChatDefaults $profile
  if($cfg.PSObject.Properties['chatDefaults'] -and $cfg.chatDefaults){$defaults=$cfg.chatDefaults}
  $sha=[Security.Cryptography.SHA256]::Create()
  try {$key=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($root+'|'+$cfg.model))).Replace('-','')}
  finally {$sha.Dispose()}
  # Only allowlisted chat fields are published; never expose full config or local paths.
  $safe=[ordered]@{}
  foreach($name in @('reasoning_effort','temperature','top_p','top_k','max_tokens','seed')){$safe[$name]=$defaults.$name}
  Write-LocalJson (Join-Path $root 'web\model-defaults.json') ([ordered]@{schemaVersion=1;storageKey=$key;model=[IO.Path]::GetFileName([string]$cfg.model);chatDefaults=$safe;apiPort=$cfg.apiPort;contextSize=$cfg.context})
}
function Test-Hardware($policy) {
  Write-Host "=== Basalt Portable $($manifest.installerVersion) - Hardware check ==="
  if(!$policy){throw 'Hardware policy missing in sources.json.'}
  if(-not [Environment]::Is64BitOperatingSystem -or $env:PROCESSOR_ARCHITECTURE -ne 'AMD64'){throw 'Native Windows x64 is required. No downloads started.'}
  $os=Get-CimInstance Win32_OperatingSystem
  if([int]$os.BuildNumber -lt 18362){throw 'Windows 10 1903 or newer is required.'}
  Write-Host "[OK] Windows x64, build $($os.BuildNumber)"
  $gpu=Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue
  if(!$gpu){throw 'NVIDIA driver / nvidia-smi not found. Install a current NVIDIA driver first. No downloads started.'}
  $lines=@(& $gpu.Source '--query-gpu=index,name,compute_cap,memory.total,driver_version' '--format=csv,noheader,nounits')
  if($LASTEXITCODE -ne 0 -or $lines.Count -eq 0){throw 'NVIDIA hardware query failed. No downloads started.'}
  $cards=@(foreach($line in $lines){
    $p=$line -split '\s*,\s*',5
    [int]$vram=0
    if($p.Count -ne 5 -or ![int]::TryParse($p[3].Trim(),[ref]$vram)){throw "Cannot parse NVIDIA GPU information: $line"}
    [pscustomobject]@{Index=$p[0].Trim();Name=$p[1].Trim();Capability=$p[2].Trim();VRAMMiB=$vram;Driver=$p[4].Trim()}
  })
  foreach($card in $cards){Write-Host ('GPU {0}: {1} | compute {2} | {3} MiB VRAM | driver {4}' -f $card.Index,$card.Name,$card.Capability,$card.VRAMMiB,$card.Driver)}
  $compatible=@($cards | Where-Object {$_.Capability -in @($policy.computeCapabilities)})
  if($compatible.Count -eq 0){throw 'No supported Blackwell sm_120 GPU found. No downloads started.'}
  $eligible=@($compatible | Where-Object {$_.VRAMMiB -ge $policy.minVRAMMiB} | Sort-Object VRAMMiB -Descending)
  if($eligible.Count -eq 0){throw "Blackwell GPU found, but this installer requires at least $($policy.minVRAMMiB) MiB VRAM. No downloads started."}
  Write-Host "[OK] Supported Blackwell GPU: $($eligible[0].Name)" -ForegroundColor Green
  if($cards.Count -gt 1){Write-Host '[NOTE] Multiple GPUs detected. Check the selected GPU in the Basalt startup log.' -ForegroundColor Yellow}
  $cs=Get-CimInstance Win32_ComputerSystem
  $total=[double]$cs.TotalPhysicalMemory / 1GB
  $free=[double]$os.FreePhysicalMemory / 1MB
  Write-Host ('System RAM: {0:N2} GiB total, {1:N2} GiB currently available' -f $total,$free)
  if($total -lt $policy.minSystemRAMGiB){throw "This installer requires at least $($policy.minSystemRAMGiB) GiB visible system RAM (32 GB class). No downloads started."}
  Write-Host '[OK] System RAM meets installer minimum.' -ForegroundColor Green
  $warning=$free -lt $policy.recommendedFreeRAMGiB
  if($warning){Write-Host "[WARNING] Less than $($policy.recommendedFreeRAMGiB) GiB RAM currently available. Close other applications before running large models." -ForegroundColor Yellow}
  Write-Host 'Hardware check passed. Model-specific memory requirements still apply.' -ForegroundColor Green
  return [pscustomobject]@{Warning=$warning;VRAMGiB=($eligible[0].VRAMMiB/1024);FreeRAMGiB=$free;TotalRAMGiB=$total;VRAMMiB=$eligible[0].VRAMMiB}
}
try {
 $manifest=Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'sources.json') | ConvertFrom-Json
 if($Mode -eq 'Setup') {
  $welcomeFile = Join-Path $PSScriptRoot 'Welcome.txt'
  if(Test-Path -LiteralPath $welcomeFile -PathType Leaf) {
    try {
      Write-Host ((Get-Content -LiteralPath $welcomeFile -Raw -Encoding UTF8).Replace('{{VERSION}}',[string]$manifest.installerVersion)) -ForegroundColor Cyan
    } catch {
      Write-Host "Could not read Welcome.txt: $_" -ForegroundColor Yellow
    }
    Write-Host ''
  }
 }
 if($Mode -in @('Setup','Check')) {
  $manifest=Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'sources.json') | ConvertFrom-Json
 }
 if($Mode -eq 'Check'){ $null=Test-Hardware $manifest.hardware; exit 0 }
 if($Mode -eq 'Setup') {
  $hardware=Test-Hardware $manifest.hardware
  if($hardware.Warning){
    if((Read-Host 'Available RAM is below the recommendation. Continue? [y/N]') -notin @('y','yes','j','ja')){throw 'Setup cancelled before any downloads.'}
  }
  $root=Full (Ask 'Installation directory (new or dedicated)' (Join-Path $env:LOCALAPPDATA 'BasaltPortable'))
  $models=Full (Ask 'Model directory' (Join-Path $root 'models'))
  $tag=Ask 'Basalt release tag' $manifest.basaltTag
  if($tag -notmatch '^v\d+\.\d+\.\d+$'){throw 'Expected release tag vX.Y.Z'}
  $running=Open-RuntimeEvent (Get-RuntimeNames $root).Stop
  if($running){$running.Dispose();throw 'Stop the existing runtime in the selected installation before setup.'}
  $priorPath=Join-Path $root 'config.json'
  if(Test-Path -LiteralPath $priorPath){
    $prior=Get-Content -Raw -LiteralPath $priorPath | ConvertFrom-Json
    if($prior.apiPort){$script:ApiPort=[int]$prior.apiPort}; if($prior.webPort){$script:WebPort=[int]$prior.webPort}
  }
  while($true){
    $script:ApiPort=Ask-Port 'API port' $script:ApiPort
    $script:WebPort=Ask-Port 'Web interface port' $script:WebPort
    if($script:ApiPort -eq $script:WebPort){Write-Host 'Ports must be different.';continue}
    $occupied=@(Get-RuntimeListeners)
    if($occupied.Count){
      foreach($l in $occupied){Show-RuntimeOwner (Get-RuntimeOwner $root $l)}
      if((Read-Host 'Ports occupied. Keep for later startup? [y/N]') -notin @('y','yes','j','ja')){continue}
    }
    break
  }
  Write-Host "Install: $root | Models: $models | Engine: $tag | API: $script:ApiPort | Web: $script:WebPort"
  if((Read-Host 'Continue installation? [Y/n]') -notin @('','y','yes','j','ja')){Write-Host 'Installation cancelled.';exit 0}
  $engine=Join-Path $root "engine\$tag"; $downloads=Join-Path $root 'downloads'; $uvdir=Join-Path $root 'runtime\uv'
  foreach($d in @($root,$models,$engine,$downloads,$uvdir,(Join-Path $root 'web'))){New-Item -ItemType Directory -Force -Path $d | Out-Null}
  if(!(Test-Path -LiteralPath (Join-Path $engine 'bin\basalt.exe'))){
    $a=ReleaseAsset 'jesdga95/basalt' $tag '*windows-x64.zip'; $zip=Join-Path $downloads $a.name
    Download $a.browser_download_url $zip (Digest $a)
    $stage=Join-Path $downloads ([guid]::NewGuid().ToString()); Expand-Archive -LiteralPath $zip -DestinationPath $stage
    $exe=@(Get-ChildItem -LiteralPath $stage -Recurse -File -Filter basalt.exe | Where-Object {$_.Directory.Name -eq 'bin'})
    if($exe.Count -ne 1){throw 'Unexpected Basalt archive structure'}
    Copy-Item -Path (Join-Path $exe[0].Directory.Parent.FullName '*') -Destination $engine -Recurse -Force
    Remove-Item -LiteralPath $stage -Recurse -Force
  }
  $bin=Join-Path $engine 'bin'; $dlls=@('cublas64_13.dll','cublasLt64_13.dll')
  if(@($dlls | Where-Object {!(Test-Path -LiteralPath (Join-Path $bin $_))}).Count -gt 0){
    $zip=Join-Path $downloads ([IO.Path]::GetFileName(([uri]$manifest.cublasUrl).AbsolutePath)); Download $manifest.cublasUrl $zip $manifest.cublasSha256
    $stage=Join-Path $downloads ([guid]::NewGuid().ToString()); Expand-Archive -LiteralPath $zip -DestinationPath $stage
    foreach($dll in $dlls){$f=@(Get-ChildItem -LiteralPath $stage -Recurse -File -Filter $dll); if($f.Count -ne 1){throw "Unexpected archive: $dll"}; Copy-Item -LiteralPath $f[0].FullName -Destination $bin -Force}
    Get-ChildItem -LiteralPath $stage -Recurse -File | Where-Object {$_.Name -match '^(LICENSE|NOTICE)'} | ForEach-Object {Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $engine ('cuBLAS-'+$_.Name)) -Force}
    Remove-Item -LiteralPath $stage -Recurse -Force
  }
  $uv=Join-Path $uvdir 'uv.exe'
  if(!(Test-Path -LiteralPath $uv)){
    $uvTag=$manifest.uvTag; if($uvTag -eq 'latest'){ $uvTag=(Invoke-RestMethod -Uri 'https://api.github.com/repos/astral-sh/uv/releases/latest' -Headers @{'User-Agent'='BasaltPortableInstaller'}).tag_name }; Write-Host "uv release: $uvTag"; $a=ReleaseAsset 'astral-sh/uv' $uvTag '*x86_64-pc-windows-msvc.zip'; $zip=Join-Path $downloads ($uvTag+'-'+$a.name); Download $a.browser_download_url $zip (Digest $a)
    $stage=Join-Path $downloads ([guid]::NewGuid().ToString()); Expand-Archive -LiteralPath $zip -DestinationPath $stage
    $f=@(Get-ChildItem -LiteralPath $stage -Recurse -File -Filter uv.exe); if($f.Count -ne 1){throw 'Unexpected uv archive'}; Copy-Item -LiteralPath $f[0].FullName -Destination $uv
    Remove-Item -LiteralPath $stage -Recurse -Force
  }
  EnvSetup $root $engine
  Push-Location $engine
  try { Native $uv @('python','install',$manifest.python); Native $uv @('sync','--locked','--python',$manifest.python); Native (Join-Path $bin 'basalt.exe') @('doctor') } finally {Pop-Location}
  $catalog=Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'models.json') | ConvertFrom-Json
  if($catalog.schemaVersion -ne 1){throw 'Unsupported model catalogue schema'}
  $entries=@($catalog.models)
  $localFiles=@(foreach($f in Get-ChildItem -LiteralPath $models -File -Filter '*.basalt'){try{Assert-ModelFile $f.FullName; $f}catch{Write-Host "Ignoring invalid local model $($f.Name): $_" -ForegroundColor Yellow}})
  $hardware.FreeRAMGiB=[double](Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB
  $recommended=-1
  for($i=0;$i -lt $entries.Count;$i++){
    $e=$entries[$i]
    if($hardware.VRAMMiB -ge $e.minVRAMMiB -and $hardware.TotalRAMGiB -ge $e.minSystemRAMGiB -and $hardware.FreeRAMGiB -ge $e.recommendedFreeRAMGiB -and [version]($tag.TrimStart('v')) -ge [version]$e.minEngineVersion){
      if($recommended -lt 0 -or $e.minVRAMMiB -gt $entries[$recommended].minVRAMMiB){$recommended=$i}
    }
  }
  $model=''; $drafter=''; $defaultContext=32768
  while($true){
    Write-Host ''
    Write-Host '=== Model catalogue (Qwen4 STQ v2) ===' -ForegroundColor Cyan
    Write-Host ('GPU: {0:N1} GiB VRAM | RAM: {1:N1} GiB total / {2:N1} GiB free' -f $hardware.VRAMGiB,$hardware.TotalRAMGiB,$hardware.FreeRAMGiB)
    for($i=0;$i -lt $entries.Count;$i++){
      $e=$entries[$i]; $status='CHECK MEMORY / VERSION'
      if($i -eq $recommended){$status='RECOMMENDED'}
      elseif($hardware.VRAMMiB -ge $e.minVRAMMiB -and $hardware.TotalRAMGiB -ge $e.minSystemRAMGiB -and $hardware.FreeRAMGiB -ge $e.recommendedFreeRAMGiB -and [version]($tag.TrimStart('v')) -ge [version]$e.minEngineVersion){$status='Alternative'}
      Write-Host ('{0}: {1} | {2:N2} GiB download | {3}' -f ($i+1),$e.name,$e.sizeGiB,$status)
    }
    for($i=0;$i -lt $localFiles.Count;$i++){Write-Host ('L{0}: {1} ({2:N2} GiB, local)' -f ($i+1),$localFiles[$i].Name,($localFiles[$i].Length/1GB))}
    Write-Host 'D: custom download URL'
    Write-Host 'P: use an existing model file (full path including filename)'
    Write-Host 'S or Enter: skip'
    Write-Host 'Recommendations are estimates, not a guarantee of model fit.'
    $choice=(Read-Host 'Model').Trim(); $selected=$null; $url=''; $sha=''; $name=''; $expectedGiB=0
    if($choice -in @('','S')){break}
    [int]$n=0
    if([int]::TryParse($choice,[ref]$n) -and $n -ge 1 -and $n -le $entries.Count){
      $selected=$entries[$n-1]
      if([version]($tag.TrimStart('v')) -lt [version]$selected.minEngineVersion){Write-Host 'Engine version too old for this model.' -ForegroundColor Yellow;continue}
      if($hardware.VRAMMiB -lt $selected.minVRAMMiB -or $hardware.TotalRAMGiB -lt $selected.minSystemRAMGiB -or $hardware.FreeRAMGiB -lt $selected.recommendedFreeRAMGiB){
        if((Read-Host 'Below model recommendation. Continue anyway? [y/N]') -notin @('y','yes','j','ja')){continue}
      }
      $url=$selected.url; $sha=$selected.sha256; $name=$selected.name; $expectedGiB=$selected.sizeGiB
    } elseif($choice -eq 'D'){
      $url=(Read-Host 'HTTPS model URL (Hugging Face blob or resolve accepted)').Trim()
      $u=$null
      if(![uri]::TryCreate($url,[UriKind]::Absolute,[ref]$u) -or $u.Scheme -ne 'https'){Write-Host 'Invalid HTTPS URL.' -ForegroundColor Yellow;continue}
      if($u.Host -eq 'huggingface.co' -and $u.AbsolutePath -match '^/[^/]+/[^/]+/blob/'){$url=$url -replace '^(https://huggingface\.co/[^/]+/[^/]+/)blob/','$1resolve/'; $u=[uri]$url}
      $name=[IO.Path]::GetFileName($u.AbsolutePath)
      if($name -notmatch '^[A-Za-z0-9_.-]+\.basalt$'){Write-Host 'Invalid model filename.' -ForegroundColor Yellow;continue}
      $sha=(Read-Host 'Expected SHA256 (recommended, blank skips checksum)').Trim()
      if($sha -and $sha -notmatch '^[a-fA-F0-9]{64}$'){Write-Host 'Invalid SHA256.' -ForegroundColor Yellow;continue}
    } elseif($choice -match '^L(\d+)$'){
      [int]$idx=0
      if(![int]::TryParse($Matches[1],[ref]$idx) -or $idx -lt 1 -or $idx -gt $localFiles.Count){Write-Host 'Invalid local model number.';continue}
      $candidate=$localFiles[$idx-1].FullName
      try {Assert-ModelFile $candidate (Get-ModelProfile $catalog $candidate)} catch {Write-Host "Invalid model: $_" -ForegroundColor Yellow;continue}
      $model=$candidate;break
    } else {
      if($choice -eq 'P'){
        Write-Host 'Enter the full path to an existing model file, including the filename and .basalt extension.'
        Write-Host 'Example: D:\AI\Models\Qwen4-35B-A3B.basalt'
        $choice=(Read-Host 'Model file path (including filename)').Trim()
        if([string]::IsNullOrWhiteSpace($choice)){continue}
      }
      try{$candidate=Full $choice}catch{Write-Host 'Invalid path. Enter the full path including the .basalt filename.' -ForegroundColor Yellow;continue}
      if(Test-Path -LiteralPath $candidate -PathType Container){
        Write-Host 'The specified path is a directory. Please enter the full path including the .basalt filename.' -ForegroundColor Yellow
        continue
      }
      if($candidate -notmatch '\.basalt$'){Write-Host 'Please include the model filename with the .basalt extension.' -ForegroundColor Yellow;continue}
      if(!(Test-Path -LiteralPath $candidate -PathType Leaf)){Write-Host 'Model file not found. Check the full path and filename.' -ForegroundColor Yellow;continue}
      try {Assert-ModelFile $candidate (Get-ModelProfile $catalog $candidate)} catch {Write-Host "Invalid model: $_" -ForegroundColor Yellow;continue}
      $model=$candidate;break
    }
    $candidate=Join-Path $models $name
    if($selected -and $sha){
      # Keep catalogue partials separate from custom downloads and older revisions.
      $candidate=Join-Path $models ($sha.Substring(0,12)+'-'+$name)
    }
    if(!(Test-Path -LiteralPath $candidate -PathType Leaf)){
      if($expectedGiB -gt 0){
        $drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($candidate))
        $partial=0; if(Test-Path -LiteralPath "$candidate.part"){$partial=(Get-Item -LiteralPath "$candidate.part").Length / 1GB}
        $needed=[Math]::Max(0,$expectedGiB-$partial)+1
        if($drive.AvailableFreeSpace / 1GB -lt $needed){Write-Host ('Insufficient disk space. Need about {0:N2} GiB more.' -f $needed) -ForegroundColor Yellow;continue}
      } else {Write-Host 'Custom download size unknown. Ensure enough disk space.' -ForegroundColor Yellow}
      Write-Host "Source: $url"
      if((Read-Host 'Download may be tens of GB. Type YES to continue') -ne 'YES'){continue}
    }
    try {Download-Model $url $candidate (Get-ModelProfile $catalog $candidate) $sha}catch{Write-Host "Model download/verification failed: $_" -ForegroundColor Yellow; Write-Host 'Choose another model or retry. For checksum mismatch, inspect/remove the failed file or .part first.';continue}
    $model=$candidate
    if($selected){$drafter=$selected.drafter;$defaultContext=$selected.recommendedContext}
    break
  }
  if($model -and !$drafter -and [IO.Path]::GetFileName($model) -match 'STQ-2\.500bpw-8GB\.basalt$'){$drafter='mtp'}
  if($model -and (Test-Path -LiteralPath $model -PathType Leaf)){
    $size=(Get-Item -LiteralPath $model).Length / 1GB
    $freeNow=[double](Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB
    $roughBudget=[Math]::Max(0,$freeNow-4)+[Math]::Max(0,$hardware.VRAMGiB-2)
    Write-Host ('Model file: {0:N2} GiB; rough available memory budget: {1:N2} GiB' -f $size,$roughBudget)
    if($size -gt $roughBudget){
      Write-Host '[WARNING] Model file exceeds the rough memory budget. Actual runtime memory can differ; split packs and context also affect sizing.' -ForegroundColor Yellow
      if((Read-Host 'Keep this model configured anyway? [y/N]') -notin @('y','yes','j','ja')){$model='';Write-Host 'Model retained on disk; configuration skipped.'}
    }
  }
  $profile=Get-ModelProfile $catalog $model
  $defaults=Get-ProfileDefaults $profile
  $defaultContext=$defaults.contextSize
  if($profile){$drafter=$defaults.drafter}
  $chatDefaults=Get-ChatDefaults $profile
  $existingConfig=Join-Path $root 'config.json'
  if(Test-Path -LiteralPath $existingConfig){
    $previous=Get-Content -Raw -LiteralPath $existingConfig | ConvertFrom-Json
    if($previous.model -eq $model -and $previous.context -ge 1024){$defaultContext=$previous.context}
  }
  while ($true) {
    $rawContext = Ask 'Context tokens (integer, Enter = default)' "$defaultContext"
    [int]$context = 0
    if ([int]::TryParse([string]$rawContext, [ref]$context) -and $context -ge 1024) { break }
    Write-Host 'Invalid context. Enter an integer >= 1024, or press Enter for 32768.' -ForegroundColor Yellow
  }
  $cfg=[pscustomobject][ordered]@{engine="engine\$tag";model=$model;context=$context;drafter=$drafter;kv=$defaults.kvCache;pleIo=$defaults.pleIO;scriptFilter=$defaults.scriptFilter;expertCache=$defaults.expertCache;chatDefaults=$chatDefaults;apiPort=$script:ApiPort;webPort=$script:WebPort}
  $configPath=Join-Path $root 'config.json'
  if(Test-Path -LiteralPath $configPath){
    $old=Get-Content -Raw -LiteralPath $configPath | ConvertFrom-Json
    if($old.model -eq $model){
      foreach($name in @('kv','pleIo','scriptFilter','expertCache','drafter','chatDefaults')){
        if($old.PSObject.Properties[$name]){Set-ConfigField $cfg $name $old.$name}
      }
    }
    Copy-Item -LiteralPath $configPath -Destination "$configPath.bak" -Force
  }
  Write-LocalJson $configPath $cfg
  Publish-ChatDefaults $root $cfg $profile
  $srcWeb=Join-Path $PSScriptRoot 'web\index.html'; $dstWeb=Join-Path $root 'web\index.html'; if($srcWeb -ne $dstWeb){Copy-Item -LiteralPath $srcWeb -Destination $dstWeb -Force}
  foreach($f in @('Installer.ps1','Runtime.ps1','WebServer.py','Setup.cmd','Start.cmd','Stop.cmd','Restore-Engine-Defaults.cmd','Check-Hardware.cmd','sources.json','models.json','README.txt')) { $src=Join-Path $PSScriptRoot $f; $dst=Join-Path $root $f; if($src -ne $dst){Copy-Item -LiteralPath $src -Destination $dst -Force} }
  $welcomeSource = Join-Path $PSScriptRoot 'Welcome.txt'
  $welcomeTarget = Join-Path $root 'Welcome.txt'
  if((Test-Path -LiteralPath $welcomeSource -PathType Leaf) -and !(Test-Path -LiteralPath $welcomeTarget)) {
    try { Copy-Item -LiteralPath $welcomeSource -Destination $welcomeTarget } catch { Write-Host "Could not copy Welcome.txt: $_" -ForegroundColor Yellow }
  }
  Write-Host ''
  Write-Host '==================================================' -ForegroundColor Green
  Write-Host ' Basalt Portable - Installation successful' -ForegroundColor Green
  Write-Host '==================================================' -ForegroundColor Green
  Write-Host "Installation: $root"
  Write-Host "Engine:       $tag"
  Write-Host "Start script: $(Join-Path $root 'Start.cmd')"
  if ($model -and (Test-Path -LiteralPath $model -PathType Leaf)) {
    Write-Host "Model:        $model"
    while ($true) {
      $answer = (Read-Host 'Start Basalt and open the web interface now? [Y/n]').Trim()
      if ($answer -in @('', 'y', 'yes', 'j', 'ja')) {
        try {
          & (Join-Path $PSHOME 'powershell.exe') -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Installer.ps1') -Mode Start
          if ($LASTEXITCODE -ne 0) { throw 'Runtime startup failed. See the messages above and logs\runtime.log.' }
        } catch {
          Write-Host "Could not launch automatically: $_" -ForegroundColor Yellow
          Write-Host 'Installation remains complete. Run Start.cmd manually.'
          $null = Read-Host 'Press Enter to close setup'
        }
        break
      }
      if ($answer -in @('n', 'no', 'nein')) { break }
      Write-Host 'Please enter Y or N (Enter = Yes).' -ForegroundColor Yellow
    }
  } else {
    Write-Host 'No model configured. Run Setup again to select a model before starting.' -ForegroundColor Yellow
  }
  Write-Host 'You can start Basalt later using Start.cmd in the installation directory.' 
 } else {
  $root=$PSScriptRoot
  $cfg=Get-Content -Raw -LiteralPath (Join-Path $root 'config.json') | ConvertFrom-Json
  $script:ApiPort=[int]$cfg.apiPort; $script:WebPort=[int]$cfg.webPort
  if($script:ApiPort -lt 1024 -or $script:ApiPort -gt 65535 -or $script:WebPort -lt 1024 -or $script:WebPort -gt 65535 -or $script:ApiPort -eq $script:WebPort){throw 'Invalid configured ports.'}
  if ($Mode -eq 'Stop') { Stop-Runtime $root; exit 0 }
  $catalog=Get-Content -Raw -LiteralPath (Join-Path $root 'models.json') | ConvertFrom-Json
  $profile=Get-ModelProfile $catalog $cfg.model
  if($Mode -eq 'RestoreDefaults'){
    $running=Open-RuntimeEvent (Get-RuntimeNames $root).Stop
    if($running){$running.Dispose();throw 'Stop the runtime before restoring engine defaults.'}
    $defaults=Get-ProfileDefaults $profile
    Write-Host "Restore engine defaults: context $($defaults.contextSize), KV $($defaults.kvCache), PLE $($defaults.pleIO), script filter $($defaults.scriptFilter), expert cache $($defaults.expertCache)."
    if((Read-Host 'Restore engine defaults? [y/N]') -notin @('y','yes','j','ja')){exit 0}
    $configPath=Join-Path $root 'config.json'
    Copy-Item -LiteralPath $configPath -Destination "$configPath.bak" -Force
    Set-ConfigField $cfg 'context' $defaults.contextSize
    Set-ConfigField $cfg 'kv' $defaults.kvCache
    Set-ConfigField $cfg 'pleIo' $defaults.pleIO
    Set-ConfigField $cfg 'scriptFilter' $defaults.scriptFilter
    Set-ConfigField $cfg 'expertCache' $defaults.expertCache
    Set-ConfigField $cfg 'drafter' $defaults.drafter
    Write-LocalJson $configPath $cfg
    Write-Host 'Engine defaults restored. Start.cmd applies them on next start.' -ForegroundColor Green
    exit 0
  }
  if($Mode -eq 'Engine'){Publish-ChatDefaults $root $cfg $profile}
  $engine=Join-Path $root $cfg.engine; EnvSetup $root $engine; $python=Join-Path $engine '.venv\Scripts\python.exe'; $exe=Join-Path $engine 'bin\basalt.exe'
  if(!$cfg.model -or !(Test-Path -LiteralPath $cfg.model -PathType Leaf)){throw 'Set model to a valid full model path in config.json.'}
  Assert-ModelFile $cfg.model
  if(!(Test-Path -LiteralPath $python) -or !(Test-Path -LiteralPath $exe)){throw 'Incomplete installation; run Setup again.'}
  if($Mode -eq 'Engine'){ Start-RuntimeSupervisor $root $cfg $engine $exe $python; exit 0 }
  else { Start-Runtime $root }
 }
} catch {Write-Host $_ -ForegroundColor Red; exit 1}
