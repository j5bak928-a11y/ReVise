# The window of add-mod.ps1: drop mods, look at what will be added, add it.
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$script:ui = $null
$script:open = $null
$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Add mod to ReVISE" Width="600" Height="560" WindowStartupLocation="CenterScreen" WindowStyle="None" ResizeMode="CanMinimize"
        AllowsTransparency="True" Background="Transparent" AllowDrop="True" FontFamily="Segoe UI" FontSize="14" Foreground="#F3F0F7" UseLayoutRounding="True">
  <Window.Resources>
    <LinearGradientBrush x:Key="Accent" StartPoint="0,0" EndPoint="1,0"><GradientStop Color="#FF6BA8" Offset="0"/><GradientStop Color="#FFA25F" Offset="1"/></LinearGradientBrush>
    <Style TargetType="Button">
      <Setter Property="Foreground" Value="#F3F0F7"/><Setter Property="Background" Value="#2E2A3A"/><Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Padding" Value="20,10"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="B" Background="{TemplateBinding Background}" CornerRadius="8" Padding="{TemplateBinding Padding}" BorderThickness="2" BorderBrush="Transparent">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Opacity" Value="0.85"/></Trigger>
          <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="#F3F0F7"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.4"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
  </Window.Resources>
  <Border Background="#16131E" CornerRadius="14" BorderBrush="#383346" BorderThickness="1">
    <Grid Margin="28,20,28,24">
      <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
      <Grid x:Name="Top" Background="Transparent">
        <StackPanel HorizontalAlignment="Left">
          <TextBlock FontSize="24" FontWeight="Bold"><Run Text="Add mods to "/><Run Text="ReVISE" Foreground="{StaticResource Accent}"/></TextBlock>
          <TextBlock x:Name="Where" Foreground="#A9A3B5" FontSize="12" Margin="0,4,0,0" MaxWidth="470" TextTrimming="CharacterEllipsis"/>
        </StackPanel>
        <Button x:Name="Shut" Content="&#x2715;" ToolTip="Close" HorizontalAlignment="Right" VerticalAlignment="Top" Padding="10,5" Background="Transparent"/>
      </Grid>
      <Grid x:Name="DropPage" Grid.Row="1" Margin="0,20,0,20">
        <Rectangle x:Name="Edge" RadiusX="12" RadiusY="12" Fill="#1F1B2A" Stroke="#6A6280" StrokeThickness="2" StrokeDashArray="5 4"/>
        <StackPanel VerticalAlignment="Center" HorizontalAlignment="Center">
          <Path Data="M 24,0 L 24,34 M 10,21 L 24,35 L 38,21 M 0,34 L 0,48 L 48,48 L 48,34" Stroke="{StaticResource Accent}" StrokeThickness="4" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" HorizontalAlignment="Center" Margin="0,0,0,20"/>
          <TextBlock Text="Drop your mods here" FontSize="20" FontWeight="SemiBold" HorizontalAlignment="Center"/>
          <TextBlock Text="ZIP, .7z, folder, .asi, .dll or .luau" Foreground="#A9A3B5" HorizontalAlignment="Center" Margin="0,6,0,0"/>
        </StackPanel>
      </Grid>
      <DockPanel x:Name="ListPage" Grid.Row="1" Margin="0,20,0,20" Visibility="Collapsed">
        <TextBlock x:Name="Head" DockPanel.Dock="Top" FontSize="17" FontWeight="SemiBold" Margin="0,0,0,10" TextWrapping="Wrap"/>
        <TextBlock x:Name="Foot" DockPanel.Dock="Bottom" Foreground="#A9A3B5" FontSize="12" TextWrapping="Wrap" Margin="0,10,0,0"/>
        <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel x:Name="Rows"/></ScrollViewer>
      </DockPanel>
      <Grid Grid.Row="2">
        <Button x:Name="Back" Content="Cancel" HorizontalAlignment="Left" Visibility="Collapsed"/>
        <Button x:Name="Go" Content="Choose files" HorizontalAlignment="Right" Background="{StaticResource Accent}" Foreground="#1B1020"/>
      </Grid>
    </Grid>
  </Border>
</Window>
'@

# Lets the window draw while files are copied.
function Update-Window {
    if ($script:ui) { $script:ui.Window.Dispatcher.Invoke([Action] {}, [Windows.Threading.DispatcherPriority]::Background) }
}

function New-Text([string]$text, [string]$color, [int]$size, [string]$weight = 'Normal') {
    return New-Object Windows.Controls.TextBlock -Property @{ Text = $text; Foreground = $color; FontSize = $size; FontWeight = $weight; TextWrapping = 'Wrap' }
}

