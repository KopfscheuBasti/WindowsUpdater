<#
.SYNOPSIS
    WindowsUpdater - the "update now or later?" window. Runs as the signed-in user.

.DESCRIPTION
    Started by _WU-AppHook.ps1 (through a one-time scheduled task in the user's session).
    Reads a request file, shows a small branded window in the bottom-right corner,
    and writes the answer next to the request:

      now      user clicked "Update now" (or the countdown ran out when no more
               postponing is allowed). The app's windows are asked to close first,
               so the app can still ask "save changes?".
      later    user picked "In X h" (Hours = X)
      timeout  window closed by itself without an answer
      error    something went wrong

    The window does not take the keyboard focus, so nobody presses a button by
    accident while typing.

    Developed by KopfscheuBasti · twitch.tv/KopfscheuBasti
#>
param(
    [Parameter(Mandatory = $true)][string]$Request
)

$ErrorActionPreference = 'Stop'

function Write-WUAnswer {
    param([string]$Result, [double]$Hours = 0, [string[]]$Relaunch = @(), [bool]$Closed = $false)
    $answer = [ordered]@{
        Id       = $Script:Req.Id
        Result   = $Result
        Hours    = $Hours
        Relaunch = @($Relaunch)
        Closed   = $Closed
    }
    $dir = Split-Path -Path $Request -Parent
    $tmp = Join-Path $dir "$($Script:Req.Id).answer.tmp"
    $final = Join-Path $dir "$($Script:Req.Id).answer.json"
    ($answer | ConvertTo-Json -Compress) | Set-Content -LiteralPath $tmp -Encoding UTF8
    Move-Item -LiteralPath $tmp -Destination $final -Force
}

try {
    $Script:Req = Get-Content -LiteralPath $Request -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($Script:Req.Id -notmatch '^[0-9a-f]{32}$') { throw 'Invalid request id' }

    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

    #region Texts
    $de = @{
        Headline     = '{0} möchte aktualisiert werden'
        Body         = 'Dafür wird {0} kurz geschlossen. Bitte vorher die Arbeit speichern.'
        BodyForced   = 'Dieses Update kann nicht mehr verschoben werden. {0} wird automatisch geschlossen in:'
        Version      = 'Version {0} → {1}'
        Now          = 'Jetzt aktualisieren'
        Later        = 'In {0} Std.'
        Footer       = 'Noch {0}× verschiebbar, spätestens bis {1}.'
        FooterForced = 'Bitte jetzt die Arbeit speichern.'
        Closing      = '{0} wird geschlossen …'
        DateFormat   = 'dd.MM. HH:mm'
    }
    $en = @{
        Headline     = '{0} wants to update'
        Body         = '{0} will be closed for a moment. Please save your work first.'
        BodyForced   = 'This update cannot be postponed any longer. {0} will close automatically in:'
        Version      = 'Version {0} → {1}'
        Now          = 'Update now'
        Later        = 'In {0} h'
        Footer       = 'Can be postponed {0} more time(s), until {1} at the latest.'
        FooterForced = 'Please save your work now.'
        Closing      = 'Closing {0} …'
        DateFormat   = 'MMM d, h:mm tt'
    }
    $lang = "$($Script:Req.Language)"
    if (-not $lang) { $lang = (Get-UICulture).TwoLetterISOLanguageName }
    $T = $en
    if ($lang -eq 'de') { $T = $de }
    #endregion

    #region Branding
    $accentHex = "$($Script:Req.Accent)"
    if ($accentHex -notmatch '^#[0-9A-Fa-f]{6}$') { $accentHex = '#FE6900' }
    $accent = [System.Windows.Media.BrushConverter]::new().ConvertFromString($accentHex)
    # White or black header text, whichever reads better on the accent colour
    $r = [Convert]::ToInt32($accentHex.Substring(1, 2), 16)
    $g = [Convert]::ToInt32($accentHex.Substring(3, 2), 16)
    $b = [Convert]::ToInt32($accentHex.Substring(5, 2), 16)
    $luma = (0.299 * $r + 0.587 * $g + 0.114 * $b) / 255
    $headerText = '#FFFFFF'
    if ($luma -gt 0.62) { $headerText = '#1A1A1A' }
    #endregion

    [xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="460" SizeToContent="Height" WindowStyle="None" AllowsTransparency="True"
        Background="Transparent" ResizeMode="NoResize" Topmost="True" ShowInTaskbar="True"
        ShowActivated="False" FontFamily="Segoe UI" UseLayoutRounding="True">
  <Window.Resources>
    <Style x:Key="Btn" TargetType="Button">
      <Setter Property="Padding" Value="14,7"/>
      <Setter Property="Margin" Value="0,0,8,8"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="6" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.85"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.5"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <Border CornerRadius="10" Background="#FFFFFF" BorderBrush="#1F000000" BorderThickness="1" Margin="14">
    <Border.Effect><DropShadowEffect BlurRadius="20" ShadowDepth="3" Opacity="0.28"/></Border.Effect>
    <StackPanel>
      <Border x:Name="Header" CornerRadius="9,9,0,0" Padding="16,11">
        <DockPanel>
          <Image x:Name="Logo" Height="26" MaxWidth="110" Margin="0,0,10,0" DockPanel.Dock="Left" Visibility="Collapsed" Stretch="Uniform"/>
          <TextBlock x:Name="TitleText" FontSize="15" FontWeight="SemiBold" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
        </DockPanel>
      </Border>
      <StackPanel Margin="20,16,20,10">
        <TextBlock x:Name="Headline" FontSize="16" FontWeight="SemiBold" TextWrapping="Wrap" Foreground="#1A1A1A"/>
        <TextBlock x:Name="Body" Margin="0,6,0,0" FontSize="13" TextWrapping="Wrap" Foreground="#404040"/>
        <TextBlock x:Name="Countdown" Margin="0,8,0,0" FontSize="28" FontWeight="Bold" Visibility="Collapsed"/>
        <TextBlock x:Name="Version" Margin="0,8,0,0" FontSize="12" Foreground="#6B6B6B"/>
        <WrapPanel x:Name="Buttons" Margin="0,16,0,0"/>
        <TextBlock x:Name="Footer" Margin="0,4,0,6" FontSize="11.5" Foreground="#6B6B6B" TextWrapping="Wrap"/>
      </StackPanel>
    </StackPanel>
  </Border>
</Window>
"@
    $window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
    $ui = @{}
    foreach ($n in 'Header', 'Logo', 'TitleText', 'Headline', 'Body', 'Countdown', 'Version', 'Buttons', 'Footer') { $ui[$n] = $window.FindName($n) }

    $app = "$($Script:Req.AppName)"
    $forced = [bool]$Script:Req.Forced
    $title = "$($Script:Req.Title)"
    if (-not $title) { $title = 'Updater' }

    $window.Title = $title
    $ui.Header.Background = $accent
    $ui.TitleText.Text = $title
    $ui.TitleText.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString($headerText)
    $ui.Countdown.Foreground = $accent
    $ui.Headline.Text = $T.Headline -f $app
    $ui.Version.Text = $T.Version -f $Script:Req.FromVersion, $Script:Req.ToVersion

    $logoPath = "$($Script:Req.LogoPath)"
    if ($logoPath -and (Test-Path -LiteralPath $logoPath)) {
        try {
            $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
            $bmp.BeginInit()
            $bmp.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
            $bmp.UriSource = New-Object System.Uri($logoPath)
            $bmp.EndInit()
            $ui.Logo.Source = $bmp
            $ui.Logo.Visibility = 'Visible'
        }
        catch { }
    }

    $Script:Result = $null
    $Script:Hours = 0
    $style = $window.FindResource('Btn')
    $white = [System.Windows.Media.Brushes]::White

    function New-WUButton {
        param([string]$Text, [bool]$Primary, [scriptblock]$OnClick, $Tag = $null)
        $btn = New-Object System.Windows.Controls.Button
        $btn.Style = $style
        $btn.Content = $Text
        $btn.Tag = $Tag
        if ($Primary) {
            $btn.Background = $accent; $btn.BorderBrush = $accent
            $btn.Foreground = $ui.TitleText.Foreground
            $btn.FontWeight = 'SemiBold'
        }
        else {
            $btn.Background = $white
            $btn.BorderBrush = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#C8C8C8')
            $btn.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#1A1A1A')
        }
        $btn.Add_Click($OnClick)
        [void]$ui.Buttons.Children.Add($btn)
    }

    New-WUButton -Text $T.Now -Primary $true -OnClick { $Script:Result = 'now'; $window.Close() }

    if ($forced) {
        $ui.Body.Text = $T.BodyForced -f $app
        $ui.Countdown.Visibility = 'Visible'
        $ui.Footer.Text = $T.FooterForced
    }
    else {
        $ui.Body.Text = $T.Body -f $app
        foreach ($h in @($Script:Req.DeferHours)) {
            $hours = [double]$h
            # The hours travel on the button itself ($this = the clicked button)
            New-WUButton -Text ($T.Later -f $hours) -Primary $false -Tag $hours -OnClick { $Script:Result = 'later'; $Script:Hours = [double]$this.Tag; $window.Close() }
        }
        $deadline = $null
        try { $deadline = [DateTime]::Parse("$($Script:Req.Deadline)", [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind).ToLocalTime() } catch { }
        if ($deadline) { $ui.Footer.Text = $T.Footer -f $Script:Req.DeferralsLeft, $deadline.ToString($T.DateFormat) }
    }

    # Bottom-right corner, above the taskbar; drag by the header
    $window.Add_Loaded({
            $area = [System.Windows.SystemParameters]::WorkArea
            $window.Left = $area.Right - $window.ActualWidth
            $window.Top = $area.Bottom - $window.ActualHeight
        })
    $ui.Header.Add_MouseLeftButtonDown({ try { $window.DragMove() } catch { } })

    # Timer: countdown (forced) or auto-close without answer (normal)
    $started = Get-Date
    $limit = [double]$Script:Req.TimeoutMinutes * 60
    if ($forced) { $limit = [double]$Script:Req.CountdownMinutes * 60 }
    if ($limit -le 0) { $limit = 600 }
    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromSeconds(1)
    $tick = {
        $left = [math]::Max(0, [math]::Ceiling($limit - ((Get-Date) - $started).TotalSeconds))
        if ($forced) { $ui.Countdown.Text = '{0:00}:{1:00}' -f [math]::Floor($left / 60), ($left % 60) }
        if ($left -le 0) {
            $timer.Stop()
            if ($forced) { $Script:Result = 'now' } else { $Script:Result = 'timeout' }
            $window.Close()
        }
    }
    $timer.Add_Tick($tick)
    & $tick
    $timer.Start()

    # Alt+F4: in forced mode not allowed, otherwise counts as "no answer"
    $window.Add_Closing({
            param($s, $e)
            if (-not $Script:Result) {
                if ($forced) { $e.Cancel = $true } else { $Script:Result = 'timeout' }
            }
        })

    [void]$window.ShowDialog()
    $timer.Stop()

    if ($Script:Result -eq 'now') {
        # Ask the app's windows to close (the app may still ask to save), remember what to restart
        $relaunch = @()
        $grace = [int]$Script:Req.CloseGraceSeconds
        if ($grace -le 0) { $grace = 60 }
        $ids = @($Script:Req.ProcessIds | ForEach-Object { [int]$_ })
        foreach ($id in $ids) {
            $p = Get-Process -Id $id -ErrorAction SilentlyContinue
            if (-not $p) { continue }
            try {
                if ($p.MainWindowHandle -ne [IntPtr]::Zero) {
                    if ($p.Path -and $relaunch -notcontains $p.Path) { $relaunch += $p.Path }
                    [void]$p.CloseMainWindow()
                }
            }
            catch { }
        }
        $until = (Get-Date).AddSeconds($grace)
        do {
            Start-Sleep -Milliseconds 500
            $alive = @($ids | Where-Object { Get-Process -Id $_ -ErrorAction SilentlyContinue })
        } while ($alive.Count -gt 0 -and (Get-Date) -lt $until)
        Write-WUAnswer -Result 'now' -Relaunch $relaunch -Closed ($alive.Count -eq 0)
    }
    elseif ($Script:Result -eq 'later') {
        Write-WUAnswer -Result 'later' -Hours $Script:Hours
    }
    else {
        Write-WUAnswer -Result 'timeout'
    }
}
catch {
    try { if ($Script:Req.Id) { Write-WUAnswer -Result 'error' } } catch { }
}
