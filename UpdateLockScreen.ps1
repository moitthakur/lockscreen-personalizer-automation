# Changes the Windows 11 lock screen to a new landscape photo.
# Tries Unsplash, then Pixabay, then Wikimedia Commons.
# Keeps only lockscreen_a.jpg and lockscreen_b.jpg. If nothing downloads, the lock screen stays as it is.
# API keys come from the environment variables PIXABAY_API_KEY and UNSPLASH_ACCESS_KEY.

$ApiKey      = if ($env:PIXABAY_API_KEY)     { $env:PIXABAY_API_KEY }     else { "PASTE_PIXABAY_KEY_HERE" }
$UnsplashKey = if ($env:UNSPLASH_ACCESS_KEY) { $env:UNSPLASH_ACCESS_KEY } else { "PASTE_UNSPLASH_ACCESS_KEY_HERE" }

$WallpaperFolder = "C:\Wallpapers"
$ImgA      = Join-Path $WallpaperFolder "lockscreen_a.jpg"
$ImgB      = Join-Path $WallpaperFolder "lockscreen_b.jpg"
$TempImage = Join-Path $WallpaperFolder "lockscreen_temp.jpg"
$MinWidth  = 1920

# Holiday date ranges (MM-dd) and the search text for each
$Events = @(
    @{ Start = "01-01"; End = "01-03"; Query = "New Year celebration" },
    @{ Start = "01-13"; End = "01-16"; Query = "Makar Sankranti kite festival" },
    @{ Start = "03-21"; End = "03-24"; Query = "Holi festival colors" },
    @{ Start = "08-13"; End = "08-16"; Query = "Indian flag Independence Day" },
    @{ Start = "09-04"; End = "09-13"; Query = "Ganesh Chaturthi" },
    @{ Start = "10-01"; End = "10-09"; Query = "Dussehra festival" },
    @{ Start = "10-27"; End = "11-02"; Query = "Diwali diya lights" },
    @{ Start = "12-20"; End = "12-27"; Query = "Christmas" },
    @{ Start = "12-30"; End = "12-31"; Query = "New Year fireworks" }
)

# Used on normal days, and when an event search finds nothing
$LandscapeQueries = @(
    "mountain landscape", "ocean sunset", "forest lake", "desert dunes",
    "northern lights", "waterfall nature", "autumn forest", "snowy mountains",
    "tropical beach", "night city skyline", "tea plantation hills", "himalayas"
)

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$Headers = @{ "User-Agent" = "Win11LockScreenUpdater/1.0" }
$Today   = Get-Date

New-Item -ItemType Directory -Path $WallpaperFolder -Force | Out-Null

function Test-ImageSize($Path, $Min) {
    Add-Type -AssemblyName System.Drawing
    $Img = [System.Drawing.Image]::FromFile($Path)
    try { return ($Img.Width -ge $Min -and $Img.Width -gt $Img.Height) }
    finally { $Img.Dispose() }
}

# Downloads to the temp file. Deletes it again if it's too small or portrait.
function Save-Image($Url) {
    try {
        Invoke-WebRequest -Uri $Url -Headers $Headers -OutFile $TempImage -TimeoutSec 30
        if (Test-ImageSize $TempImage $MinWidth) { return $true }
        Write-Host "Image too small or portrait, skipping." -ForegroundColor Yellow
    } catch {
        Write-Host "Download failed: $($_.Exception.Message)" -ForegroundColor Yellow
    }
    Remove-Item $TempImage -Force -ErrorAction SilentlyContinue
    return $false
}

function Get-UnsplashImage($Query) {
    if ([string]::IsNullOrWhiteSpace($UnsplashKey) -or $UnsplashKey -like "PASTE*") { return $false }
    try {
        $Url   = "https://api.unsplash.com/photos/random?query=$([uri]::EscapeDataString($Query))" +
                 "&orientation=landscape&content_filter=high&count=10&client_id=$UnsplashKey"
        $Picks = Invoke-RestMethod -Uri $Url -Headers $Headers -TimeoutSec 15
        $Pick  = $Picks | Get-Random
        $Raw   = "$($Pick.urls.raw)&w=3840&q=90&fm=jpg&fit=max"
        if (Save-Image $Raw) {
            # Unsplash asks apps to report each download
            Invoke-RestMethod -Uri "$($Pick.links.download_location)?client_id=$UnsplashKey" -Headers $Headers | Out-Null
            Write-Host "Unsplash: $Query" -ForegroundColor Green
            return $true
        }
    } catch {
        Write-Host "Unsplash failed: $($_.Exception.Message)" -ForegroundColor Yellow
    }
    return $false
}

