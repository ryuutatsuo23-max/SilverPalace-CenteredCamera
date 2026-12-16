# Run in PowerShell 7 from a source checkout. Read README.md for prerequisites.
$ErrorActionPreference='Stop'
$root=$PSScriptRoot
$build=Join-Path $root 'build'
if (!$root -or $root.StartsWith('\\')){throw 'Use a local source directory'}
for($folder=$build;$folder;$folder=[IO.Path]::GetDirectoryName($folder)){
    if ((Test-Path -LiteralPath $folder) -and ((Get-Item -LiteralPath $folder -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)){throw "Unexpected link at $folder"}
}
[void][IO.Directory]::CreateDirectory($build)
if(Get-ChildItem -LiteralPath $build -Force | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint }){throw 'Unexpected build link'}
$ue=Join-Path $root 'runtime\UE4SS.dll'
if((Get-FileHash -LiteralPath $ue).Hash -ne '3843D81A8280096B0DE3C750EEBF15507E374C250DC551CBF07E7BE7ACC1E2BA'){throw 'Requires UE4SS 4.0.0 runtime'}
$vswhere=Join-Path ([Environment]::GetFolderPath('ProgramFilesX86')) 'Microsoft Visual Studio\Installer\vswhere.exe'
$vs=& $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if(!$vs){throw 'Visual Studio C++ Build Tools are required'}
Push-Location -LiteralPath "$vs\VC\Auxiliary\Build"
try { $envLines=cmd.exe /d /c 'vcvars64.bat -vcvars_ver=14.44 >nul && set' }
finally { Pop-Location }
if($LASTEXITCODE){throw 'MSVC setup failed'}
foreach($s in $envLines){ if ($s -match '^(PATH|INCLUDE|LIB|LIBPATH)=(.*)$'){[Environment]::SetEnvironmentVariable($Matches[1],$Matches[2],'Process')} }
Push-Location -LiteralPath $build
try {
    python -B ..\test_lua.py
    if($LASTEXITCODE){throw 'Lua checks failed'}
    # Generate an import library from public UE4SS API symbols only.
    $api='^\?(?:\?[01]Lua@LuaMadeSimple|(?:get_stack_size|is_integer|get_integer|set_string)@Lua@LuaMadeSimple|(?:GetPropertyLink|GetPropertiesSize)@UStruct@Unreal|GetName@UObject@Unreal|(?:GetName|GetFullName)@FField@Unreal|(?:GetPropertyLinkNext|GetOffset_Internal|GetArrayDim|GetElementSize|ClearValue|Identical)@FProperty@Unreal|GetStruct@FStructProperty@Unreal|(?:GetPropertyValueInContainer|SetPropertyValue)@FBoolProperty@Unreal)@RC@@'
    $symbols=dumpbin.exe /nologo /exports $ue | ForEach-Object {
        if($_ -match '^\s+\d+\s+\w+\s+\w+\s+(\?\S+)' -and $Matches[1] -match $api){
            ($_ -split '\s+')[4]
        }
    }
    if(!$symbols){throw 'Missing exports'}
    @('LIBRARY UE4SS.dll','EXPORTS')+$symbols | Set-Content -LiteralPath "$build\UE4SS.def" -Encoding ascii
    lib.exe /nologo /machine:x64 /def:UE4SS.def /out:UE4SS.lib
    if($LASTEXITCODE){throw 'Runtime imports failed'}
    cl.exe /nologo /std:c++20 /utf-8 /EHsc /MD /W4 /WX /O2 /DMENU_TEST /Fe:MenuTest.exe ..\menu.cpp user32.lib gdi32.lib
    if($LASTEXITCODE){throw 'Menu test build failed'}
    & "$build\MenuTest.exe"
    if($LASTEXITCODE){throw 'Menu tests failed'}
    cl.exe /nologo /std:c++20 /utf-8 /EHsc /MD /W4 /WX /O2 /LD /Fe:menu-v6164.dll ..\menu.cpp UE4SS.lib user32.lib gdi32.lib /link /Brepro /DYNAMICBASE /NXCOMPAT
    if($LASTEXITCODE){throw 'Menu build failed'}
    cl.exe /nologo /std:c++20 /utf-8 /EHsc /MD /W4 /WX /O2 /DCAMERA_FIRST_PERSON /DCAMERA_CURVE_TYPES /DCAMERA_MOUNT /DCAMERA_FLIGHT /Fe:CameraPreviewTest.exe ..\test.cpp
    if($LASTEXITCODE){throw 'Preview camera test build failed'}
    & "$build\CameraPreviewTest.exe"
    if($LASTEXITCODE){throw 'Preview camera tests failed'}
    cl.exe /nologo /std:c++20 /utf-8 /EHsc /MD /W4 /WX /O2 /Fe:FramingTest.exe ..\test_framing.cpp
    if($LASTEXITCODE){throw 'Framing test build failed'}
    & "$build\FramingTest.exe"
    if($LASTEXITCODE){throw 'Framing tests failed'}
    # UE4SS 4.0 reflected camera map and weak object accessors for the preview.
    @('LIBRARY UE4SS.dll','EXPORTS','?GetKeyProp@FMapProperty@Unreal@RC@@QEAAAEAPEAVFProperty@23@XZ',
        '?GetPathName@UObject@Unreal@RC@@QEBA?AV?$basic_string@_WU?$char_traits@_W@std@@V?$allocator@_W@2@@std@@PEAV123@@Z',
        '?GetClassPrivate@UObjectBase@Unreal@RC@@QEAAAEAPEAVUClass@23@XZ',
        '?GetPropertyByNameInChain@UObject@Unreal@RC@@QEAAPEAVFProperty@23@PEB_W@Z',
        '?RegisterEngineTickPostCallback@Hook@Unreal@RC@@YAXV?$function@$$A6AXPEAVUEngine@Unreal@RC@@M@Z@std@@@Z',
        '?RegisterGameViewportClientTickPostCallback@Hook@Unreal@RC@@YAXV?$function@$$A6AXPEAVUGameViewportClient@Unreal@RC@@M@Z@std@@@Z',
        '?GetInner@FArrayProperty@Unreal@RC@@QEAAAEAPEAVFProperty@23@XZ',
        '?InitializeValue@FProperty@Unreal@RC@@QEBAXPEAX@Z',
        '?CopyCompleteValue@FProperty@Unreal@RC@@QEBAXPEAXPEBX@Z',
        '?DestroyValue@FProperty@Unreal@RC@@QEBAXPEAX@Z',
        '?GetMapLayout@FMapProperty@Unreal@RC@@QEAAAEAUFScriptMapLayout@23@XZ',
        '?GetEnum@FEnumProperty@Unreal@RC@@QEAAAEAV?$TObjectPtr@VUEnum@Unreal@RC@@@23@XZ',
        '?GetEnum@FByteProperty@Unreal@RC@@QEAAAEAV?$TObjectPtr@VUEnum@Unreal@RC@@@23@XZ',
        '?GetObjectPropertyValue@FObjectPropertyBase@Unreal@RC@@QEBAPEAVUObject@23@PEBX@Z',
        '??0FWeakObjectPtr@Unreal@RC@@QEAA@PEBVUObject@12@@Z',
        '?Get@FWeakObjectPtr@Unreal@RC@@QEBAPEAVUObject@23@XZ',
        '?GetValueProp@FMapProperty@Unreal@RC@@QEAAAEAPEAVFProperty@23@XZ') |
        Set-Content -LiteralPath "$build\CurveTypes.def" -Encoding ascii
    lib.exe /nologo /machine:x64 /def:CurveTypes.def /out:CurveTypes.lib
    if($LASTEXITCODE){throw 'Map property imports failed'}
    cl.exe /nologo /std:c++20 /utf-8 /EHsc /MD /W4 /WX /O2 /DCAMERA_FIRST_PERSON /DCAMERA_CURVE_TYPES /DCAMERA_MOUNT /DCAMERA_FLIGHT /DCAMERA_VIEWPORT /LD /Fe:centered-v6157.dll ..\camera.cpp UE4SS.lib CurveTypes.lib /link /Brepro /DYNAMICBASE /NXCOMPAT
    if($LASTEXITCODE){throw 'Preview camera build failed'}
    Get-FileHash -LiteralPath "$build\menu-v6164.dll","$build\centered-v6157.dll" | Format-List
} finally { Pop-Location }

