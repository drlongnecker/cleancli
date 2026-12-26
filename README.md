# CleanCLI

CleanCLI is an offline native PowerShell prompt and PSReadLine setup for Windows PowerShell sessions.

## Background

As a long time user of Oh My Zsh and Oh My Posh, I wanted to figure out something faster for my machine. I noticed a few challenges:

1. the rich theme and 'update' library pinged the internet and would result in a delay (lack of offlining/timeout support)
2. large git repos seemed to take _forever_ to iterate if there were large file structure changes every single command line prompt, even if no git changes were made (lack of stateful caching)
3. large non-git directories also seemed to take a while to iterate due to it looking for git assets (not failing fast)

As I bounce between different machines, I also needed something I could make portable as part of my profile, but detect which machine I was on to provide the right environment.

Originally, I'd tried shoving everything in my Profile and sharing that around, but it became a complicated mess of if/then's rather than the modular system I'd hoped to use.  _Part of that wasn't helped by my need to save everything and having random helper functions in there from 2010._

So the goal is to create a clean CLI that feels native with enough tuning and customization and portability.

## Install

Install or update CleanCli from GitHub:

```powershell
Invoke-WebRequest https://raw.githubusercontent.com/drlongnecker/cleancli/main/installer.ps1 | Invoke-Expression
```

The installer downloads the module to the current user's PowerShell modules directory, using the directory beside `$PROFILE`. Existing installs are updated in place and do not change the PowerShell profile. On a first install, the installer asks whether CleanCli should auto-load in new PowerShell sessions. If you choose yes, it backs up the current profile before appending the CleanCli import block at the bottom.

For local development, use `src\Microsoft.PowerShell_profile.ps1` as the PowerShell profile content, or dot-source it from your existing profile.

The profile imports `src\CleanCli\CleanCli.psd1` and runs `Enable-CleanCli` only when profile loading is enabled. Commands launched with `pwsh -NoProfile` do not load CleanCli.

## Support CleanCLI

If CleanCLI is useful to you, feel free to buy me a cup of life--coffee!

<a href='https://ko-fi.com/W7W7VG6N' target='_blank'><img height='36' style='border:0px;height:36px;' src='https://storage.ko-fi.com/cdn/kofi6.png?v=6' border='0' alt='Buy Me a Coffee at ko-fi.com' /></a>

## Disable

Disable for one process:

```powershell
$env:CLEANCLI_DISABLE = '1'
pwsh
```

Force loading in a non-interactive host:

```powershell
$env:CLEANCLI_INTERACTIVE_ONLY = '0'
```

Use plain ASCII prompt symbols:

```powershell
$env:CLEANCLI_ASCII = '1'
```

## Configuration

CleanCli looks for `CleanCli.config.psd1` from the current directory upward when it initializes.

Example:

```powershell
@{
    GitTimeoutMilliseconds = 1000
    GitCacheMilliseconds = 750
    GitSlowSuppressionTimeouts = 2
    GitUntrackedMode = 'normal'
    GitIgnoreSubmodules = 'none'
    GitStatusMode = 'full'
    GitDivergenceMode = 'none'
    GitCompletionEnabled = $true
    DirectoryReadAheadMode = 'metadata'
    DirectoryReadAheadDepth = 1
    DirectoryMetadataCacheMilliseconds = 5000
    DirectoryReadAheadMaxDirectories = 64
    DirectoryReadAheadDebounceMilliseconds = 250
    DirectoryAlwaysShowGitBranches = $true
    DirectoryGitStatusMode = 'disabled'
    PathDisplayMode = 'auto'
    PromptLayout = 'single'
    IconMode = 'native'
    CommandDurationThresholdMilliseconds = 2000
    RightPrompt = $false
    PromptSeparator = 'auto'
    PathSymbol = 'auto'
    GitSymbol = 'auto'
    DirtySymbol = 'auto'
    AdminSymbol = 'auto'
    TimeSymbol = 'auto'
    AdminForeground = 'Yellow'
    AdminBackground = 'Black'
    PathForeground = 'White'
    PathBackground = 'Magenta'
    GitForeground = 'Black'
    GitBackground = 'Green'
    TimeForeground = 'Black'
    TimeBackground = 'Yellow'
    KeyBindingPreset = 'zsh'
    EnableInCodex = $true
    EnableInVSCode = $true
    EnableInWindowsTerminal = $true
    EnableInPlainConsole = $true
    AsciiMode = $false
    TransientPrompt = $false
}
```

