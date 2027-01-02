"""Re-fit the user's 12483 x 1776 RGBA side elevation. No photo or source image is shipped."""
from pathlib import Path
import sys
import cv2
import numpy as np
from PIL import Image, ImageDraw

out = Path(__file__).resolve().parent
source = cv2.imdecode(np.fromfile(sys.argv[1], np.uint8), cv2.IMREAD_UNCHANGED)
assert source.shape == (1776, 12483, 4)

# The vector keyline uses 6000 units along the length. Each inscription gets a
# separate path, so the reverse side can keep readable text and reverse the wing.
def trace(name, box, color):
    x, y, w, h = box
    a, b, c, d = np.rint(np.array([x,y,x+w,y+h])*2.0805).astype(int)
    crop = source[b:d,a:c]
    mask = np.uint8((crop[:,:,2] < 155) & (crop[:,:,3] > 128)) * 255
    curves, _ = cv2.findContours(mask, cv2.RETR_LIST, cv2.CHAIN_APPROX_SIMPLE)
    paths = []
    for curve in curves:
        if abs(cv2.contourArea(curve)) < 4:
            continue
        pts = cv2.approxPolyDP(curve, 1.02, True)[:,0,:]/2.0805
        # Quadratic fits for smooth ink outlines; keep corners of block letters.
        def xy(p):
            return '%.2f %.2f'%tuple(p)
        commands = ['M'+xy((pts[0]+pts[-1])/2)]
        for i, p in enumerate(pts):
            q = pts[(i+1)%len(pts)]
            u, v = p-pts[i-1], q-p
            if np.dot(u,v) < .68*np.linalg.norm(u)*np.linalg.norm(v):
                commands.append('L'+xy(p)+'L'+xy((q+p)/2))
            else:
                commands.append('Q'+xy(p)+' '+xy((q+p)/2))
        paths.append(''.join(commands)+'Z')
    assert paths, name
    return f'<path id="{name}" fill="{color}" fill-rule="evenodd" d="{"".join(paths)}"/>'

black, blue = '#141925', '#063a95'
regions = [
    ('crh', (4170,263,276,95),black), ('wing',(4452,250,158,126),blue),
    ('name',(2815,101,488,87),black), ('rail',(3317,100,82,93),blue),
    ('fleet',(4395,501,177,42),black), ('class',(1192,496,232,45),black),
    ('speed',(2850,587,191,35),black)]
# Pack the paths into a single sheet with gutters for mipmapping.
art = ['<svg xmlns="http://www.w3.org/2000/svg" width="3072" height="1024" viewBox="0 0 768 256">']
for (name,box,color), (x,y) in zip(regions, [(5,5),(290,5),(5,150),(465,5),(574,5),(510,155),(510,207)]):
    art.append(f'<g transform="translate({x} {y})">{trace(name,box,color)}</g>')
(out/'insignia.svg').write_text('\n'.join(art+['</svg>']),encoding='utf8')

# Replaceable stock numbers: convert the project's own typeface to outlines.
from fontTools.ttLib import TTFont
from fontTools.pens.svgPathPen import SVGPathPen

font=TTFont(out.parents[1]/'assets/fonts/NotoSansSC.ttf')
glyphs=font.getGlyphSet()
fleet=font.getGlyphSet(location={"wght":610})
def label(txt,x,y,w,h,face=glyphs):
    drawn=[]
    cursor=0
    for c in txt:
        g=face[font.getBestCmap()[ord(c)]]
        pen=SVGPathPen(face)
        g.draw(pen)
        drawn.append(f'<path transform="translate({cursor} 0)" d="{pen.getCommands()}"/>')
        cursor+=g.width
    return f'<g transform="translate({x} {y+h}) scale({w/cursor:.7f} {-h/760:.7f})">{"".join(drawn)}</g>'