# Use deterministic Roslyn output targeting .NET Framework. No SDK needed to run setup.
$compiler=Join-Path $env:ProgramFiles 'dotnet\sdk\10.0.300\Roslyn\bincore\csc.dll'
$fx=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
if(!(Test-Path -LiteralPath $compiler)){throw 'Install .NET SDK 10.0.300 to build setup'}
$flags=@('/nologo','/deterministic+','/nostdlib+','/noconfig','/platform:x64','/optimize+','/warnaserror+',
         "/pathmap:$root=src","/r:$fx\mscorlib.dll","/r:$fx\System.dll","/r:$fx\System.Core.dll",
         "/r:$fx\System.Windows.Forms.dll","/r:$fx\System.Drawing.dll")
Push-Location -LiteralPath $root
try {
    dotnet $compiler @flags /target:winexe /out:build\Setup.exe Setup.cs
    if($LASTEXITCODE){throw 'Setup compilation failed'}
    dotnet $compiler @flags /target:exe /main:SetupTests /out:build\SetupTests.exe Setup.cs SetupTests.cs
    if($LASTEXITCODE){throw 'Setup test compilation failed'}
    Get-FileHash -LiteralPath "$build\Setup.exe" | Format-List
    python -B pack.py
    if($LASTEXITCODE){throw 'Release verification failed'}
} finally {Pop-Location}
