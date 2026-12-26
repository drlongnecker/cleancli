function Get-CleanCliDiskUsage {
    [CmdletBinding()]
    param(
        [Parameter(Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName, ValueFromRemainingArguments)]
        [Alias('FullName')]
        [ValidateNotNullOrEmpty()]
        [string[]]$Path = @('.'),
        [Alias('s', 'sh', 'hs')]
        [switch]$Summarize,
        [Alias('d')]
        [ValidateRange(0, 100)]
        [int]$Depth = 1,
        [ValidateRange(1, [int]::MaxValue)]
        [int]$First,
        [switch]$OnDisk,
        # Accepted so `du -h` works; the table is always human-readable.
        [Alias('h')]
        [switch]$HumanReadable
    )

    begin {
        $roots = [System.Collections.Generic.List[object]]::new()
    }

    process {
        foreach ($entry in $Path) {
            try {
                $items = if (Test-Path -LiteralPath $entry) {
                    Get-Item -LiteralPath $entry -Force -ErrorAction Stop
                }
                else {
                    Get-Item -Path $entry -ErrorAction Stop
                }
            }
            catch {
                Write-Error -ErrorRecord $_
                continue
            }
            if (-not $items) {
                Write-Error "No files or folders match '$entry'."
                continue
            }
            foreach ($item in $items) {
                if ($item -is [System.IO.FileSystemInfo]) {
                    $roots.Add($item)
                }
                else {
                    Write-Error "'$entry' is not a file system path."
                }
            }
        }
    }

    end {
        $maxDepth = if ($Summarize) { 0 } else { $Depth }
        $measure = if ($OnDisk) { 'OnDisk' } else { 'Size' }
        # File ids seen per volume, shared across paths, so a hard-linked file takes space once.
        $seen = @{}
        $clock = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            $scans = @(foreach ($root in $roots) { , (Measure-CleanCliDiskUsage -Item $root -Depth $maxDepth -Clock $clock -OnDisk:$OnDisk -Seen $seen) })
        }
        finally {
            Write-Progress -Activity 'Measuring disk usage' -Completed
        }

        if ($maxDepth -eq 0) {
            # Only roots are shown, so compare them with each other: `du -sh *`.
            $rows = @($scans | ForEach-Object { $_[0] } | Sort-Object -Property $measure -Descending -Stable)
            $total = ($rows | Measure-Object -Property $measure -Sum).Sum
            if ($First) { $rows = @($rows | Select-Object -First $First) }
            $rows | ConvertTo-CleanCliDiskUsageItem -Total $total -Measure $measure
            return
        }

        foreach ($scan in $scans) {
            $rows = @($scan | Select-Object -Skip 1 | Sort-Object -Property $measure -Descending -Stable)
            if ($First) { $rows = @($rows | Select-Object -First $First) }
            $top = @($scan[0])
            $drive = Get-CleanCliDriveSpace -Item $scan[0].Item
            if ($drive) {
                # On a drive root 100% is the capacity, so free space, items, and any difference add up to it.
                $difference = $drive.Total - $drive.Free - $scan[0].$measure
                $scan[0].$measure = $drive.Total
                $top += [pscustomobject]@{ Label = '(free space)'; $measure = $drive.Free; Color = 92 }
                if ([math]::Abs($difference) -ge $drive.Total * 0.0005) {
                    $label = if ($difference -gt 0) { '(used, not counted)' } else { '(counted beyond used space)' }
                    $rows += [pscustomobject]@{ Label = $label; $measure = $difference; Color = 90 }
                }
            }
            $top + $rows | ConvertTo-CleanCliDiskUsageItem -Total $scan[0].$measure -Measure $measure
        }
    }
}

function Get-CleanCliDriveSpace {
    param([System.IO.FileSystemInfo]$Item)

    if ($Item.FullName -notmatch '^[A-Za-z]:\\$') { return }
    $drive = [System.IO.DriveInfo]::new($Item.FullName)
    [pscustomobject]@{ Total = $drive.TotalSize; Free = $drive.TotalFreeSpace }
}

