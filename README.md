Custom Rainmeter plugins and skins for monitoring my system. Vibe coded with AI assistance.

## Plugins

| Plugin | Description |
| --- | --- |
| [ServiceCounter](./Plugins/src/ServiceCounter.c) | Counts how many Windows services are currently running |
| [DriverCounter](./Plugins/src/DriverCounter.c) | Counts how many kernel/filesystem drivers are currently running |

Both are native x64 DLLs, with no .NET dependency. They call `EnumServicesStatusExW` from the Windows Service Control Manager API, filtered by service type (`SERVICE_WIN32` vs `SERVICE_DRIVER`).

`PerfMon.dll` is the official Rainmeter plugin (not mine), used for the process count. [Documentation](https://docs.rainmeter.net/manual/plugins/deprecated/perfmon/).

VirusTotal: [report 1](https://www.virustotal.com/gui/file/d0d16fe303d9deaeadab907292e3526b5533add33ba09e4ecf703a353b75b6d6/detection) · [report 2](https://www.virustotal.com/gui/file/96837b9046080161ab71a1b38b4e465c39dc462cb84498a42a846e073b264b5e/detection) · [report 3](https://www.virustotal.com/gui/file/0c318e848cbb4fe0f973dbae3b89b0900cdcfcbe94aa1119a140d1a21edccbd0/detection)

## Skins

### Processes

[Process.ini](./Skins/Processes/Process.ini) shows the running process, service, and driver counts.

<img width="132" height="45" alt="Processes skin" src="https://github.com/user-attachments/assets/27377c4f-4128-45e0-82b2-fa861eb39b42" />

### AudioToggle

[AudioToggle.ini](./Skins/AudioToggle/AudioToggle.ini) switches the default audio output between speakers and headphones. The icon shows the next output device.

## Installation

Copy `Plugins/*.dll` to `Rainmeter/Plugins/`. Copy the skin folders you want from `Skins/` to `Rainmeter/Skins/`, then load the corresponding `.ini` file.

AudioToggle also requires [SoundVolumeView (64-bit)](https://www.nirsoft.net/utils/sound_volume_view.html). Place `SoundVolumeView.exe` in `AudioToggle/@Resources/`.

## Building

MinGW-w64, no CRT bloat, symbols stripped:

```sh
x86_64-w64-mingw32-gcc -O2 -shared -static -s -o Plugins/ServiceCounter.dll Plugins/src/ServiceCounter.c -lkernel32 -ladvapi32
x86_64-w64-mingw32-gcc -O2 -shared -static -s -o Plugins/DriverCounter.dll Plugins/src/DriverCounter.c -lkernel32 -ladvapi32
```