function Add-Row([string]$name, [string]$kind, [string]$bar) {
    $texts = New-Object Windows.Controls.StackPanel
    if ($name) { [void]$texts.Children.Add((New-Text $name '#F3F0F7' 14 'SemiBold')) }
    if ($kind) { [void]$texts.Children.Add((New-Text $kind '#A9A3B5' 12)) }
    $row = New-Object Windows.Controls.Border -Property @{ Background = '#1F1B2A'; BorderBrush = $bar; BorderThickness = '3,0,0,0'; CornerRadius = '6'; Padding = '14,9'; Margin = '0,0,0,8'; Child = $texts }
    [void]$script:ui.Rows.Children.Add($row)
}

function Show-Page([string]$page) {
    $u = $script:ui
    $u.Page = $page
    $u.DropPage.Visibility = if ($page -eq 'drop') { 'Visible' } else { 'Collapsed' }
    $u.ListPage.Visibility = if ($page -eq 'drop') { 'Collapsed' } else { 'Visible' }
    $u.Back.Visibility = if ($page -in 'review', 'busy') { 'Visible' } else { 'Collapsed' }
    $u.Go.IsEnabled = $u.Back.IsEnabled = $u.Shut.IsEnabled = $page -ne 'busy'
    $u.Go.Content = switch ($page) { 'drop' { 'Choose files' } 'done' { 'Add more' } default { if ($u.Retry) { 'Try again' } else { 'Add' } } }
}

function Show-Failure([string]$text) {
    Close-Plan $script:open; $script:open = $null
    $script:ui.Rows.Children.Clear(); $script:ui.Head.Text = 'That did not work'; $script:ui.Foot.Text = ''
    Add-Row '' $text '#FF6B6B'
    Show-Page 'done'
}

function Show-Plan([string[]]$paths) {
    $u = $script:ui
    Close-Plan $script:open; $script:open = $null
    $u.Retry = $false; $u.Rows.Children.Clear(); $u.Foot.Text = ''; $u.Head.Text = 'Looking at your mods...'
    Show-Page 'busy'; Update-Window
    try { $script:open = Open-Plan $paths $u.Root } catch { Show-Failure $_.Exception.Message; return }
    $work = $script:open.Work
    foreach ($mod in $work.Mods) { $m = [regex]::Match($mod, '^(.*?)  \((.*)\)$'); Add-Row $m.Groups[1].Value $m.Groups[2].Value '#FF6BA8' }
    if ($work.Outfitters -and $work.Outfitters.Loose.Count) {
        $names = ($work.Outfitters.Loose | ForEach-Object { Split-Path $_ -Leaf }) -join ', '
        Add-Row 'Old loose Outfitters files found' "In user-plugins / early: $names. ReVISE will offer to move them to a backup folder before installing." '#FFC45F'
    }
    foreach ($note in $work.Notes | Select-Object -Unique) { Add-Row 'Not added' $note '#FFC45F' }
    if (-not $work.Mods.Count) { $u.Head.Text = 'Nothing to add'; Show-Page 'done'; return }
    $u.Head.Text = if ($work.Mods.Count -eq 1) { 'Add this mod?' } else { "Add these $($work.Mods.Count) mods?" }
    $u.Foot.Text = if ($work.Outfitters) {
        "This will start Leonida Outfitters' own Install.bat after asking you. For all other mods, ReVISE starts nothing."
    } else {
        'Mods can do anything on your PC that you can do. Only add mods from people you trust.'
    }
    Show-Page 'review'
}

