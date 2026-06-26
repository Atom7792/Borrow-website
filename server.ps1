param(
  [int]$Port = 8080,
  [string]$Root = $PSScriptRoot
)

$ErrorActionPreference = 'Stop'

$listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Any, $Port)

$dataDir = Join-Path $Root 'data'
$uploadDir = Join-Path $Root 'uploads'
$listingsFile = Join-Path $dataDir 'listings.json'
$usersFile = Join-Path $dataDir 'users.json'
$borrowLogFile = Join-Path $dataDir 'borrow_log.txt'

New-Item -ItemType Directory -Force -Path $dataDir | Out-Null
New-Item -ItemType Directory -Force -Path $uploadDir | Out-Null

if (-not (Test-Path $borrowLogFile)) {
  New-Item -ItemType File -Force -Path $borrowLogFile | Out-Null
}

if (-not (Test-Path $listingsFile)) {
  @'
[]
'@ | Set-Content -Path $listingsFile -Encoding utf8
}

if (-not (Test-Path $usersFile)) {
  @'
[
  {
    "username": "admin",
    "password": "admin",
    "role": "admin"
  }
]
'@ | Set-Content -Path $usersFile -Encoding utf8
}

function Expand-Items([object]$Items) {
    foreach ($item in $Items) {
      if ($item -is [array]) {
        Expand-Items $item
      } elseif ($null -ne $item -and ($item.PSObject.Properties.Name -contains 'value') -and $item.value -is [array]) {
        Expand-Items $item.value
      } else {
        $item
      }
    }
}

function Get-Listings {
  $content = Get-Content -Path $listingsFile -Raw
  if ([string]::IsNullOrWhiteSpace($content)) {
    return @()
  }

  $rawListings = $content | ConvertFrom-Json
  $listings = @()
  foreach ($item in (Expand-Items $rawListings)) {
    $listings += $item
  }

  $listings
}

function Save-Listings([object[]]$listings) {
  ConvertTo-Json -InputObject $listings -Depth 10 | Set-Content -Path $listingsFile -Encoding utf8
}

function Get-Users {
  $content = Get-Content -Path $usersFile -Raw
  if ([string]::IsNullOrWhiteSpace($content)) {
    return @()
  }

  $rawUsers = $content | ConvertFrom-Json
  $users = @()
  foreach ($item in (Expand-Items $rawUsers)) {
    $users += $item
  }
  $users
}

function Save-Users([object[]]$users) {
  ConvertTo-Json -InputObject $users -Depth 10 | Set-Content -Path $usersFile -Encoding utf8
}

function Get-UserByUsername([string]$Username) {
  if ([string]::IsNullOrWhiteSpace($Username)) {
    return $null
  }

  $normalizedUsername = $Username.Trim()
  $users = Get-Users
  foreach ($user in $users) {
    if ([string]$user.username -ieq $normalizedUsername) {
      return $user
    }
  }

  return $null
}

function Get-SafeUser([object]$User) {
  if (-not $User) {
    return $null
  }

  [ordered]@{
    username = [string]$User.username
    role = [string]$User.role
  }
}

function Get-RequestUser([object]$Request) {
  if (-not $Request.Headers.ContainsKey('x-auth-username')) {
    return $null
  }

  Get-UserByUsername $Request.Headers['x-auth-username']
}

function Test-IsAdmin([object]$Request) {
  $user = Get-RequestUser $Request
  $user -and [string]$user.role -eq 'admin'
}

function Get-ContentType([string]$path) {
  switch ([IO.Path]::GetExtension($path).ToLowerInvariant()) {
    '.html' { 'text/html; charset=utf-8' }
    '.css' { 'text/css; charset=utf-8' }
    '.js' { 'application/javascript; charset=utf-8' }
    '.json' { 'application/json; charset=utf-8' }
    '.png' { 'image/png' }
    '.jpg' { 'image/jpeg' }
    '.jpeg' { 'image/jpeg' }
    '.gif' { 'image/gif' }
    '.webp' { 'image/webp' }
    '.svg' { 'image/svg+xml' }
    default { 'application/octet-stream' }
  }
}

