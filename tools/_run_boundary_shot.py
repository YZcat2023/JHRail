import ctypes as c, subprocess as s, shutil, pathlib
p = pathlib.Path(__file__).parent
proj = p.parent
name = 'JHRailBoundaryShot'
f = c.windll.user32.CreateDesktopW(name, None, None, 0, 0x1ff, None)
if not f:
    print('CreateDesktop failed', c.GetLastError())
si = s.STARTUPINFO(); si.lpDesktop = name
exe = str(proj / 'godot_console.exe')
log = open(p/'_boundary_shot.log','w',encoding='utf-8')
cmd = [exe, '--path', str(proj), '--rendering-driver', 'd3d12', '--audio-driver', 'Dummy', '--resolution', '1280x720', '--fixed-fps', '60', '--script', str(p/'_boundary_shot.gd')]
r = s.run(cmd, startupinfo=si, stdout=log, stderr=s.STDOUT, timeout=300)
log.close()
print('rc', r.returncode)
txt = (p/'_boundary_shot.log').read_text(encoding='utf-8', errors='replace')
print(txt[-3500:])