function Start-Adding {
    $u = $script:ui
    if (@(Get-RunningFolder) -contains $u.Root) {
        $u.Head.Text = 'WingVIn is open'; $u.Foot.Text = 'Save your game, close WingVIn, then press Try again.'
        $u.Retry = $true; Show-Page 'review'; return
    }
    $work = $script:open.Work
    $cleanLoose = $false
    if ($work.Outfitters) {
        if ($work.Outfitters.Loose.Count) {
            $names = ($work.Outfitters.Loose | ForEach-Object { Split-Path $_ -Leaf }) -join ', '
            $cleanAsk = "Old loose Leonida Outfitters files were found in user-plugins / early:`n$names`n`nHaving two copies can clash. Move those old files into a backup folder before running Install.bat?"
            $cleanLoose = (Show-Text $cleanAsk 'YesNo' 'Question') -eq 'Yes'
        }
        $viceHook = Join-Path $script:open.Mods 'vise\windows\ViceHook.dll'
        Set-ClipboardText $viceHook
        $ask = "Leonida Outfitters builds its clothes from your own game files, so ReVISE will start the mod's own Install.bat.`n(Only for Leonida Outfitters; ReVISE never starts installers from other mods.)`n`nWhen the installer asks where to install:`n1. Choose `"Somewhere else, or another program`"`n2. Press Ctrl+V, then Enter`n`nThis path is now on your clipboard:`n$viceHook`n`nStart Leonida Outfitters' installer now?"
        if ((Show-Text $ask 'YesNo' 'Question') -ne 'Yes') { return }
    }
    $u.Head.Text = if ($work.Outfitters) { 'Running Leonida Outfitters installer...' } else { 'Adding...' }
    $u.Foot.Text = ''; Show-Page 'busy'; Update-Window
    $more = ''; $owsResult = $null
    try {
        if ($work.Files.Count -or $work.Enable.Count) { $more = Copy-Work $work $script:open.Mods }
        if ($work.Outfitters) { $owsResult = Install-Outfitters $work.Outfitters $script:open.Mods $cleanLoose }
    } catch { Show-Failure $_.Exception.Message; return }
    Close-Plan $script:open; $script:open = $null
    $foot = New-Object System.Collections.Generic.List[string]
    if ($more) { $foot.Add($more) }
    if ($owsResult) {
        if ($owsResult.CleanedTo) { $foot.Add("Old loose Outfitters files backed up to: $($owsResult.CleanedTo)") }
        if ($owsResult.Missing.Count) {
            $u.Head.Text = 'Leonida Outfitters is not complete'
            Add-Row 'Missing files' ("Not found after Install.bat: $($owsResult.Missing -join ', ').") '#FFC45F'
        } else {
            $u.Head.Text = 'Added. Start WingVIn to play.'
            Add-Row 'Leonida Outfitters' 'WardrobeStudio.asi, WardrobeStudioArchives.dll and rpf are in place.' '#6BFF9E'
        }
        if ($owsResult.NativeQuit) {
            Add-Row 'Clash with Native Quit' 'Native Quit is on and clashes with Leonida Outfitters (A on Wardrobe Studio opens Native Quit). Turn Native Quit off.' '#FFC45F'
        }
        if ($owsResult.KeptDir) { $foot.Add("Installer folder kept for uninstalling later: $($owsResult.KeptDir)") }
    } else {
        $u.Head.Text = 'Added. Start WingVIn to play.'
    }
    $u.Foot.Text = ($foot -join "`n")
    Show-Page 'done'
}

function New-Window([string]$root) {
    $window = [Windows.Markup.XamlReader]::Parse($xaml)
    $script:ui = @{ Window = $window; Root = $root; Page = 'drop'; Retry = $false }
    foreach ($name in 'Top', 'Where', 'Shut', 'DropPage', 'Edge', 'ListPage', 'Head', 'Foot', 'Rows', 'Back', 'Go') { $script:ui[$name] = $window.FindName($name) }
    $script:ui.Where.Text = $root; $script:ui.Where.ToolTip = $root
    $script:ui.Top.Add_MouseLeftButtonDown({ $script:ui.Window.DragMove() })
    $script:ui.Shut.Add_Click({ $script:ui.Window.Close() })
    $window.Add_Closing({ if ($script:ui.Page -eq 'busy') { $_.Cancel = $true } })
    $window.Add_KeyDown({ if ($_.Key -eq 'Escape') { $script:ui.Window.Close() } })
    $window.Add_DragOver({
        $can = $script:ui.Page -ne 'busy' -and $_.Data.GetDataPresent('FileDrop')
        $_.Effects = if ($can) { 'Copy' } else { 'None' }; $_.Handled = $true
        if ($can) { $script:ui.Edge.Stroke = '#FF6BA8' }
    })
    $window.Add_DragLeave({ $script:ui.Edge.Stroke = '#6A6280' })
    $window.Add_Drop({
        $script:ui.Edge.Stroke = '#6A6280'
        # Explorer waits for the end of the drop, so the work starts after it.
        if ($script:ui.Page -ne 'busy' -and $_.Data.GetDataPresent('FileDrop')) { $script:ui.Items = [string[]]$_.Data.GetData('FileDrop'); [void]$script:ui.Window.Dispatcher.BeginInvoke([Action] { Show-Plan $script:ui.Items }) }
    })
    $script:ui.Back.Add_Click({ Close-Plan $script:open; $script:open = $null; Show-Page 'drop' })
    $script:ui.Go.Add_Click({
        if ($script:ui.Page -eq 'review') { Start-Adding }
        elseif ($script:ui.Page -eq 'done') { Show-Page 'drop' }
        elseif ($script:ui.Page -eq 'drop') {
            $dialog = New-Object Microsoft.Win32.OpenFileDialog -Property @{ Multiselect = $true; Filter = 'Mods|*.zip;*.7z;*.asi;*.dll;*.luau|All files|*.*' }
            if ($dialog.ShowDialog($script:ui.Window)) { Show-Plan $dialog.FileNames }
        }
    })
    return $window
}

function Show-Window([string]$root, [string[]]$paths) {
    $window = New-Window $root
    if ($paths) { $script:ui.Items = $paths; $window.Add_ContentRendered({ if ($script:ui.Items) { Show-Plan $script:ui.Items } }) }
    try { [void]$window.ShowDialog() } finally { Close-Plan $script:open; $script:open = $null; $script:ui = $null }
}
