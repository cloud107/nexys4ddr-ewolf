param([string]$Port = 'COM7')

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$bindings = @{
    W = 1; Up = 1; S = 2; Down = 2; A = 4; Left = 4
    D = 8; Right = 8; Space = 16; E = 32
}
$held = [System.Collections.Generic.HashSet[string]]::new()
$serial = [System.IO.Ports.SerialPort]::new($Port, 115200)
$serial.WriteTimeout = 100
$form = [System.Windows.Forms.Form]::new()
$form.Text = 'Nexys 4 DDR - Game Keyboard'
$form.ClientSize = [System.Drawing.Size]::new(430, 115)
$form.StartPosition = 'CenterScreen'
$form.KeyPreview = $true
$label = [System.Windows.Forms.Label]::new()
$label.Dock = 'Fill'
$label.TextAlign = 'MiddleCenter'
$label.Text = "Keep this window focused while playing.`r`nWASD / arrows: move and turn    Space: fire    E: open"
$form.Controls.Add($label)
$timer = [System.Windows.Forms.Timer]::new()
$timer.Interval = 10

function Send-KeyState {
    $mask = 0
    foreach ($key in $held) {
        $mask = $mask -bor $bindings[$key]
    }
    $packet = [byte[]]@(0x80 -bor $mask)
    $serial.Write($packet, 0, 1)
}

$form.Add_KeyDown({
    $name = $_.KeyCode.ToString()
    if ($bindings.ContainsKey($name)) {
        if ($held.Add($name)) { Send-KeyState }
        $_.SuppressKeyPress = $true
    }
})
$form.Add_KeyUp({
    $name = $_.KeyCode.ToString()
    if ($held.Remove($name)) { Send-KeyState }
})
$form.Add_Deactivate({
    $held.Clear()
    if ($serial.IsOpen) { Send-KeyState }
})
$timer.Add_Tick({ Send-KeyState })

try {
    $serial.Open()
    Send-KeyState
    $timer.Start()
    [void]$form.ShowDialog()
} catch {
    [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Nexys keyboard bridge')
} finally {
    $timer.Stop()
    if ($serial.IsOpen) {
        try {
            $held.Clear()
            Send-KeyState
        } finally {
            $serial.Close()
        }
    }
    $serial.Dispose()
    $timer.Dispose()
    $form.Dispose()
}
