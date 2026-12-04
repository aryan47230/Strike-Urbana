param(
    [string]$Port='',
    [int]$Seconds=60,
    [string]$Label='practice',
    [string]$Output,
    [switch]$ListPorts
)
$ErrorActionPreference='Stop'
if($ListPorts){
    [System.IO.Ports.SerialPort]::GetPortNames() | Sort-Object
    exit
}
if(!$Port){
    $available=@([System.IO.Ports.SerialPort]::GetPortNames())
    if($available.Count -ne 1){throw 'Specify -Port COMx; use -ListPorts to see available ports.'}
    $Port=$available[0]
}
if($Seconds -lt 1){throw 'Seconds must be positive.'}
if(!$Output){$Output=Join-Path $PSScriptRoot ("swing-"+(Get-Date -Format 'yyyyMMdd-HHmmss')+".csv")}
$Output=[IO.Path]::GetFullPath($Output)
$serial=[System.IO.Ports.SerialPort]::new($Port,115200,[System.IO.Ports.Parity]::None,8,[System.IO.Ports.StopBits]::One)
$serial.ReadTimeout=500
$serial.NewLine="`n"
$writer=$null
$count=0
$lastFrame=-1
$elapsedFrames=0
$lastModern=-1
$elapsedModern=0
try{
    $serial.Open()
    $writer=[IO.StreamWriter]::new($Output,$false,[Text.Encoding]::UTF8)
    $writer.WriteLine('label,pc_utc,elapsed_ms,frame,ax,ay,az,z,c,stage,phase,valid,ready,shot_ok,forward_axis,forward_negative,forward_accel,forward_velocity,power,spin,strength,z_armed,packet_errors,jx,jy,protocol')
    Write-Host "Recording $Port for $Seconds seconds. Turn SW0 ON on the FPGA."
    $clock=[Diagnostics.Stopwatch]::StartNew()
    while($clock.Elapsed.TotalSeconds -lt $Seconds){
        try{$line=$serial.ReadLine().Trim()}catch [TimeoutException]{continue}
        if($line -match '^H,[0-9A-F]{8}(,[0-9A-F]{3}){3}(,[0-9A-F]{2}){2},[01],[01],[0-9A-F]{8},[0-9A-F]{4}$'){
            $h=@($line.Split(',')[1..10] | ForEach-Object{[Convert]::ToInt64($_,16)})
            if($lastModern -ge 0){$elapsedModern+=($h[0]-$lastModern+4294967296L)%4294967296L}
            $lastModern=$h[0];$flags=$h[8]
            $safeLabel='"'+$Label.Replace('"','""')+'"'
            # Raw 10-bit counts, real joystick data; forward impulse is not in H packets.
            $row=@($safeLabel,[DateTime]::UtcNow.ToString('o'),$elapsedModern,'',
                $h[1],$h[2],$h[3],$h[7],$h[6],($flags -shr 29),(($flags -shr 26) -band 7),
                (($flags -shr 25) -band 1),(($flags -shr 24) -band 1),(($flags -shr 23) -band 1),
                (($flags -shr 20) -band 3),(($flags -shr 19) -band 1),'','',
                (($flags -shr 13) -band 63),(($flags -shr 10) -band 7),(($flags -shr 8) -band 3),
                (($flags -shr 22) -band 1),$h[9],$h[4],$h[5],'H')
            $writer.WriteLine(($row -join ','));$count++;continue
        }
        if($line -notmatch '^[0-9A-F]{4}(,[0-9A-F]{4}){15}$'){continue}
        $v=@($line.Split(',') | ForEach-Object{[Convert]::ToInt32($_,16)})
        if($lastFrame -ge 0){$elapsedFrames+=($v[0]-$lastFrame+65536)%65536}
        $lastFrame=$v[0]
        $forward=if($v[10] -ge 32768){$v[10]-65536}else{$v[10]}
        $velocity=if($v[11] -ge 32768){$v[11]-65536}else{$v[11]}
        # Quote text fields for CSV; integer fields are decimal.
        $safeLabel='"'+$Label.Replace('"','""')+'"'
        $row=@($safeLabel,[DateTime]::UtcNow.ToString('o'),
            [math]::Round($elapsedFrames*1000/60,3).ToString([Globalization.CultureInfo]::InvariantCulture),
            $v[0],$v[1],$v[2],$v[3],($v[4] -band 1),(($v[4] -shr 1) -band 1),
            $v[5],$v[6],(($v[7] -shr 2) -band 1),(($v[7] -shr 1) -band 1),($v[7] -band 1),
            $v[8],$v[9],$forward,$velocity,$v[12],$v[13],$v[14],($v[15] -band 1),($v[15] -shr 2),'','','Rev6')
        $writer.WriteLine(($row -join ','))
        $count++
    }
}finally{
    if($writer){$writer.Dispose()}
    if($serial.IsOpen){$serial.Close()}
    $serial.Dispose()
}
if($count -eq 0){throw "No telemetry rows. Check the COM port, SW0, controller connection, and Rev6/Rev7 programming."}
Write-Host "Saved $count rows to $Output"