ids=['<svg xmlns="http://www.w3.org/2000/svg" width="1536" height="1536" viewBox="0 0 512 512" fill="#141c27">']
for j,series in enumerate((2455,2032)):
    for i in range(1,9):
        first=i==(1 if series==2455 else 7)
        title,code=('一等座车','ZY') if first else (('餐座合造车','ZEC') if i==5 else ('二等座车','ZE'))
        x,y=j*256,8+(i-1)*49
        ids += [label(title,x+5,y+3,78,19),label('First Class' if first else ('Dining Car' if i==5 else 'Second Class'),x+5,y+26,78,10),
                label(f'{code} {series}0{i}',x+90,y,151,36)]
    ids.append(label(f'CRH2A-{series}',j*256+6,412,236,46,fleet))
(out/'numbers.svg').write_text('\n'.join(ids+['</svg>']),encoding='utf8')
shell = ['''<svg xmlns="http://www.w3.org/2000/svg" width="6144" height="896" viewBox="0 0 6000 875">
<rect width="6000" height="875" fill="#f7f8fa"/>
<path fill="#07398f" d="M0 393H4460C4628 393 4800 419 5010 453C4740 433 4615 430 4460 430H0Z"/>
<g fill="#333944" stroke="#171e29" stroke-width="2">
<rect x="878" y="123" width="25" height="25" rx="2"/>
<rect x="3569" y="119" width="126" height="34" rx="3"/>
<rect x="3729" y="123" width="25" height="25" rx="2"/>
<rect x="1040" y="623" width="32" height="32" rx="4"/>
<rect x="4026" y="622" width="36" height="23" rx="4"/>
<rect x="4863" y="623" width="32" height="32" rx="4"/>
<rect x="5000" y="621" width="64" height="9" rx="4"/>
</g>
<g fill="none" stroke="#646974" stroke-width="1.65">
<rect x="4202" y="472" width="99" height="57" rx="6"/>
<rect x="3862" y="454" width="30" height="22" rx="3"/>
<path d="M62 662H5116Q5500 665 5810 711"/>
</g>''']
for key in ("belt","early","middle"):
    import re
    svg=shell[0]
    if key!="belt":
        svg=re.sub(r'<rect x="(?:878|3569|3729)".*?/>','',svg)
        svg=svg.replace('x="4202"','x="4079"').replace('x="3862"','x="3766"')
    if key=="middle":
        svg=svg[:svg.index('<path fill=')]+'<rect y="393" width="6000" height="37" fill="#07398f"/>'
        svg=svg.replace('6144','3072').replace('896','448')
    (out/(key+'.svg')).write_text(svg+'</svg>',encoding='utf8')

# Black in the drawing represents air, not black paint. A single RGBA panel
# carries all 15 slots, the rolled edge, three fasteners and three lower catches.
panel = Image.new('RGBA',(1024,320),(219,221,224,255))
draw = ImageDraw.Draw(panel)
draw.rounded_rectangle((2,2,1021,311),17,outline='#444a54',width=6)
for i in range(15):
    y = 47+16*i
    draw.rectangle((35,y-3,989,y-1),fill='#a5abb1')
    draw.rectangle((35,y,989,y+9),fill=(169,178,185,0))
for x in (314,512,710):
    draw.ellipse((x-10,14,x+10,34),fill='#65676b',outline='#373b42',width=3)
    draw.rectangle((x-48,297,x+48,319),fill='#f2f2f1',outline='#595e64',width=4)
panel.save(out/'slots.png')

# Small tileable textiles and a real open net pocket.
for fabric,base,accent in [('seat','#202747','#687192'),('velvet','#35314a','#915e80'),('net',(16,21,31,0),'#20222b')]:
    tile=Image.new('RGBA',(128,128),base)
    brush=ImageDraw.Draw(tile)
    if fabric=='net':
        for i in range(-128,256,16):
            for d in (-1,1): brush.line([(i,0),(i+d*128,128)],accent,2)
    else:
        rng=np.random.default_rng(2015)
        for i in range(0,128,12):
            for j in range(0,128,12):
                brush.ellipse((i,j,i+2,j+2),accent)
        if fabric=='velvet':
            for i in range(120):
                x,y=rng.integers(0,128,2)
                brush.line([x,y,x+8,y-4],accent,2)
    tile.save(out/(fabric+'.png'))