Runtime options:

```powershell
Get-CleanCliOption
Get-CleanCliOption -Name GitTimeoutMilliseconds
Set-CleanCliOption -Name AsciiMode -Value $true
```

`Set-CleanCliOption` writes the active `CleanCli.config.psd1`. If no project config is found, CleanCli writes to `Documents\PowerShell\CleanCli.config.psd1`. Set `CLEANCLI_CONFIG_PATH` to force a specific config file path.

Environment variables still override config for existing compatibility:

- `CLEANCLI_ASCII=1`
- `CLEANCLI_TRANSIENT=1`
- `CLEANCLI_NERD_FONT=1` to force native Nerd Font icon mode, or `CLEANCLI_NERD_FONT=0` to force Terminal-Icons compatibility mode when selected

## Machine Profiles

CleanCli can load a synced `CleanCli.profiles.psd1` file from `Documents\PowerShell` so the same module and profile can be copied across machines while each machine keeps the right local behavior.

Load order:

```text
defaults
-> CleanCli.profiles.psd1 Master
-> matched machine profile
-> CleanCli.config.psd1 project or user config
-> environment variables
```

Example:

```powershell
@{
    Master = @{
        IconMode = 'native'
        KeyBindingPreset = 'zsh'
    }

    Identifiers = @{
        'JOYEUSE.david' = 'desktop'
        'KATANA.david' = 'work-laptop'
        'SRV1.david' = 'vm'
        'SRV2.david' = 'vm'
    }

    Profiles = @{
        desktop = @{
            RightPrompt = $true
        }
        'work-laptop' = @{
            GitStatusMode = 'async'
        }
        vm = @{
            IconMode = 'ascii'
            GitStatusMode = 'branch'
        }
    }
}
```

CleanCli detects the current machine as `<COMPUTERNAME>.<username>`. If that identifier is not mapped during interactive profile load, CleanCli asks whether to set up the machine. The prompt is skipped for non-interactive shells, disabled hosts, and when `CLEANCLI_PROFILES_PROMPT=0` is set.

Profile commands:

```powershell
Get-CleanCliProfile
New-CleanCliMachineProfile -ProfileName desktop
New-CleanCliMachineProfile -ProfileName vm -Force
Set-CleanCliMachineProfile -ProfileName work-laptop
```

`Get-CleanCliProfile` shows the detected identifier, mapped profile, master settings, profile settings, active config path, and final merged settings. Set `CLEANCLI_PROFILES_PATH` to force a specific profiles file path.

## Prompt Display

CleanCli renders Powerline-style segments with bridge separators. The separator foreground uses the previous segment background and the separator background uses the next segment background, so path and git blocks connect cleanly when the terminal font supports Powerline glyphs.

Set `PathDisplayMode` to `full`, `compact`, or `auto`. `auto` keeps short paths unchanged and compacts long paths to root plus useful leaf context, for example `~\AppData\...\blob_storage\09064e10...`.

Set `PromptLayout` to `single`, `two-line`, or `auto`. `single` keeps the command on the same line. `two-line` moves command entry to a new prompt line. `auto` switches to two-line layout when the visible prompt text is long.

Set `CommandDurationThresholdMilliseconds` to show a duration segment after commands that run at or above the threshold. The default is 2000 milliseconds.

Set `TransientPrompt = $true` to ask PSReadLine to rewrite previous prompts to the compact prompt marker when supported by the host. CleanCli preserves and restores the original PSReadLine prompt settings on disable.

Set `RightPrompt = $true` to render git and command duration segments on the right side of ANSI-capable terminals. CleanCli falls back to the normal left prompt when color is disabled or cursor positioning is unavailable.

In PowerShell over SSH, CleanCli automatically adds a white-on-blue `user@machine` segment immediately before the folder segment when `SSH_CONNECTION` or `SSH_CLIENT` is set. Local prompts stay unchanged. The blue shade follows your terminal palette; `NO_COLOR` disables segment colors.

The bundled profiles and newly generated installer autoload blocks set console input, console output, and `$OutputEncoding` to BOM-less UTF-8 before loading CleanCli, inside the existing disable and interactive guards. `CLEANCLI_DISABLE=1` leaves encoding unchanged; redirected sessions are skipped unless `CLEANCLI_INTERACTIVE_ONLY=0`. Existing user profiles are not rewritten by module updates. To update an existing profile, put these assignments inside its interactive guard, before `Import-Module CleanCli`:

