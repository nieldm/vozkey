import sys
out = sys.argv[1]
W, H = 37.5, 33.5  # mm; recess is 38 x 34
font = {
 'V':["10001","10001","10001","10001","01010","01010","00100"],
 'O':["01110","10001","10001","10001","10001","10001","01110"],
 'Z':["11111","00001","00010","00100","01000","10000","11111"],
 'K':["10001","10010","10100","11000","10100","10010","10001"],
 'E':["11111","10000","10000","11110","10000","10000","11111"],
 'Y':["10001","10001","01010","00100","00100","00100","00100"],
}
mic = [
 "................",
 "......####......",
 ".....#OOOO#.....",
 "..#..#OOOO#..#..",
 ".#...#O##O#...#.",
 "#..#.#OOOO#.#..#",
 "#.#..#O##O#..#.#",
 "#.#..#OOOO#..#.#",
 "#..#.#O##O#.#..#",
 ".#...#OOOO#...#.",
 "..#.#.####.#.#..",
 "....#......#....",
 ".....##..##.....",
 ".......##.......",
 ".......##.......",
 ".....######.....",
]
s = []
a = s.append
a(f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}mm" height="{H}mm" viewBox="0 0 {W} {H}" shape-rendering="crispEdges">')
a('<defs><linearGradient id="bg" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#0A84FF"/><stop offset="1" stop-color="#7A1CFF"/></linearGradient></defs>')
a(f'<rect width="{W}" height="{H}" rx="1.6" fill="url(#bg)" shape-rendering="geometricPrecision"/>')
# thin top rule, like a label header line
a(f'<rect x="2.5" y="1.6" width="{W-5}" height="0.35" fill="#ffffff" opacity="0.85"/>')
# screen panel
px0, py0, pw, ph = 3.0, 3.0, W-6.0, 18.0
a(f'<rect x="{px0-0.5}" y="{py0-0.5}" width="{pw+1}" height="{ph+1}" rx="1.2" fill="#1B1F4A"/>')
a(f'<rect x="{px0}" y="{py0}" width="{pw}" height="{ph}" rx="0.8" fill="#B8D86B"/>')
p = 0.95
gx = px0 + (pw - 16*p)/2
gy = py0 + (ph - 16*p)/2
for r, row in enumerate(mic):
    for c, ch in enumerate(row):
        if ch == '#': col = "#24401C"
        elif ch == 'O': col = "#5E8A2A"
        else: continue
        a(f'<rect x="{gx+c*p:.3f}" y="{gy+r*p:.3f}" width="{p+0.04:.3f}" height="{p+0.04:.3f}" fill="{col}"/>')
# pixel wordmark
q = 0.62
word = "VOZKEY"
ww = len(word)*5*q + (len(word)-1)*q
wx = (W-ww)/2
wy = 23.2
for i, ch in enumerate(word):
    for r, row in enumerate(font[ch]):
        for c, b in enumerate(row):
            if b == '1':
                x = wx + i*6*q + c*q
                y = wy + r*q
                a(f'<rect x="{x+0.25:.3f}" y="{y+0.25:.3f}" width="{q+0.04:.3f}" height="{q+0.04:.3f}" fill="#1B1F4A" opacity="0.55"/>')
                a(f'<rect x="{x:.3f}" y="{y:.3f}" width="{q+0.04:.3f}" height="{q+0.04:.3f}" fill="#FFFFFF"/>')
a(f'<text x="{W/2}" y="{H-1.6}" text-anchor="middle" font-family="Helvetica Neue, Helvetica, Arial, sans-serif" font-weight="700" font-size="1.7" letter-spacing="0.35" fill="#FFFFFF" opacity="0.9">TECLADO DE VOZ</text>')
a('</svg>')
open(out, "w").write("\n".join(s))