function Send-Json([System.Net.HttpListenerResponse]$Response, [object]$Payload, [int]$StatusCode = 200) {
  $bytes = [Text.Encoding]::UTF8.GetBytes(($Payload | ConvertTo-Json -Depth 10))
  $Response.StatusCode = $StatusCode
  $Response.ContentType = 'application/json; charset=utf-8'
  $Response.ContentLength64 = $bytes.Length
  $Response.OutputStream.Write($bytes, 0, $bytes.Length)
  $Response.OutputStream.Close()
}

function Send-Text([System.Net.HttpListenerResponse]$Response, [string]$Text, [int]$StatusCode = 200, [string]$ContentType = 'text/plain; charset=utf-8') {
  throw 'Send-Text is not used with the TCP server.'
}

function Get-LanAddresses {
  [System.Net.Dns]::GetHostAddresses([System.Net.Dns]::GetHostName()) |
    Where-Object { $_.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork -and -not $_.IPAddressToString.StartsWith('127.') } |
    Select-Object -ExpandProperty IPAddressToString -Unique
}

function Read-BodyText([System.Net.HttpListenerRequest]$Request) {
  $reader = [IO.StreamReader]::new($Request.InputStream, $Request.ContentEncoding)
  try {
    $reader.ReadToEnd()
  } finally {
    $reader.Close()
  }
}

function Remove-Photo([string]$Url) {
  if ([string]::IsNullOrWhiteSpace($Url)) { return }
  if (-not $Url.StartsWith('/uploads/', [System.StringComparison]::OrdinalIgnoreCase)) { return }

  $candidatePath = [IO.Path]::GetFullPath((Join-Path $Root $Url.TrimStart('/')))
  $uploadPath = [IO.Path]::GetFullPath($uploadDir)

  if ($candidatePath.StartsWith($uploadPath, [System.StringComparison]::OrdinalIgnoreCase) -and (Test-Path $candidatePath)) {
    Remove-Item -Path $candidatePath -Force -ErrorAction SilentlyContinue
  }
}