function Get-PixabayImage($Query) {
    if ([string]::IsNullOrWhiteSpace($ApiKey) -or $ApiKey -like "PASTE*") { return $false }
    $Page     = Get-Random -Minimum 1 -Maximum 6
    $Endpoint = "https://pixabay.com/api/?key=$ApiKey&q=$([uri]::EscapeDataString($Query))" +
                "&image_type=photo&orientation=horizontal&min_width=$MinWidth&safesearch=true&per_page=50&page=$Page"
    # One retry after a short wait if Pixabay returns 429 (too many requests)
    for ($Attempt = 1; $Attempt -le 2; $Attempt++) {
        try {
            $Resp = Invoke-RestMethod -Uri $Endpoint -Headers $Headers -TimeoutSec 15
            if (-not $Resp.hits -or $Resp.hits.Count -eq 0) { return $false }
            $Pick = $Resp.hits | Get-Random
            # fullHDURL needs a full account; fall back to the smaller size
            $Url  = if ($Pick.fullHDURL) { $Pick.fullHDURL } else { $Pick.largeImageURL }
            if (Save-Image $Url) { Write-Host "Pixabay: $Query" -ForegroundColor Green; return $true }
            return $false
        } catch {
            $Code = if ($_.Exception.Response) { [int]$_.Exception.Response.StatusCode } else { 0 }
            Write-Host "Pixabay failed ($Code): $($_.Exception.Message)" -ForegroundColor Yellow
            if ($Code -eq 429 -and $Attempt -eq 1) { Start-Sleep -Seconds 10; continue }
            return $false
        }
    }
    return $false
}

function Get-WikimediaImage($Query) {
    try {
        $Api = "https://commons.wikimedia.org/w/api.php?action=query&generator=search" +
               "&gsrsearch=filetype:bitmap+$([uri]::EscapeDataString($Query))&gsrnamespace=6&gsrlimit=50" +
               "&prop=imageinfo&iiprop=url|size&iiurlwidth=3840&format=json"
        $Resp = Invoke-RestMethod -Uri $Api -Headers $Headers -TimeoutSec 15
        if (-not $Resp.query) { return $false }
        # Keep only wide JPEG files
        $Pages = $Resp.query.pages.PSObject.Properties.Value |
                 Where-Object { $_.imageinfo -and $_.imageinfo[0].width -ge $MinWidth -and
                                $_.imageinfo[0].thumburl -match '\.jpe?g$' }
        if (-not $Pages) { return $false }
        $Pick = $Pages | Get-Random
        if (Save-Image $Pick.imageinfo[0].thumburl) { Write-Host "Wikimedia: $Query" -ForegroundColor Green; return $true }
    } catch {
        Write-Host "Wikimedia failed: $($_.Exception.Message)" -ForegroundColor Yellow
    }
    return $false
}

# Needed to await WinRT calls from PowerShell. Defined in the WinRT section below.
function Await($WinRtTask, $ResultType) {
    $Task = $AsTaskGeneric.MakeGenericMethod($ResultType).Invoke($null, @($WinRtTask))
    $Task.Wait(-1) | Out-Null
    $Task.Result
}

# Pick an event query if today is inside a holiday range
$Event = $Events | Where-Object {
    $S = [datetime]::ParseExact("$($Today.Year)-$($_.Start)", "yyyy-MM-dd", $null)
    $E = [datetime]::ParseExact("$($Today.Year)-$($_.End)",   "yyyy-MM-dd", $null)
    $Today.Date -ge $S -and $Today.Date -le $E
} | Select-Object -First 1
$Query = if ($Event) { $Event.Query } else { $LandscapeQueries | Get-Random }

# Try each source in order. If the first query fails, try one random landscape.
$Ok = (Get-UnsplashImage $Query) -or (Get-PixabayImage $Query) -or (Get-WikimediaImage $Query)
if (-not $Ok) {
    $Fallback = $LandscapeQueries | Get-Random
    $Ok = (Get-UnsplashImage $Fallback) -or (Get-PixabayImage $Fallback) -or (Get-WikimediaImage $Fallback)
}

if (-not $Ok) {
    Write-Host "All downloads failed. Keeping the previous lock screen image." -ForegroundColor Yellow
    exit 0
}

# Write over whichever of the two files is older. Alternating names stop Windows from caching one image.
$Target = if (-not (Test-Path $ImgA))                                              { $ImgA }
          elseif (-not (Test-Path $ImgB))                                          { $ImgB }
          elseif ((Get-Item $ImgA).LastWriteTime -lt (Get-Item $ImgB).LastWriteTime) { $ImgA }
          else                                                                      { $ImgB }
Move-Item -Path $TempImage -Destination $Target -Force

# Set the lock screen. Windows Runtime calls need these helpers in Windows PowerShell.
[Windows.Storage.StorageFile,Windows.Storage,ContentType=WindowsRuntime] | Out-Null
[Windows.System.UserProfile.LockScreen,Windows.System.UserProfile,ContentType=WindowsRuntime] | Out-Null
Add-Type -AssemblyName System.Runtime.WindowsRuntime

$AsTaskGeneric = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and
    $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
})[0]
$AsActionTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and
    $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncAction'
})[0]

$StorageFile = Await ([Windows.Storage.StorageFile]::GetFileFromPathAsync($Target)) ([Windows.Storage.StorageFile])
$AsActionTask.Invoke($null, @([Windows.System.UserProfile.LockScreen]::SetImageFileAsync($StorageFile))).Wait(-1) | Out-Null
Write-Host "Applied lock screen: $Target" -ForegroundColor Cyan
