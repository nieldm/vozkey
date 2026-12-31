from pathlib import Path

W, H = 37.5, 33.5
FONT = {'V':['10001','10001','10001','10001','01010','01010','00100'],'O':['01110','10001','10001','10001','10001','10001','01110'],'Z':['11111','00001','00010','00100','01000','10000','11111'],'K':['10001','10010','10100','11000','10100','10010','10001'],'E':['11111','10000','10000','11110','10000','10000','11111'],'Y':['10001','10001','01010','00100','00100','00100','00100']}
D=[('#07152c','#193b62','#7df9ff','night','mic','#17243a'),('#e9d8b5','#fff1d2','#314b3b','cream','keys','#c1cc9a'),('#180d38','#ff4fa3','#25f4ee','synth','wave','#28164e'),('#c7d895','#536b45','#273725','lcd','mic','#d5e4a4'),('#f5c5df','#a7659a','#5c487d','pastel','bubble','#fff0f8'),('#b5162a','#ffcf4a','#fff2dc','red','ptt','#6d1025'),('#20252a','#e9edf0','#6ed5ff','keycap','keys','#39454b'),('#f4f4ef','#181c23','#ff663a','minimal','wave','#ffffff'),('#163b48','#f5e1a4','#f27455','badge','mic','#f5e1a4'),('#ff8c43','#472b62','#fff2c6','sunset','bubble','#ffca78'),('#282b32','#b4c0a3','#eef1dc','mono','wave','#b4c0a3'),('#14243e','#fff','#0a84ff','blue','ptt','#20395f')]
def rect(x,y,w,h,c): return f'<rect x="{x:.3f}" y="{y:.3f}" width="{w:.3f}" height="{h:.3f}" fill="{c}"/>'
def wordmark(fg):
 q=.58; width=35*q+5*q; x=(W-width)/2; y=23.1; out=[]
 for i,ch in enumerate('VOZKEY'):
  for r,row in enumerate(FONT[ch]):
   for c,b in enumerate(row):
    if b=='1':
     xx=x+i*6*q+c*q; yy=y+r*q
     out.append(rect(xx+.22,yy+.22,q+.04,q+.04,'#111827'))
     out.append(rect(xx,yy,q+.04,q+.04,fg))
 return ''.join(out)
def pixel_icon(kind,c,dark):
 grid=[]
 if kind=='mic': grid=['....##....','...#OO#...','...#OO#...','...#OO#...','...####...','..#....#..','..#....#..','...####...','....##....','....##....','..######..']
 elif kind=='wave': grid=['..#........#..','..#...##...##..','##....##...##..','##..######.##..','##..######.##..','##....##...##..','..#...##...#...','..#...........']
 elif kind=='keys': grid=['##############','##..##..##..##','##..##..##..##','##..##..##..##','##############','..##..##..##..','..##..##..##..','##############']
 elif kind=='bubble': grid=['.############.','##############','##..##..##..##','##############','##############','....####......','.....##.......']
 else: grid=['....####....','...######...','..########..','..########..','...######...','....####....','......##.....','......##.....','..########..']
 p=.72; iw=max(map(len,grid))*p; ih=len(grid)*p; x=(W-iw)/2; y=5.0
 for r,row in enumerate(grid):
  for col,ch in enumerate(row):
   if ch in '#O': grid.append if False else None
   if ch in '#O':
    color=c if ch=='#' else dark
    yield rect(x+col*p,y+r*p,p,p,color)
def render(n,d):
 bg,fg,ac,mood,kind,panel=d
 # use bright wordmark ink on dark panels; dark ink on light panels
 ink=fg
 if n in (1,): ink='#ffffff'
 if n in (2,): ink='#243128'
 if n in (4,): ink='#24351d'
 if n in (8,): ink='#181c23'
 if n in (9,): ink='#163b48'
 if n in (11,): ink='#ffffff'
 if n in (7,): ink='#ffffff'
 body=[f'<defs><linearGradient id="g" x2="1" y2="1"><stop stop-color="{bg}"/><stop offset="1" stop-color="{fg}" stop-opacity=".32"/></linearGradient></defs>', '<rect width="37.5" height="33.5" rx="1.6" fill="url(#g)"/>']
 # bezel and LCD screen, generous icon zone
 if n not in (4,8):
  body += [f'<rect x="4.0" y="3.0" width="29.5" height="16.0" rx="1.2" fill="{fg}"/>',f'<rect x="4.5" y="3.5" width="28.5" height="15.0" rx=".8" fill="{panel}"/>']
  body += list(pixel_icon(kind,ac,bg))
 body.append(wordmark(ink))
 if n==6: body.append('<rect x="17.5" y="21.4" width="2.5" height=".5" fill="#fff2dc"/>')
 if n==9: body.append(f'<circle cx="18.75" cy="12" r="10.5" fill="none" stroke="{fg}" stroke-width=".45" stroke-dasharray="1 1"/>')
 if n==10: body.append(f'<path d="M1.5 29h34.5" stroke="{fg}" stroke-width=".5"/>')
 body.append(f'<text x="18.75" y="32" text-anchor="middle" font-family="Arial,sans-serif" font-size="1.7" font-weight="700" letter-spacing=".25" fill="{ink}">TECLADO DE VOZ</text>')
 Path(f'var-{n:02}.svg').write_text(f'<svg xmlns="http://www.w3.org/2000/svg" width="37.5mm" height="33.5mm" viewBox="0 0 37.5 33.5" shape-rendering="crispEdges">{"".join(body)}</svg>')
for n,d in enumerate(D,1): render(n,d)
parts=[]
for i in range(1,13):
 x=((i-1)%4)*41.5;y=((i-1)//4)*40
 inner=Path(f'var-{i:02}.svg').read_text().split('>',1)[1].rsplit('</svg>',1)[0]
 parts.append(f'<g transform="translate({x},{y+3})"><svg width="37.5mm" height="33.5mm" viewBox="0 0 37.5 33.5">{inner}</svg><text x="18.75" y="37" text-anchor="middle" font-size="2.5">{i:02}</text></g>')
Path('contacto.svg').write_text(f'<svg xmlns="http://www.w3.org/2000/svg" width="164mm" height="120mm" viewBox="0 0 164 120">{"".join(parts)}</svg>')
