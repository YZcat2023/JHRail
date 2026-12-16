import ctypes as c, subprocess as s, pathlib
p = pathlib.Path(__file__).parent; proj = p.parent
name = 'JHRailRoofIso'
f = c.windll.user32.CreateDesktopW(name, None, None, 0, 0x1ff, None)
si = s.STARTUPINFO(); si.lpDesktop = name
log = open(p/'_roof_isolation.log','w',encoding='utf-8')
r = s.run([str(proj/'godot_console.exe'), '--path', str(proj), '--rendering-driver', 'd3d12', '--audio-driver', 'Dummy', '--resolution', '1280x720', '--fixed-fps', '60', '--script', str(p/'_roof_isolation.gd')], startupinfo=si, stdout=log, stderr=s.STDOUT, timeout=300)
log.close(); print('rc', r.returncode)
print((p/'_roof_isolation.log').read_text(encoding='utf-8', errors='replace')[-3500:])
