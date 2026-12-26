from PIL import Image, ImageDraw, ImageChops, ImageFilter
W,H=125,112
INK=(10,18,66)
im=Image.new("RGB",(W,H)); px=im.load()
# fondo: bandas con tramado
ramp=[(150,220,255),(84,164,244),(40,104,216),(22,58,160),(14,34,112)]
B=[[0,8,2,10],[12,4,14,6],[3,11,1,9],[15,7,13,5]]
for y in range(H):
    for x in range(W):
        t=(((x-62)/70)**2+((y-60)/62)**2)**.5*3.4+(B[y%4][x%4]/16-.5)*.7
        px[x,y]=ramp[max(0,min(4,int(t)))]
def shape(kind,xy,cols,sh=3):
    """cols = luz, base, sombra"""
    m=Image.new("L",(W,H)); d=ImageDraw.Draw(m)
    (d.polygon if kind=="p" else d.ellipse if kind=="e" else d.rectangle)(xy,fill=255)
    inner=m.filter(ImageFilter.MinFilter(3))
    im.paste(INK,mask=m); im.paste(cols[1],mask=inner)
    dark=ImageChops.subtract(inner,ImageChops.offset(inner,-sh,-sh))
    im.paste(cols[2],mask=dark)
    lit=ImageChops.subtract(inner,ImageChops.offset(inner,max(1,sh-1),max(1,sh-1)))
    im.paste(cols[0],mask=ImageChops.subtract(lit,dark))
def mir(pts): return [(124-x,y) for x,y in pts]
def both(kind,xy,cols,sh=3):
    shape(kind,xy,cols,sh)
    if kind=="p": shape(kind,mir(xy),cols,sh)
    else: shape(kind,[124-xy[2],xy[1],124-xy[0],xy[3]],cols,sh)
SKIN=((112,200,236),(48,136,200),(28,84,152))
BELLY=((255,246,208),(240,216,152),(200,160,100))
KEY=((255,255,255),(214,224,240),(140,156,196))
MET=((240,244,255),(168,180,208),(100,112,152))
OR=((255,190,110),(240,120,56),(176,68,40))
d=ImageDraw.Draw(im)
# teclas de la espalda
both("p",[(22,40),(33,34),(39,45),(28,52)],OR,2)
both("p",[(14,53),(25,48),(31,60),(20,66)],OR,2)
# patas traseras y cuerpo
both("e",[20,68,50,96],SKIN)
shape("e",[28,40,96,95],SKIN,4)
both("p",[(22,97),(24,90),(32,87),(46,89),(50,97)],SKIN,2)
# cuernos microfono
both("p",[(41,37),(38,28),(43,26),(49,35)],MET,1)
both("e",[31,17,45,31],MET,2)
for x0 in (31,79):
    for y in range(20,29,2):
        for x in range(x0+3,x0+12,2): im.putpixel((x,y),MET[2])
# cabeza
shape("e",[34,30,90,64],SKIN,3)
both("e",[37,27,55,45],SKIN,2)
# ojos con ceño
for s in (0,1):
    f=(lambda x:124-x) if s else (lambda x:x)
    d.polygon([(f(41),36),(f(53),39),(f(51),43),(f(44),43)],fill=(255,255,255),outline=INK)
    d.line([(f(40),34),(f(54),39)],fill=INK,width=2)
    d.rectangle(sorted([f(48),f(49)])+[] and [min(f(48),f(49)),39,max(f(48),f(49)),42],fill=(200,40,56))
d.point([(59,45),(65,45)],fill=INK)
# saco vocal = altavoz
shape("e",[38,57,86,93],BELLY,3)
shape("e",[48,61,76,89],MET,2)
shape("e",[51,64,73,86],((70,84,140),(44,54,104),(26,32,76)),2)
shape("e",[57,70,67,80],OR,2)
# boca ancha
d.line([(40,49),(46,53),(54,55),(70,55),(78,53),(84,49)],fill=INK,width=2)
both('p',[(45,53),(51,55),(48,61)],KEY,1)
# brazos
both("p",[(29,55),(37,59),(32,72),(37,80),(29,86),(19,80),(20,66)],SKIN,2)
for s in (0,1):
    f=(lambda x:124-x) if s else (lambda x:x)
    for x,y in((21,82),(26,85),(31,85)):
        a=sorted((f(x),f(x+3))); d.rectangle([a[0],y,a[1],y+3],fill=KEY[0],outline=INK)
    for x in(26,33,40):
        a=sorted((f(x),f(x+4))); d.rectangle([a[0],94,a[1],97],fill=KEY[0],outline=INK)
    # ondas de voz
    for k,(x,h) in enumerate(((14,9),(8,14),(2,19))):
        for y in range(-h,h+1):
            xx=x+round(4*(y/h)**2)
            for q in(0,1): im.putpixel((f(xx+q),70+y),((255,255,255),(190,232,255),(120,190,250))[k])
F={"V":"10001 10001 10001 10001 10001 01010 00100","O":"01110 10001 10001 10001 10001 10001 01110",
"Z":"11111 00001 00010 00100 01000 10000 11111","K":"10001 10010 10100 11000 10100 10010 10001",
"E":"11111 10000 10000 11110 10000 10000 11111","Y":"10001 10001 01010 00100 00100 00100 00100",
"D":"11110 10001 10001 10001 10001 10001 11110","I":"11111 00100 00100 00100 00100 00100 11111",
"C":"01111 10000 10000 10000 10000 10000 01111","N":"10001 11001 10101 10101 10011 10001 10001",
"A":"01110 10001 10001 11111 10001 10001 10001","U":"10001 10001 10001 10001 10001 10001 01110",
"L":"10000 10000 10000 10000 10000 10000 11111"," ":"00000 "*7}
def text(s,x,y,k,col):
    for c in s:
        for j,r in enumerate(F[c].split()):
            for i,b in enumerate(r):
                if b=="1": d.rectangle([x+i*k,y+j*k,x+i*k+k-1,y+j*k+k-1],fill=col(j) if callable(col) else col)
        x+=6*k
d.rectangle([26,1,98,18],fill=INK)
for dx in range(-2,4):
    for dy in range(-2,4): text("VOZKEY",27+dx,3+dy,2,INK)
text("VOZKEY",27,3,2,lambda j:(255,255,255) if j<4 else (176,224,255))
d.rectangle([0,99,W,H],fill=INK); d.line([0,99,W,99],fill=(112,200,236))
text("EDICION AZUL",27,103,1,(255,255,255))
d.point([(27+36-6+3-1+0,101),(27+30+2,102)],fill=(255,255,255))
# SVG de pixeles + PNG
o=['<svg xmlns="http://www.w3.org/2000/svg" width="37.5mm" height="33.5mm" viewBox="0 0 125 112" preserveAspectRatio="none" shape-rendering="crispEdges">']
for y in range(H):
    x=0
    while x<W:
        c=im.getpixel((x,y)); e=x
        while e<W and im.getpixel((e,y))==c: e+=1
        o.append(f'<rect x="{x}" y="{y}" width="{e-x}" height="1" fill="#%02x%02x%02x"/>'%c); x=e
open("sticker-vozkey-azul-pixel.svg","w").write("\n".join(o+["</svg>"]))
im.resize((886,791),Image.NEAREST).save("sticker-vozkey-azul-pixel-600dpi.png",dpi=(600,600))