function Save-Photo([string]$DataUrl, [string]$Title) {
  if ([string]::IsNullOrWhiteSpace($DataUrl)) {
    return ''
  }

  if ($DataUrl -notmatch '^data:(image\/(png|jpeg|jpg|gif|webp|svg\+xml));base64,(.+)$') {
    return ''
  }

  $mime = $Matches[1].ToLowerInvariant()
  $extension = switch ($mime) {
    'image/png' { '.png' }
    'image/jpeg' { '.jpg' }
    'image/jpg' { '.jpg' }
    'image/gif' { '.gif' }
    'image/webp' { '.webp' }
    'image/svg+xml' { '.svg' }
    default { '.img' }
  }

  $safeTitle = ($Title -replace '[^a-zA-Z0-9]+', '-').Trim('-').ToLowerInvariant()
  if ([string]::IsNullOrWhiteSpace($safeTitle)) {
    $safeTitle = 'listing'
  }

  $fileName = '{0}-{1}{2}' -f $safeTitle, ([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()), $extension
  $filePath = Join-Path $uploadDir $fileName
  $bytes = [Convert]::FromBase64String($Matches[3])
  [IO.File]::WriteAllBytes($filePath, $bytes)
  return "/uploads/$fileName"
}

function Send-Response([System.IO.Stream]$Stream, [int]$StatusCode, [string]$StatusText, [string]$ContentType, [byte[]]$BodyBytes, [hashtable]$Headers = @{}) {
  $headerText = "HTTP/1.1 $StatusCode $StatusText`r`nContent-Type: $ContentType`r`nContent-Length: $($BodyBytes.Length)`r`nConnection: close`r`n"
  foreach ($headerName in $Headers.Keys) {
    $headerText += "${headerName}: $($Headers[$headerName])`r`n"
  }

  $headerText += "`r`n"
  $headerBytes = [Text.Encoding]::UTF8.GetBytes($headerText)
  $Stream.Write($headerBytes, 0, $headerBytes.Length)
  if ($BodyBytes.Length -gt 0) {
    $Stream.Write($BodyBytes, 0, $BodyBytes.Length)
  }
  $Stream.Flush()
}

function Send-TextResponse([System.IO.Stream]$Stream, [int]$StatusCode, [string]$Text, [string]$ContentType = 'text/plain; charset=utf-8') {
  $statusText = switch ($StatusCode) {
    200 { 'OK' }
    201 { 'Created' }
    400 { 'Bad Request' }
    401 { 'Unauthorized' }
    403 { 'Forbidden' }
    404 { 'Not Found' }
    405 { 'Method Not Allowed' }
    409 { 'Conflict' }
    500 { 'Internal Server Error' }
    default { 'OK' }
  }

  $bytes = [Text.Encoding]::UTF8.GetBytes($Text)
  Send-Response -Stream $Stream -StatusCode $StatusCode -StatusText $statusText -ContentType $ContentType -BodyBytes $bytes
}

function Send-JsonResponse([System.IO.Stream]$Stream, [object]$Payload, [int]$StatusCode = 200) {
  $statusText = switch ($StatusCode) {
    200 { 'OK' }
    201 { 'Created' }
    400 { 'Bad Request' }
    401 { 'Unauthorized' }
    403 { 'Forbidden' }
    404 { 'Not Found' }
    405 { 'Method Not Allowed' }
    409 { 'Conflict' }
    500 { 'Internal Server Error' }
    default { 'OK' }
  }

  $bytes = [Text.Encoding]::UTF8.GetBytes(($Payload | ConvertTo-Json -Depth 10))
  Send-Response -Stream $Stream -StatusCode $StatusCode -StatusText $statusText -ContentType 'application/json; charset=utf-8' -BodyBytes $bytes
}

function Send-File([System.IO.Stream]$Stream, [string]$RelativePath) {
  $candidatePath = [IO.Path]::GetFullPath((Join-Path $Root $RelativePath.TrimStart('/')))
  $rootPath = [IO.Path]::GetFullPath($Root)

  if (-not $candidatePath.StartsWith($rootPath, [System.StringComparison]::OrdinalIgnoreCase) -or -not (Test-Path $candidatePath)) {
    Send-TextResponse $Stream 404 'Not found'
    return
  }

  $bytes = [IO.File]::ReadAllBytes($candidatePath)
  Send-Response -Stream $Stream -StatusCode 200 -StatusText 'OK' -ContentType (Get-ContentType $candidatePath) -BodyBytes $bytes
}

function Read-Request([System.IO.Stream]$Stream) {
  $buffer = New-Object byte[] 4096
  $memory = [IO.MemoryStream]::new()
  $headerEnd = -1

  while ($headerEnd -lt 0) {
    $read = $Stream.Read($buffer, 0, $buffer.Length)
    if ($read -le 0) {
      return $null
    }

    $memory.Write($buffer, 0, $read)
    $text = [Text.Encoding]::UTF8.GetString($memory.ToArray())
    $headerEnd = $text.IndexOf("`r`n`r`n")
  }

  $rawBytes = $memory.ToArray()
  $rawText = [Text.Encoding]::UTF8.GetString($rawBytes)
  $headerText = $rawText.Substring(0, $headerEnd)
  $headerBytesLength = [Text.Encoding]::UTF8.GetByteCount($rawText.Substring(0, $headerEnd + 4))
  $headerLines = $headerText -split "`r`n"
  $requestLine = $headerLines[0] -split ' '
  $method = $requestLine[0]
  $requestTarget = $requestLine[1]

  $headers = @{}
  for ($i = 1; $i -lt $headerLines.Count; $i++) {
    $headerLine = $headerLines[$i]
    $separatorIndex = $headerLine.IndexOf(':')
    if ($separatorIndex -gt 0) {
      $name = $headerLine.Substring(0, $separatorIndex).Trim().ToLowerInvariant()
      $value = $headerLine.Substring($separatorIndex + 1).Trim()
      $headers[$name] = $value
    }
  }

  $contentLength = 0
  if ($headers.ContainsKey('content-length')) {
    [void][int]::TryParse($headers['content-length'], [ref]$contentLength)
  }

  while ($rawBytes.Length -lt ($headerBytesLength + $contentLength)) {
    $read = $Stream.Read($buffer, 0, $buffer.Length)
    if ($read -le 0) {
      break
    }

    $memory.Write($buffer, 0, $read)
    $rawBytes = $memory.ToArray()
  }

  $bodyBytes = @()
  if ($contentLength -gt 0 -and $rawBytes.Length -ge ($headerBytesLength + $contentLength)) {
    $bodyBytes = $rawBytes[$headerBytesLength..($headerBytesLength + $contentLength - 1)]
  }

  [pscustomobject]@{
    Method = $method
    Path = ([uri]('http://localhost' + $requestTarget)).AbsolutePath
    Headers = $headers
    BodyText = if ($bodyBytes.Count -gt 0) { [Text.Encoding]::UTF8.GetString($bodyBytes) } else { '' }
  }
}

function Handle-Request([object]$Request, [System.IO.Stream]$Stream) {
  switch ($Request.Path) {
    '/' { Send-File $Stream '/index.html' }
    '/index.html' { Send-File $Stream '/index.html' }
    '/styles.css' { Send-File $Stream '/styles.css' }
    '/script.js' { Send-File $Stream '/script.js' }
    '/README.md' { Send-File $Stream '/README.md' }
    '/statistics.html' { Send-File $Stream '/statistics.html' }
    '/statistics.js' { Send-File $Stream '/statistics.js' }
    '/data/statistics.json' { Send-File $Stream '/data/statistics.json' }
    '/api/auth/login' {
      if ($Request.Method -ne 'POST') {
        Send-TextResponse $Stream 405 'Method not allowed'
        break
      }

      $payload = $Request.BodyText | ConvertFrom-Json
      $username = ([string]$payload.username).Trim()
      $password = [string]$payload.password
      $user = Get-UserByUsername $username

      if (-not $user -or [string]$user.password -ne $password) {
        Send-JsonResponse $Stream @{ error = 'Invalid username or password' } 401
        break
      }

      Send-JsonResponse $Stream @{ user = Get-SafeUser $user }
    }
    '/api/auth/register' {
      if ($Request.Method -ne 'POST') {
        Send-TextResponse $Stream 405 'Method not allowed'
        break
      }

      $payload = $Request.BodyText | ConvertFrom-Json
      $username = ([string]$payload.username).Trim()
      $password = [string]$payload.password

      if ([string]::IsNullOrWhiteSpace($username) -or [string]::IsNullOrWhiteSpace($password)) {
        Send-JsonResponse $Stream @{ error = 'Username and password are required' } 400
        break
      }

      if ($username -ieq 'admin' -or (Get-UserByUsername $username)) {
        Send-JsonResponse $Stream @{ error = 'Username already exists' } 409
        break
      }

      $users = Get-Users
      $user = [ordered]@{
        username = $username
        password = $password
        role = 'student'
      }
      $users = @($users) + $user
      Save-Users $users
      Send-JsonResponse $Stream @{ user = Get-SafeUser $user } 201
    }
    '/api/log' {
      if ($Request.Method -ne 'GET') {
        Send-TextResponse $Stream 405 'Method not allowed'
        break
      }

      if (-not (Test-IsAdmin $Request)) {
        Send-JsonResponse $Stream @{ error = 'Only admin can view the log' } 403
        break
      }

      $logData = ""
      if (Test-Path $borrowLogFile) {
        $logData = [System.IO.File]::ReadAllText($borrowLogFile)
      }
      Send-JsonResponse $Stream @{ log = $logData }
      break
    }
    '/api/listings' {
      if ($Request.Method -eq 'GET') {
        $listings = @(Get-Listings)
        $jsonListings = if ($listings.Count -gt 0) { ConvertTo-Json -InputObject $listings -Depth 10 } else { '[]' }
        Send-TextResponse $Stream 200 ('{"listings":' + $jsonListings + '}') 'application/json; charset=utf-8'
        break
      }

      if ($Request.Method -eq 'POST') {
        if (-not (Test-IsAdmin $Request)) {
          Send-JsonResponse $Stream @{ error = 'Only admin can add listings' } 403
          break
        }

        $payload = $Request.BodyText | ConvertFrom-Json
        $listings = Get-Listings
        $listing = [ordered]@{
          id = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
          title = [string]$payload.title
          category = [string]$payload.category
          borrower = [string]$payload.borrower
          condition = [string]$payload.condition
          details = [string]$payload.details
          borrowed = $false
          photoUrl = Save-Photo ([string]$payload.photoDataUrl) ([string]$payload.title)
          studentCardPhotoUrl = ''
          studentName = ''
          studentId = ''
          studentYear = ''
          dueDate = ''
        }

        $listings = @($listing) + $listings
        Save-Listings $listings
        Send-JsonResponse $Stream @{ listing = $listing } 201
        break
      }

      Send-TextResponse $Stream 405 'Method not allowed'
    }
    '/api/listings/toggle' {
      if ($Request.Method -ne 'POST') {
        Send-TextResponse $Stream 405 'Method not allowed'
        break
      }

      $payload = $Request.BodyText | ConvertFrom-Json
      $requestUser = Get-RequestUser $Request
      if (-not $requestUser) {
        Send-JsonResponse $Stream @{ error = 'Sign in required' } 401
        break
      }

      $listings = Get-Listings
      $target = $listings | Where-Object { [string]$_.id -eq [string]$payload.id } | Select-Object -First 1

      if (-not $target) {
        Send-TextResponse $Stream 404 'Not found'
        break
      }

      foreach ($item in $listings) {
        if ([string]$item.id -eq [string]$payload.id) {
          if (-not ($item.PSObject.Properties.Name -contains 'studentCardPhotoUrl')) {
            $item | Add-Member -NotePropertyName studentCardPhotoUrl -NotePropertyValue ''
          }
          if (-not ($item.PSObject.Properties.Name -contains 'studentName')) {
            $item | Add-Member -NotePropertyName studentName -NotePropertyValue ''
          }
          if (-not ($item.PSObject.Properties.Name -contains 'studentId')) {
            $item | Add-Member -NotePropertyName studentId -NotePropertyValue ''
          }
          if (-not ($item.PSObject.Properties.Name -contains 'studentYear')) {
            $item | Add-Member -NotePropertyName studentYear -NotePropertyValue ''
          }
          if (-not ($item.PSObject.Properties.Name -contains 'dueDate')) {
            $item | Add-Member -NotePropertyName dueDate -NotePropertyValue ''
          }
          $nextBorrowed = -not [bool]$item.borrowed
          if (-not $nextBorrowed -and [string]$requestUser.role -ne 'admin') {
            Send-JsonResponse $Stream @{ error = 'Only admin can mark items as returned' } 403
            return
          }
          # If this is a borrow action (marking as borrowed), enforce year matching
          if ($nextBorrowed) {
            if ([string]$requestUser.role -ne 'admin') {
              $listingBorrowerText = [string]$item.borrower
              $allowedYearMatches = [regex]::Matches($listingBorrowerText, '\\d+') | ForEach-Object { [int]$_.Value }

              if ($allowedYearMatches.Count -gt 0) {
                # extract numeric year from provided studentYear
                $reqYearMatch = [regex]::Match([string]$payload.studentYear, '\\d+')
                if (-not $reqYearMatch.Success) {
                  Send-JsonResponse $Stream @{ error = 'Year required to borrow this item' } 403
                  return
                }
                $reqYear = [int]$reqYearMatch.Value
                if (-not ($allowedYearMatches -contains $reqYear)) {
                  Send-JsonResponse $Stream @{ error = 'Year mismatch: access denied' } 403
                  return
                }
              }
            }

            $item.studentCardPhotoUrl = Save-Photo ([string]$payload.studentCardDataUrl) ("student-card-$($item.title)")
            $item.studentName = [string]$payload.studentName
            $item.studentId = [string]$payload.studentId
            $item.studentYear = [string]$payload.studentYear
            $item.dueDate = [DateTimeOffset]::UtcNow.AddDays(3).ToString("o")
            $item.borrowed = $nextBorrowed

            $logEntry = "[{0}] Item: {1} | Student Name: {2} | Student ID: {3}`r`n" -f [DateTimeOffset]::UtcNow.ToString("yyyy-MM-dd HH:mm:ss"), $item.title, $item.studentName, $item.studentId
            [System.IO.File]::AppendAllText($borrowLogFile, $logEntry)
          } else {
            # returning the item
            if ($item.PSObject.Properties.Name -contains 'studentCardPhotoUrl') {
              Remove-Photo ([string]$item.studentCardPhotoUrl)
            }
            $item.studentCardPhotoUrl = ''
            $item.studentName = ''
            $item.studentId = ''
            $item.studentYear = ''
            $item.dueDate = ''
            $item.borrowed = $nextBorrowed
          }
          $target = $item
          break
        }
      }

      Save-Listings $listings
      Send-JsonResponse $Stream @{ listing = $target }
    }
    '/api/listings/clear' {
      if ($Request.Method -ne 'POST') {
        Send-TextResponse $Stream 405 'Method not allowed'
        break
      }

      if (-not (Test-IsAdmin $Request)) {
        Send-JsonResponse $Stream @{ error = 'Only admin can clear listings' } 403
        break
      }

      Save-Listings @()
      Send-JsonResponse $Stream @{ ok = $true }
      break
    }
    '/api/listings/delete' {
      if ($Request.Method -ne 'POST') {
        Send-TextResponse $Stream 405 'Method not allowed'
        break
      }

      if (-not (Test-IsAdmin $Request)) {
        Send-JsonResponse $Stream @{ error = 'Only admin can delete listings' } 403
        break
      }

      $payload = $Request.BodyText | ConvertFrom-Json
      $listings = Get-Listings

      $target = $listings | Where-Object { [string]$_.id -eq [string]$payload.id } | Select-Object -First 1
      if ($target) {
        Remove-Photo ([string]$target.photoUrl)
        if ($target.PSObject.Properties.Name -contains 'studentCardPhotoUrl') {
          Remove-Photo ([string]$target.studentCardPhotoUrl)
        }
      }

      $newListings = @($listings | Where-Object { [string]$_.id -ne [string]$payload.id })
      Save-Listings $newListings
      Send-JsonResponse $Stream @{ ok = $true }
      break
    }
    default {
      if ($Request.Path.StartsWith('/uploads/', [System.StringComparison]::OrdinalIgnoreCase)) {
        Send-File $Stream $Request.Path
      } else {
        Send-TextResponse $Stream 404 'Not found'
      }
    }
  }
}

$listener.Start()
Write-Host "Campus Borrow Board server running at http://localhost:$Port"
foreach ($address in Get-LanAddresses) {
  Write-Host "Other devices can use: http://${address}:$Port"
}
Write-Host "If the iPad cannot connect, allow PowerShell or port $Port through Windows Firewall."

try {
  while ($true) {
    $client = $listener.AcceptTcpClient()
    try {
      $networkStream = $client.GetStream()
      $request = Read-Request $networkStream
      if ($null -ne $request) {
        Handle-Request $request $networkStream
      }
    } catch {
      try {
        $message = [Text.Encoding]::UTF8.GetBytes($_.Exception.Message)
        $stream = $client.GetStream()
        Send-Response -Stream $stream -StatusCode 500 -StatusText 'Internal Server Error' -ContentType 'text/plain; charset=utf-8' -BodyBytes $message
      } catch {
      }
    } finally {
      $client.Close()
    }
  }
} finally {
  $listener.Stop()
  $listener.Close()
}
