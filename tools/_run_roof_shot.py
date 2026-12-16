import ctypes as c, subprocess as s, shutil, pathlib
p = pathlib.Path(__file__).parent
proj = p.parent
name = 'JHRailRoofShot'
f = c.windll.user32.CreateDesktopW; f.restype = c.c_void_p
if not f(name, None, None, 0, 0x1ff, None):
    print('CreateDesktop failed', c.GetLastError())
si = s.STARTUPINFO(); si.lpDesktop = name
exe = shutil.which('godot_console.exe') or r"C:\Users\Administrator\AppData\Local\Microsoft\WinGet\Links\godot_console.exe"
log = open(p/'_roof_shot.log','w',encoding='utf-8')
cmd = [exe, '--path', str(proj), '--rendering-driver', 'd3d12', '--audio-driver', 'Dummy', '--resolution', '1280x720', '--fixed-fps', '60', '--script', str(p/'_roof_shot.gd')]
r = s.run(cmd, startupinfo=si, stdout=log, stderr=s.STDOUT, timeout=300)
log.close()
print('rc', r.returncode)
txt = (p/'_roof_shot.log').read_text(encoding='utf-8', errors='replace')
print(txt[-2500:])

