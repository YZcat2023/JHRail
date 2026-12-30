"""Run the isolated Mobile/Vulkan test engine, not a phone or CPU emulator."""
import argparse, ctypes as c, os, subprocess, zipfile
from datetime import datetime
from pathlib import Path

tools = Path(__file__).resolve().parent
root = tools.parents[1]
lab = root / ".toolchain/asr/lab"
parser = argparse.ArgumentParser()
parser.add_argument("mode", choices=["probe", "game", "control", "glow", "scale", "drive-scale", "garage", "strip", "rail-cost", "history", "follow"], default="probe", nargs="?")
parser.add_argument("--cores", type=int, choices=range(1, 9), default=2)
parser.add_argument("--ram", type=int, choices=range(2048, 8193, 512), default=None)
parser.add_argument("--seconds", type=int, default=0)
args = parser.parse_args()
args.ram = args.ram or (6144 if args.mode in ("game", "drive-scale", "garage", "strip", "rail-cost") else 3072)
out = Path("D:/TempFiles") / datetime.now().strftime("%Y%m%d-%H%M%S-%f-MobileLab")
out.mkdir(parents=True)
print("Lab:", out, flush=True)
pack = out / "lab.zip"
with zipfile.ZipFile(pack, "w") as z:
    if args.mode in ("game", "drive-scale", "garage", "strip", "rail-cost"):
        package = {"strip": "android-0.4.3", "drive-scale": "android-asr.6", "garage": "android-asr.7", "rail-cost": "android-asr.10"}.get(args.mode, "android-0.4.3")
        with zipfile.ZipFile(root / "build" / package / "JHRail.apk") as apk:
            for info in apk.infolist():
                if info.filename.startswith("assets/") and not info.is_dir():
                    z.writestr(info.filename[7:], apk.read(info))
    else:
        z.writestr(".godot/global_script_class_cache.cfg", "list=[]\n")
        z.writestr("project.godot", 'config_version=5\n[application]\nconfig/name="ASRLab"\n[rendering]\nrenderer/rendering_method="mobile"\n')
    if args.mode == "follow":
        z.write(root/"src/ui/screen_trail_asr.gdshader", "src/ui/screen_trail_asr.gdshader")
        for suffix in ("gd", "gdshader"):
            path = "src/ui/screen_trail." + suffix
            z.write(root/path, path)
    z.write(tools/"lab_probe.gd.txt", "lab_probe.gd")

# Job limits apply to this launcher and its children only. No system settings.
class Limits(c.Structure):
    _fields_ = [("times", c.c_int64*2), ("flags", c.c_uint32),
                ("working", c.c_size_t*2), ("processes", c.c_uint32),
                ("affinity", c.c_size_t), ("priority", c.c_uint32*2),
                ("io", c.c_uint64*6), ("memory", c.c_size_t),
                ("unused", c.c_size_t*3)]
k = c.WinDLL("kernel32", use_last_error=True)
k.CreateJobObjectW.restype = c.c_void_p
job = c.c_void_p(k.CreateJobObjectW(None, None))
limits = Limits()
limits.flags = 0x10 | 0x100
limits.affinity = (1 << args.cores) - 1
limits.memory = args.ram << 20
if not job or not k.SetInformationJobObject(job, 9, c.byref(limits), c.sizeof(limits)):
    raise c.WinError(c.get_last_error())
if not k.AssignProcessToJobObject(job, c.c_void_p(-1)):
    raise c.WinError(c.get_last_error())
print("CPU mask", limits.affinity, "commit cap MiB", args.ram, flush=True)
env = dict(os.environ, APPDATA=str(out), LOCALAPPDATA=str(out), TEMP=str(out), TMP=str(out),
           JH_LAB_BYPASS=str(int(args.mode=="control")), JH_LAB_MODE=args.mode,
           JH_TIMEOUT=str(args.seconds), JH_LAB_OUT=out.as_posix())
exe = lab / "bin/godot.windows.template_release.x86_64.exe"
cmd = [exe, "--main-pack", pack, "--resolution","640x360", "--windowed",
       "--rendering-method","mobile","--rendering-driver","vulkan",
       "--audio-driver","Dummy","--max-fps","30","--log-file",out/"engine.log",
       "--script","res://lab_probe.gd","--","--mobile-render"]
if args.mode == "history":
    cmd.insert(1, "--verbose")
with (out/"run.log").open("wb") as log:
    result = subprocess.run(cmd, cwd=out, env=env, stdout=log, stderr=log,
                            timeout=(args.seconds+240 if args.seconds else None))
print((out/"run.log").read_text("utf8",errors="replace")[-3400:])
raise SystemExit(result.returncode)