# Compiled on first use, and only for scans that outlast the PowerShell loop: compiling costs more than a small scan.
function Initialize-CleanCliDiskScanner {
    if ('CleanCliDiskScanner' -as [type]) { return }

    Add-Type -TypeDefinition @'
using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using System.IO.Enumeration;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Win32.SafeHandles;

public sealed class CleanCliDiskScanner
{
    private readonly string[] roots;
    private readonly ConcurrentDictionary<long, byte> seen;
    public readonly long[] Sizes;
    public readonly long[] Counts;
    public readonly long[] Allocated;
    public long Files;
    public readonly long[] Unreadable;
    public volatile bool Stop;

    // Pass a dictionary to also measure allocated space, or null to only add up file lengths.
    public CleanCliDiskScanner(string[] roots, ConcurrentDictionary<long, byte> seen)
    {
        this.roots = roots;
        this.seen = seen;
        Allocated = new long[roots.Length];
        Sizes = new long[roots.Length];
        Counts = new long[roots.Length];
        Unreadable = new long[roots.Length];
    }

    public Task Start() { return Task.Run((Action)Scan); }

    private void Scan()
    {
        var level = new List<(string Path, int Root)>();
        for (int i = 0; i < roots.Length; i++) level.Add((roots[i], i));
        var parallel = new ParallelOptions { MaxDegreeOfParallelism = Math.Min(8, Environment.ProcessorCount) };

        while (level.Count > 0 && !Stop)
        {
            var next = new ConcurrentBag<(string Path, int Root)>();
            Parallel.ForEach(level, parallel, dir =>
            {
                if (Stop) return;
                long size = 0, count = 0, allocated = 0;
                try
                {
                    // AttributesToSkip = 0 keeps hidden and system files in the total.
                    IEnumerable<(string Dir, long Length, long OnDisk, bool Reparse)> entries = seen != null
                        ? ListAllocated(dir.Path)
                        : new FileSystemEnumerable<(string Dir, long Length, long OnDisk, bool Reparse)>(
                        dir.Path,
                        (ref FileSystemEntry e) => e.IsDirectory
                            ? (e.ToFullPath(), 0L, 0L, (e.Attributes & FileAttributes.ReparsePoint) != 0)
                            : (null, e.Length, 0L, false),
                        new EnumerationOptions { AttributesToSkip = 0, IgnoreInaccessible = false });
                    foreach (var entry in entries)
                    {
                        if (entry.Dir == null) { size += entry.Length; allocated += entry.OnDisk; count++; }
                        else if (!entry.Reparse || new DirectoryInfo(entry.Dir).LinkTarget == null) next.Add((entry.Dir, dir.Root));
                    }
                }
                catch (Exception e) when (e is IOException || e is UnauthorizedAccessException)
                {
                    Interlocked.Increment(ref Unreadable[dir.Root]);
                }
                Interlocked.Add(ref Sizes[dir.Root], size);
                Interlocked.Add(ref Counts[dir.Root], count);
                Interlocked.Add(ref Allocated[dir.Root], allocated);
                Interlocked.Add(ref Files, count);
            });
            level = new List<(string Path, int Root)>(next);
        }
    }

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern SafeFileHandle CreateFileW(string path, uint access, uint share, IntPtr security, uint disposition, uint flags, IntPtr template);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetFileInformationByHandleEx(SafeFileHandle handle, int infoClass, IntPtr buffer, int size);

    private static SafeFileHandle Open(string path, uint access, uint flags)
    {
        // The \\?\ prefix allows paths over 260 characters.
        if (!path.StartsWith(@"\\?\")) path = path.StartsWith(@"\\") ? @"\\?\UNC\" + path.Substring(2) : @"\\?\" + path;
        // Share everything, open existing, FILE_FLAG_BACKUP_SEMANTICS so folders open too.
        var handle = CreateFileW(path, access, 7, IntPtr.Zero, 3, 0x02000000 | flags, IntPtr.Zero);
        if (handle.IsInvalid) throw new IOException("Cannot open " + path + ", error " + Marshal.GetLastWin32Error());
        return handle;
    }

    // Only the first link to a file counts. File systems without ids report 0.
    private static long CountOnce(long allocated, long id, ConcurrentDictionary<long, byte> seen)
    {
        return id == 0 || seen.TryAdd(id, 0) ? allocated : 0;
    }

    public static long GetAllocated(string path, ConcurrentDictionary<long, byte> seen)
    {
        var buffer = Marshal.AllocHGlobal(64);
        try
        {
            // FILE_READ_ATTRIBUTES on the link itself, so cloud-only files are not downloaded.
            using (var handle = Open(path, 0x80, 0x00200000))
            {
                // 1 = FileStandardInfo, 18 = FileIdInfo, whose id follows an 8-byte volume serial.
                if (!GetFileInformationByHandleEx(handle, 1, buffer, 24)) throw new IOException("Cannot read size of " + path);
                long allocated = Marshal.ReadInt64(buffer);
                long id = GetFileInformationByHandleEx(handle, 18, buffer, 24) ? Marshal.ReadInt64(buffer, 8) : 0;
                return CountOnce(allocated, id, seen);
            }
        }
        finally { Marshal.FreeHGlobal(buffer); }
    }

    private List<(string Dir, long Length, long OnDisk, bool Reparse)> ListAllocated(string dir)
    {
        const int bufferSize = 65536;
        var result = new List<(string Dir, long Length, long OnDisk, bool Reparse)>();
        var buffer = Marshal.AllocHGlobal(bufferSize);
        try
        {
            using (var handle = Open(dir, 1, 0))
            {
                while (true)
                {
                    // 10 = FileIdBothDirectoryInfo; the offsets below are FILE_ID_BOTH_DIR_INFO.
                    if (!GetFileInformationByHandleEx(handle, 10, buffer, bufferSize))
                    {
                        int error = Marshal.GetLastWin32Error();
                        if (error == 18 || error == 2) return result; // No more files, or an empty drive.
                        throw new IOException("Cannot list " + dir + ", error " + error);
                    }
                    var entry = buffer;
                    while (true)
                    {
                        var attributes = (FileAttributes)Marshal.ReadInt32(entry, 56);
                        if ((attributes & FileAttributes.Directory) == 0)
                        {
                            result.Add((null, Marshal.ReadInt64(entry, 40), CountOnce(Marshal.ReadInt64(entry, 48), Marshal.ReadInt64(entry, 96), seen), false));
                        }
                        else
                        {
                            string name = Marshal.PtrToStringUni(entry + 104, Marshal.ReadInt32(entry, 60) / 2);
                            if (name != "." && name != "..") result.Add((Path.Join(dir, name), 0, 0, (attributes & FileAttributes.ReparsePoint) != 0));
                        }
                        int offset = Marshal.ReadInt32(entry);
                        if (offset == 0) break;
                        entry += offset;
                    }
                }
            }
        }
        finally { Marshal.FreeHGlobal(buffer); }
    }
}
'@
}

# Returns the root row first, then one row per item down to Depth. Deeper content only adds to its parent.
# Size is file length. OnDisk is allocated space, counting each hard-linked file once.
function Measure-CleanCliDiskUsage {
    param(
        [Parameter(Mandatory)]
        [System.IO.FileSystemInfo]$Item,
        [int]$Depth,
        # Shared across roots so `du -sh *` spends the PowerShell budget once, not once per item.
        [System.Diagnostics.Stopwatch]$Clock = [System.Diagnostics.Stopwatch]::StartNew(),
        [int]$HandoffMilliseconds = 300,
        [switch]$OnDisk,
        [hashtable]$Seen = @{}
    )

    $volume = [System.IO.Path]::GetPathRoot($Item.FullName)
    if ($OnDisk) {
        Initialize-CleanCliDiskScanner
        $HandoffMilliseconds = 0
        if (-not $Seen[$volume]) { $Seen[$volume] = [System.Collections.Concurrent.ConcurrentDictionary[long, byte]]::new() }
    }
    $getOnDisk = {
        param($File)
        # Files such as pagefile.sys refuse to open; their length is the best available answer.
        try { [CleanCliDiskScanner]::GetAllocated($File.FullName, $Seen[$volume]) } catch { [int64]$File.Length }
    }

    if (-not $PSBoundParameters.ContainsKey('HandoffMilliseconds') -and ('CleanCliDiskScanner' -as [type])) { $HandoffMilliseconds = 0 }
    $activity = 'Measuring disk usage'
    $nextProgress = 300
    $rows = [System.Collections.Generic.List[object]]::new()
    $isFile = $Item -is [System.IO.FileInfo]
    $rows.Add([pscustomobject]@{
        Item = $Item
        Parent = $null
        Level = 0
        Size = if ($isFile) { [int64]$Item.Length } else { [int64]0 }
        Files = if ($isFile) { [int64]1 } else { [int64]0 }
        OnDisk = if ($isFile -and $OnDisk) { & $getOnDisk $Item } else { [int64]0 }
        Unreadable = [int64]0
    })
    $pending = [System.Collections.Generic.Stack[object]]::new()
    if (-not $isFile) { $pending.Push([System.ValueTuple]::Create([object]$Item, [object]$rows[0])) }
    $deepPaths = [System.Collections.Generic.List[string]]::new()
    $deepRows = [System.Collections.Generic.List[object]]::new()

    while ($pending.Count -gt 0) {
        $next = $pending.Pop()
        $row = $next.Item2
        $showChildren = $row.Level -lt $Depth
        $elapsed = $Clock.ElapsedMilliseconds
        if (-not $showChildren -and $elapsed -ge $HandoffMilliseconds) {
            $deepPaths.Add($next.Item1.FullName)
            $deepRows.Add($row)
            continue
        }
        if ($elapsed -ge $nextProgress) {
            Write-Progress -Activity $activity -Status $next.Item1.FullName
            $nextProgress = $elapsed + 200
        }

        try {
            $children = $next.Item1.GetFileSystemInfos()
        }
        catch {
            $row.Unreadable++
            continue
        }

        $size = [int64]0
        $files = [int64]0
        foreach ($child in $children) {
            $isFile = $child -is [System.IO.FileInfo]
            $childRow = $row
            if ($showChildren) {
                $childRow = [pscustomobject]@{
                    Item = $child
                    Parent = $row
                    Level = $row.Level + 1
                    Size = if ($isFile) { [int64]$child.Length } else { [int64]0 }
                    Files = if ($isFile) { [int64]1 } else { [int64]0 }
                    OnDisk = if ($isFile -and $OnDisk) { & $getOnDisk $child } else { [int64]0 }
                    Unreadable = [int64]0
                }
                $rows.Add($childRow)
            }
            elseif ($isFile) {
                $size += $child.Length
                $files++
            }

            # Links can loop or leave the tree. OneDrive folders are reparse points without a LinkTarget.
            if (-not $isFile -and -not (($child.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -and $child.LinkTarget)) {
                $pending.Push([System.ValueTuple]::Create([object]$child, [object]$childRow))
            }
        }
        $row.Size += $size
        $row.Files += $files
    }

    if ($deepPaths.Count -gt 0) {
        Write-Progress -Activity $activity -Status $Item.FullName
        Initialize-CleanCliDiskScanner
        $scanner = [CleanCliDiskScanner]::new($deepPaths.ToArray(), $Seen[$volume])
        $task = $scanner.Start()
        try {
            while (-not $task.Wait(200)) {
                Write-Progress -Activity $activity -Status ('{0:N0} files  {1}' -f $scanner.Files, $Item.FullName)
            }
        }
        finally {
            # Ctrl+C lands here; stop the background threads too.
            $scanner.Stop = $true
        }
        for ($index = 0; $index -lt $deepRows.Count; $index++) {
            $deepRows[$index].Size += $scanner.Sizes[$index]
            $deepRows[$index].Files += $scanner.Counts[$index]
            $deepRows[$index].OnDisk += $scanner.Allocated[$index]
            $deepRows[$index].Unreadable += $scanner.Unreadable[$index]
        }
    }

    # A parent row is always added before its children, so walking backwards rolls totals up to the root.
    for ($index = $rows.Count - 1; $index -gt 0; $index--) {
        $rows[$index].Parent.Size += $rows[$index].Size
        $rows[$index].Parent.Files += $rows[$index].Files
        $rows[$index].Parent.OnDisk += $rows[$index].OnDisk
        $rows[$index].Parent.Unreadable += $rows[$index].Unreadable
    }

    if ($rows[0].Unreadable) {
        Write-Warning "$($rows[0].Unreadable) folder(s) under '$($Item.FullName)' could not be read, so their contents are not counted. They are inside the rows marked [n unreadable]."
    }

    $rows
}

function ConvertTo-CleanCliDiskUsageItem {
    param(
        [Parameter(ValueFromPipeline)]
        [object]$Row,
        [double]$Total,
        [string]$Measure = 'Size'
    )

    begin {
        $iconMode = Get-CleanCliIconMode
        $ascii = $env:CLEANCLI_ASCII -eq '1' -or (Get-CleanCliOption).AsciiMode
        $full = if ($ascii) { '#' } else { [string][char]0x2588 }
        $empty = if ($ascii) { '-' } else { [string][char]0x2591 }
        $escape = [char]27
        $base = (Get-Location -PSProvider FileSystem).ProviderPath
        $width = 20
    }

    process {
        $share = if ($Total -gt 0) { $Row.$Measure / $Total } else { 0 }
        $filled = [int][math]::Round([math]::Max(0.0, $share) * $width)
        $used = $full * $filled
        $track = $empty * ($width - $filled)
        # Free space and the difference row are not files, so they have a label and no FullName.
        $name = if ($Row.Item) { [System.IO.Path]::GetRelativePath($base, $Row.Item.FullName) } else { $Row.Label }
        if ($name -match '^\.\.(\\|$)') { $name = $Row.Item.FullName }
        # Only provider cmdlets add PSIsContainer, and the icon helpers need it.
        $icon = if ($Row.Item) {
            $Row.Item | Add-Member -NotePropertyName PSIsContainer -NotePropertyValue ($Row.Item -is [System.IO.DirectoryInfo]) -Force
            switch ($iconMode) {
                'native' { Get-CleanCliNativeIcon -Item $Row.Item }
                'ascii' { Get-CleanCliAsciiIcon -Item $Row.Item }
            }
        }
        $displayName = if ($icon) { "$icon  $name" } else { $name }

        if (-not $env:NO_COLOR) {
            # Length shows the share. White marks a total, which is always 100%, so its parts stand out.
            $barColor = if ($Row.Color) { $Row.Color } elseif ($Row.Level -eq 0 -and $Row.$Measure -eq $Total) { 37 } else { 96 }
            $used = "$escape[${barColor}m$used"
            $track = "$escape[90m$track$escape[0m"
            $nameColor = if ($Row.Color) { "$escape[$($Row.Color)m" } elseif ($icon) { Get-CleanCliIconColor -Item $Row.Item }
            if ($nameColor) { $displayName = "$nameColor$displayName$escape[0m" }
        }
        if ($Row.Unreadable) {
            $note = "[$($Row.Unreadable) unreadable]"
            if (-not $env:NO_COLOR) { $note = "$escape[93m$note$escape[0m" }
            $displayName = "$displayName  $note"
        }

        $result = [pscustomobject]@{
            PSTypeName = 'CleanCli.DiskUsage'
            Size = $Row.Size
            Percent = [math]::Round($share * 100, 1)
            Files = $Row.Files
            Unreadable = $Row.Unreadable
            Name = $name
            FullName = $Row.Item.FullName
            Bar = $used + $track
            DisplayName = $displayName
        }
        if ($Measure -eq 'OnDisk') {
            $result.PSObject.TypeNames.Insert(0, 'CleanCli.DiskUsage.OnDisk')
            $result | Add-Member -NotePropertyName OnDisk -NotePropertyValue $Row.OnDisk
        }
        $result
    }
}
