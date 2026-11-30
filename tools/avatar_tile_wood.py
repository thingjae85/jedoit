# 나무 테마 기본 프로필 타일(빼꼼 곰)을 36×36 도트로 그려 assets/avatars/tile_wood_*.png로 저장한다.
# 저장소 맨 위에서 실행: python3 tools/avatar_tile_wood.py
from PIL import Image
N=36
g=[['.']*N for _ in range(N)]
def put(x,y,c):
    if 0<=x<N and 0<=y<N: g[y][x]=c
def inside_tile(x,y):
    # rounded square with 3-step corners
    cut={0:4,1:2,2:1,3:1}
    for k,v in cut.items():
        for (yy) in (k, N-1-k):
            if y==yy and (x<v or x>N-1-v): return False
    return True
# background + border
for y in range(N):
    for x in range(N):
        if inside_tile(x,y): put(x,y,'B')
for y in range(N):
    for x in range(N):
        if g[y][x]=='B':
            nb=[(x+1,y),(x-1,y),(x,y+1),(x,y-1)]
            if any(not(0<=a<N and 0<=b<N) or g[b][a]=='.' for a,b in nb): put(x,y,'O')
def ell(cx,cy,rx,ry,fill,outline='o'):
    pts=[]
    for y in range(N):
        for x in range(N):
            if ((x-cx)/rx)**2+((y-cy)/ry)**2<=1.0: pts.append((x,y))
    s=set(pts)
    for x,y in pts:
        if g[y][x]=='O': continue
        edge=any((a,b) not in s for a,b in [(x+1,y),(x-1,y),(x,y+1),(x,y-1)])
        put(x,y, outline if (edge and outline) else fill)
    return s
# ears
ell(8.5,19.5,3.6,3.6,'b'); ell(27.5,19.5,3.6,3.6,'b')
ell(8.5,19.8,1.8,1.8,'e',None); ell(27.5,19.8,1.8,1.8,'e',None)
# head (extends below bottom)
ell(18,30,13.6,10.2,'b')
for x in range(11,25):
    if g[21][x]=='b': put(x,21,'h')
# snout
ell(18,29.6,3.9,2.7,'s',None)
for x,y in [(17,28),(18,28),(17,29),(18,29)]: put(x,y,'n')
for x,y in [(16,31),(17,30),(18,30),(19,31)]: put(x,y,'m')
# eyes
for ex in (11,23):
    for x,y in [(ex,26),(ex+1,26),(ex,27),(ex+1,27)]: put(x,y,'k')
    put(ex+1,26,'w')
# blush
for bx in (9,24):
    for x in range(bx,bx+3): put(x,29,'p')
# paws
for cx in (9.5,26.5):
    ell(cx,34.2,3.4,2.6,'b')
    put(int(cx)-1,32,'o'); put(int(cx)+1,32,'o')
# seedling top-right (floating, slightly tilted)
for x,y in [(29,13),(29,12),(29,11),(30,10),(30,9)]: put(x,y,'d')
leafL=[(25,8),(26,8),(24,9),(25,9),(26,9),(27,9),(25,10),(26,10),(27,10),(28,10),(27,11),(28,11)]
leafR=[(31,5),(32,5),(30,6),(31,6),(32,6),(33,6),(30,7),(31,7),(32,7),(33,7),(30,8),(31,8),(32,8),(31,9)]
for x,y in leafL+leafR: put(x,y,'l')
for x,y in [(24,8),(23,9),(24,10),(25,11),(26,11),(27,12),(28,12),(25,7),(26,7),(27,8),(28,9),(29,10)]:
    if g[y][x] in 'B': put(x,y,'D')
for x,y in [(30,4),(31,4),(32,4),(33,5),(34,6),(34,7),(33,8),(33,9),(32,9),(32,10),(30,9),(29,8),(29,7),(29,6),(29,5)]:
    if g[y][x] in 'B': put(x,y,'D')
put(25,9,'L'); put(26,9,'L'); put(31,6,'L'); put(32,6,'L')
# sparkles
def spark(x,y):
    put(x,y,'w'); put(x-1,y,'W'); put(x+1,y,'W'); put(x,y-1,'W'); put(x,y+1,'W')
spark(6,7); spark(17,6); spark(32,18); spark(5,26) if False else None; spark(12,13)
for x,y in [(4,14),(5,13),(5,15),(6,14)]: put(x,y,'F')
put(5,14,'f')
PAL={'O':'#8a5a3c','B':'#f3e4c8','o':'#6b4329','b':'#d9a066','h':'#e8b783','e':'#f2b9a6','s':'#f8e6cc','n':'#3a2618','m':'#6b4329',
'k':'#2e1d12','w':'#ffffff','W':'#fff6e6','p':'#f2a49a','r':'#d98b5f','R':'#8a4e33','d':'#5c9a4a','D':'#3f7a38','l':'#8cc96c','L':'#c3eba0','F':'#ffffff','f':'#f4c55a'}
def render(bg=None):
    im=Image.new('RGBA',(N,N),(0,0,0,0))
    for y in range(N):
        for x in range(N):
            c=g[y][x]
            if c=='.': continue
            col=PAL[c] if not(c=='B' and bg) else bg
            im.putpixel((x,y),tuple(int(col[i:i+2],16) for i in (1,3,5))+(255,))
    return im.resize((N*6,N*6),Image.NEAREST).resize((192,192),Image.LANCZOS)
bgs=['#f3e4c8','#dcefd2','#f9dccd','#e4e0f5']
for i,b in enumerate(bgs): render(b).save(f'assets/avatars/tile_wood_{i}.png')