```powershell
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::InputEncoding = $OutputEncoding
[Console]::OutputEncoding = $OutputEncoding
```

Windows SSH servers can clear the terminal when allocating a ConPTY, before the PowerShell profile runs ([Win32-OpenSSH #1738](https://github.com/PowerShell/Win32-OpenSSH/issues/1738)). CleanCli does not filter SSH output or prevent that clear. Use a separate terminal tab to keep the current tab undisturbed.

For automation, use `ssh -T` without a pseudo-terminal and initialize UTF-8 explicitly inside the remote PowerShell script; do not depend on interactive profiles. Legacy programs may still emit another encoding when redirected ([#2468](https://github.com/PowerShell/Win32-OpenSSH/issues/2468)). Missing font glyphs are separate from encoding errors: use the existing `AsciiMode` or `CLEANCLI_ASCII=1` fallback when needed. No system-wide code-page or SSH default-shell changes are required.

Set prompt symbol options such as `PathSymbol`, `GitSymbol`, `DirtySymbol`, `AdminSymbol`, `TimeSymbol`, and `PromptSeparator` to override built-in glyphs without downloading themes. Leave them as `auto` to use Powerline glyphs or ASCII fallbacks based on `AsciiMode`.

Set segment color options such as `PathForeground`, `PathBackground`, `GitForeground`, `GitBackground`, `TimeForeground`, `TimeBackground`, `AdminForeground`, and `AdminBackground` to one of `Black`, `Red`, `Green`, `Yellow`, `Blue`, `Magenta`, `Cyan`, `White`, `DarkGray`, or `Default`.

## Directory Listings

CleanCli can render file and folder icons for directory listings without downloading themes or metadata. The default `IconMode = 'native'` uses CleanCli's offline glyph map.

Use `Get-CleanCliChildItem` for CleanCli directory listings. The profile routes `ls` and `dir` through `Get-CleanCliChildItem` so listing shorthands work in normal shells. Set `IconMode` to `native` for CleanCli's offline glyph map, `terminal-icons` to use the installed `Terminal-Icons` module as a compatibility fallback, `ascii` for `[D]` and `[F]` markers, or `disabled` for normal `Get-ChildItem` objects without icon display fields. If `IconMode = 'native'` and ASCII mode is enabled, CleanCli uses ASCII-safe icons.

The bundled profile does not import `Terminal-Icons` at startup. When `IconMode = 'terminal-icons'`, CleanCli uses native glyphs if Nerd Font support is detected, then falls back to lazy `Terminal-Icons` import only when needed. CleanCli checks `CLEANCLI_NERD_FONT` first and can also detect common Windows Terminal Nerd Font settings such as CaskaydiaCove Nerd Font.

CleanCli native icons avoid known legacy Nerd Font codepoints from old Terminal-Icons `nf-mdi-*` mappings that can render as invalid symbols in current fonts.

When icon mode is `native` or `ascii`, CleanCli can enrich directory listings with fresh git repository metadata. Repository folders render with a distinct marker, blue-cyan repo color, and branch suffix, for example `repo [main]` or `[G] repo [main]` in ASCII mode. CleanCli never uses cached directory entries as listing output; `Get-ChildItem` still reads the current directory every time. `DirectoryAlwaysShowGitBranches = $true` is the default and refreshes branch metadata inline when needed so repository branch suffixes do not disappear between `ls` calls. Set it to `$false` to only use fresh cached or read-ahead metadata.

Directory metadata read-ahead is controlled by `DirectoryReadAheadMode`, `DirectoryReadAheadDepth`, `DirectoryMetadataCacheMilliseconds`, `DirectoryReadAheadMaxDirectories`, `DirectoryReadAheadDebounceMilliseconds`, `DirectoryAlwaysShowGitBranches`, and `DirectoryGitStatusMode`. The default keeps repository listings branch-only. Set `DirectoryGitStatusMode = 'async'` to opt into background `git status --porcelain --branch` calls that add clean/pending/dirty colors and compact counts such as `repo [main ahead 2 ?1 +1 ~1 -1]` after the async cache refresh completes.

### Listing Filters and Qualifiers

CleanCli adds chainable listing filters for common `ls` workflows. New users can use explicit PowerShell flags. Advanced users can use compact zsh-style qualifier strings. `-Qualifier` is the explicit qualifier form. A qualifier-looking positional string is the implicit shorthand.

PowerShell does not preserve quote characters when it calls a function, so CleanCli cannot literally detect whether an argument was quoted. Instead, if the first positional argument is not an existing path and starts with qualifier syntax such as `*`, `/`, `.`, `@`, `^`, or `[`, CleanCli treats it as a qualifier against the current directory. Most qualifier strings work without quotes. Keep quotes around `@` and slice qualifiers such as `Om[1,10]` because PowerShell parses those before CleanCli receives the argument.

```powershell
ls cleancli             # path form: lists the cleancli directory
ls /clea*               # implicit qualifier: lists directories in the current directory whose names start with clea
ls *.exe                # wildcard shorthand: lists executable files, not folders ending in .exe
ls .*                   # implicit qualifier: lists files
ls ..*                  # implicit qualifier: lists dotfiles such as .gitignore
ls /.*                  # implicit qualifier: lists dot directories such as .config
ls -Qualifier .m-7      # explicit qualifier: lists files modified within the last 7 days
ls .a+2                 # implicit qualifier: lists files accessed more than 2 days ago
ls *m-7Om               # implicit qualifier: lists files and directories modified within the last 7 days, newest first
ls -r .L+100k*.log      # recursive qualifier: lists .log files larger than 100 KB
ls -r */tmp* .L+100k*.log # recursive directory filter plus file qualifier
```

| Goal | PowerShell flags | zsh-style qualifier | Notes |
| --- | --- | --- | --- |
| Directories only | `ls -Directory` | `ls -Qualifier /` | `/` means directory. |
| Files only | `ls -File` | `ls -Qualifier .` | `.` means file. |
| Files and directories | `ls` | `ls -Qualifier '*'` | `*` is the any-type prefix. Compose it with time, size, sort, or slice qualifiers in an implicit positional string when you want both files and directories: `ls *m-7Om`. |
| Symlinks or reparse points | `ls -Symlink` | `ls -Qualifier '@'` | Uses Windows reparse point metadata. |
| Empty directories | `ls -Directory -Empty` | `ls -Qualifier /^F` | `F` means non-empty directory, so `^F` means not non-empty. |
| Non-empty directories | `ls -Directory -NonEmpty` | `ls -Qualifier /F` | `F` applies to directories. |
| Directory name match | `ls -Directory -NameLike clea*` | `ls /clea*` | A trailing pattern after `/`, `.`, or `@` becomes a name filter. |
| Non-empty dot directories | `ls -Directory -NonEmpty -NameLike .*` | `ls -Qualifier /F.*` | After `/F`, `.*` is a name filter for dot folders. |
| Dot directories | `ls -Directory -NameLike .*` | `ls /.*` | Lists directories such as `.config`. |
| File name match | `ls -File -NameLike *.ps1` | `ls *.ps1` | Extension-shaped wildcards are file-only. |
| All files shorthand | `ls -File` | `ls .*` | The first `.` selects files; the rest is the `*` name pattern. |
| Dotfiles | `ls -File -NameLike .*` | `ls ..*` | The first `.` selects files; the rest is the `.*` name pattern. |
| Extension match | `ls -File -Extension ps1,psm1` | `ls -File -Extension ps1,psm1` | Extension filtering is flag-only for now. |

Time qualifiers use `-` for "within" and `+` for "before/older than". A bare `m` or `a` uses days. Add `h`, `m`, or `s` after the letter for zsh-style units, or put the unit after the number as a PowerShell-friendly duration suffix.

| Goal | PowerShell flags | zsh-style qualifier | Notes |
| --- | --- | --- | --- |
| Modified within 7 days | `ls -ModifiedWithin 7d` | `ls -Qualifier m-7` | `m` means modified time. |
| Files modified within 7 days | `ls -File -ModifiedWithin 7d` | `ls -Qualifier .m-7` | Compose file type plus modified time. |
| Modified more than 7 days ago | `ls -ModifiedBefore 7d` | `ls -Qualifier m+7` | `+` means older than the duration. |
| Modified within 3 hours | `ls -ModifiedWithin 3h` | `ls -Qualifier mh-3` | `mh` means modified hours. |
| Modified within 30 minutes | `ls -ModifiedWithin 30m` | `ls -Qualifier mm-30` | `mm` means modified minutes. |
| Modified within 70 minutes | `ls -ModifiedWithin 70m` | `ls -Qualifier m-70m` | Duration suffixes also work. |
| Modified within 45 seconds | `ls -ModifiedWithin 45s` | `ls -Qualifier ms-45` | `ms` means modified seconds. |
| Accessed within 2 days | `ls -AccessedWithin 2d` | `ls -Qualifier a-2` | `a` means access time. |
| Accessed more than 2 days ago | `ls -AccessedBefore 2d` | `ls -Qualifier a+2` | Uses `LastAccessTime`. |
| Files and directories modified within 7 days | `ls -ModifiedWithin 7d` | `ls *m-7` | `*` makes the time qualifier work as an implicit positional string. Without `*`, `m-7` is not recognized as a qualifier prefix and is treated as a path. |
| Files and directories accessed more than 2 days ago | `ls -File -AccessedBefore 2d; ls -Directory -AccessedBefore 2d` | `ls *a+2` or `ls -Qualifier ./a+2` | `*` is the concise any-type prefix; `./` is the explicit union form. |

Size qualifiers use `L`. `L+` means larger than, and `L-` means smaller than. Suffixes `k`, `m`, and `g` mean KB, MB, and GB.

| Goal | PowerShell flags | zsh-style qualifier | Notes |
| --- | --- | --- | --- |
| Files larger than 10 MB | `ls -File -LargerThan 10mb` | `ls -Qualifier .L+10m` | Size filters apply to files. |
| Files smaller than 100 KB | `ls -File -SmallerThan 100kb` | `ls -Qualifier .L-100k` | Directories are excluded by size filters. |
| Largest files first | `ls -File -Sort size -Descending` | `ls -Qualifier .OL` | Uppercase `O` sorts descending. |
| Smallest files first | `ls -File -Sort size` | `ls -Qualifier .oL` | Lowercase `o` sorts ascending. |

Sort qualifiers use `o` for ascending and `O` for descending. Slices are one-based and happen after filtering and sorting.

| Goal | PowerShell flags | zsh-style qualifier | Notes |
| --- | --- | --- | --- |
| Name ascending | `ls -Sort name` | `ls -Qualifier on` | `n` means name. |
| Name descending | `ls -Sort name -Descending` | `ls -Qualifier On` | Uppercase `O` reverses order. |
| Newest first | `ls -Sort modified -Descending` | `ls -Qualifier Om` | `m` in sort position means modified time. |
| Oldest first | `ls -Sort modified` | `ls -Qualifier om` | Lowercase `o` sorts ascending. |
| Last accessed first | `ls -Sort accessed -Descending` | `ls -Qualifier Oa` | `a` in sort position means access time. |
| First 10 after sorting | `ls -Sort modified -Descending -First 10` | `ls -Qualifier 'Om[1,10]'` | `[1,10]` selects positions 1 through 10. |
| Third item after name sort | `ls -Sort name -First 3 \| Select-Object -Last 1` | `ls -Qualifier 'on[3]'` | `[3]` selects one position. |
| Last 5 after current order | `ls -Last 5` | `ls -Qualifier '[-5,-1]'` | Negative slice indexes count from the end. |

Useful combinations:

| Goal | PowerShell flags | zsh-style qualifier |
| --- | --- | --- |
| Ten newest PowerShell module files | `ls -File -Extension psm1 -Sort modified -Descending -First 10` | `ls -File -Extension psm1 -Qualifier 'Om[1,10]'` |
| Non-empty project folders starting with `src` | `ls -Directory -NonEmpty -NameLike src*` | `ls -Qualifier /Fsrc*` |
| Largest five files in the current directory | `ls -File -Sort size -Descending -First 5` | `ls -Qualifier '.OL[1,5]'` |
| Files modified in the last week, newest first | `ls -File -ModifiedWithin 7d -Sort modified -Descending` | `ls -Qualifier .m-7Om` |
| Files and directories modified this week, newest first | `ls -ModifiedWithin 7d -Sort modified -Descending` | `ls *m-7Om` |
| Directory names starting with `clea` | `ls -Directory -NameLike clea*` | `ls /clea*` |

Recursive listings use `-Recurse` or `-r`. Without a directory selector, the item qualifier applies across the full tree. With a directory selector, CleanCli first finds matching directories, then applies the item qualifier to files directly inside those directories. A selector without a slash, such as `tmp*`, only matches top-level directories. A selector with a slash, such as `*/tmp*` or `*/extensions*`, is matched against `./relative/path`, so it can match top-level and nested directories. Recursive icon listings group results by directory while keeping `Name` and `FullName` available for pipeline commands.

| Goal | PowerShell flags | zsh-style qualifier |
| --- | --- | --- |
| Recursive .log files larger than 100 KB | `ls -Recurse -File -LargerThan 100kb -NameLike *.log` | `ls -r .L+100k*.log` |
| Large .log files in top-level tmp folders | `ls -Recurse -RecurseDirectory tmp* -Qualifier .L+100k*.log` | `ls -r tmp* .L+100k*.log` |
| Large .log files in any tmp folder | `ls -Recurse -RecurseDirectory '*/tmp*' -Qualifier .L+100k*.log` | `ls -r */tmp* .L+100k*.log` |

## Disk Usage

`Get-CleanCliDiskUsage` shows what takes up space, largest first, with a bar for each item's share. `Enable-CleanCli` routes `du` to it, and `Disable-CleanCli` restores whatever `du` was before. If you have a `du.exe` installed, call it as `du.exe`.

```powershell
du                      # current folder, then everything directly inside it
du src                  # same, for src
du -sh .git             # one total for one path
du -sh src tests        # one total per path, compared with each other
du -sh *                # every visible item here, compared with each other
du -d 3 -First 10       # ten largest files and folders, up to three levels down
du -OnDisk              # add real space used, as Linux du reports it, next to file size
du -sh "$(git rev-parse --git-common-dir)"
du | Where-Object Size -gt 100MB
```

| Flag | Meaning |
| --- | --- |
| `-s`, `-sh`, `-Summarize` | Only show the total for each path. |
| `-d`, `-Depth` | Levels to list below each path. The default is 1. |
| `-First` | Only show the largest N items below each path, or the largest N paths with `-s`. |
| `-OnDisk` | Add an `On disk` column with the space files really take, and base order, percentages, and bars on it. |
| `-h` | Accepted for familiarity. Table sizes are always human-readable. |

Scans that take longer than 0.3 seconds show progress and switch to a parallel scanner, which PowerShell compiles once per session. `Ctrl+C` stops a scan.

Folders that cannot be read, usually because of permissions, are left out of the totals. Every row that affects is marked, for example `[2 unreadable]`, so treat its size as a minimum. `du | Where-Object Unreadable` lists only those rows. Bars are cyan for items and white for a total, which is always 100%.

On a drive root such as `du D:\`, 100% is the drive's capacity. Free space comes next in green, then the items inside, so the first level adds up to the whole drive. Windows' used space rarely equals the sum of file lengths, so a last row shows any difference: `(used, not counted)` is space no listed item explains, such as unreadable folders and file system overhead, and `(counted beyond used space)` is negative, caused by hard links and by compressed, sparse, or cloud-only files; `-OnDisk` accounts for those. These rows have no `FullName`. `du -s D:\` still returns only the measured total.

Typed `du` still running coreutils? The coreutils profile hook rewrites it. Add `$null = $script:__COREUTILS__.Remove('du')` to your profile after the coreutils block.

Output is objects: `Size` is in bytes, alongside `Percent`, `Files`, `Unreadable`, `Name`, and `FullName`. Files are listed as well as folders, and hidden items are counted. Symbolic links and junctions inside a folder are not followed. `Size` is file length, so a hard-linked file counts once per link. `-OnDisk` measures allocated space, like Linux `du`: compressed, sparse, and cloud-only files count for what they really take, and a hard-linked file counts once, in whichever folder is scanned first. Other GNU flags such as `--max-depth=1` are not supported.

## Key Bindings

- `Tab`: menu completion
- `RightArrow`: move the cursor right; at the end of the line, PSReadLine can accept inline prediction text
- `Ctrl+r`: reverse history search
- `UpArrow` / `DownArrow`: substring history search in the default `zsh` preset

Inline predictions use PSReadLine history only. No plugin, package install, schema download, icon download, or remote metadata check is used.

Set `KeyBindingPreset` to `zsh`, `powershell`, or `minimal`. `zsh` enables menu completion, substring history search, reverse search, and normal right-arrow cursor movement. `powershell` leaves PSReadLine navigation bindings alone. `minimal` only tunes Tab completion.

Use `Set-CleanCliLocation` for directory jumping. It records visited directories in a persistent local history file and accepts fuzzy history matches after a location has been visited. Use `Get-CleanCliLocationHistory` to inspect that history.

The old profile helpers now live as module commands: `Show-CleanCliGitLog` for the decorated git log and `Open-CleanCliExplorer` for opening Explorer at a path.

## Git Behavior

CleanCli registers native tab completion for `git` and `git.exe` by default. Completion is loaded without invoking Git during module import and discovers commands, aliases, options, refs, remotes, stashes, and changed files only when Tab completion requests them. Set `GitCompletionEnabled = $false` to leave Git completion disabled while keeping the CleanCli prompt active.

CleanCLI walks parent directories looking for `.git`. Outside a repository it returns immediately and does not start `git.exe`.

Inside a repository it parses `.git\HEAD` directly for the branch. Dirty, staged, unstaged, and untracked counts come from a timeout-bounded local `git --no-optional-locks -c core.quotepath=false -c color.status=false status --porcelain=v1 --untracked-files=normal --ignore-submodules=none` call. This lets git apply its index and ignore rules instead of making CleanCli crawl the tree itself.

Dirty prompts render an Oh My Posh-style status breakdown instead of one combined count. The default order is untracked `?`, added `+`, modified `~`, deleted `-`, moved `>`, and unmerged `x`, for example `* ?3 +1 ~4 -2`.

Set `GitUntrackedMode` to `no`, `normal`, or `all` to control `--untracked-files`. Set `GitIgnoreSubmodules` to `none`, `untracked`, `dirty`, or `all` to control `--ignore-submodules`.

Set `GitStatusMode` to `full`, `branch`, or `async`. `branch` reads only `.git\HEAD` and never invokes `git status`. `async` renders branch-only information immediately, then refreshes cached file counts in the background for the next prompt.

Remote ahead/behind counts stay out of the default path. Set `GitDivergenceMode = 'local'` to add `--branch` and parse ahead/behind from local porcelain output.

If git is slow, the prompt degrades to branch-only information and records the slow call in `Get-CleanCliStatus`. After repeated timeout events for the same repository, CleanCli suppresses full git status and keeps using branch-only information.

## Diagnostics

```powershell
Import-Module .\src\CleanCli\CleanCli.psd1 -Force
Enable-CleanCli
Get-CleanCliStatus
Get-CleanCliProfile
Get-CleanCliIconDiagnostics
Measure-CleanCliStartup
Measure-CleanCliStartup -Iterations 5
```

`Get-CleanCliStatus` includes `LastGitDurationMilliseconds` so slow repositories can be identified from the last bounded git call. `LastGit` includes the repo root, git dir, cache key, exact git arguments, suppression count and threshold, data source (`none`, `branch-only`, `full`, `cached`, `last-successful`, or `suppressed`), and the parsed status counters (`Added`, `Modified`, `Deleted`, `Moved`, `Unmerged`, `Untracked`, and `StatusSummary`).

`Get-CleanCliIconDiagnostics` reports the configured and effective icon mode, Nerd Font detection, Terminal-Icons availability and load state, and the current `ls` and `dir` alias routing.

`Get-CleanCliStatus` also reports directory metadata cache size, pending and active read-ahead counts, the last read-ahead path, duration, skipped reason, git status count, aggregate git status duration, and git status timeout count.

`Measure-CleanCliStartup` reports separate timings for the no-profile baseline, CleanCli import, CleanCli enable, Terminal-Icons import, CleanCli plus Terminal-Icons, normal profile load, and forced profile load. Use `-Iterations` to add min/average/max statistics for each layer and reduce noise from one-off Windows process startup variance.

`Get-CleanCliStatus` also reports `HostName`, `LoadStatus`, `LoadReason`, `ProfileIdentifier`, `ProfileName`, `ProfileMapped`, and `ProfilesPath` so profile diagnostics can explain whether CleanCli loaded, skipped initialization, or matched a machine profile. Set `EnableInCodex`, `EnableInVSCode`, `EnableInWindowsTerminal`, or `EnableInPlainConsole` to `$false` to skip prompt initialization for that host.

Install or update the module without network access:

```powershell
Import-Module .\src\CleanCli\CleanCli.psd1 -Force
Install-CleanCli
```

Run tests:

```powershell
pwsh -NoProfile -Command "Import-Module Pester; Invoke-Pester -Script '.\tests\CleanCli.Tests.ps1'"
```
