# 나무 테마 기본 프로필(얼굴 있는 나무, 색 4가지)을 24×24 도트로 그려 저장한다.
# 저장소 맨 위에서 실행: python3 tools/avatar_tree.py assets/avatars
from PIL import Image
N=24
g=[['.']*N for _ in range(N)]
def put(x,y,c):
    if 0<=x<N and 0<=y<N: g[y][x]=c
def ell(cx,cy,rx,ry,fill,outline='o'):
    pts=[(x,y) for y in range(N) for x in range(N) if ((x-cx)/rx)**2+((y-cy)/ry)**2<=1.0]
    s=set(pts)
    for x,y in pts:
        edge=any((a,b) not in s for a,b in [(x+1,y),(x-1,y),(x,y+1),(x,y-1)])
        put(x,y, outline if (edge and outline) else fill)
# trunk first
for y in range(13,21):
    for x in range(10,14): put(x,y,'t')
    put(9,y,'T'); put(14,y,'T')
for x,y in [(8,20),(15,20),(8,19),(15,19)]: put(x,y,'T')
put(9,20,'t'); put(14,20,'t')
put(11,16,'T'); put(12,18,'T')
# canopy: union of blobs, outline on the union edge
BL=[(7,8.5,5.0,4.6),(16.5,8.5,5.0,4.6),(11.75,6,6.3,5.0),(11.75,10.5,8.3,4.1)]
mask={(x,y) for y in range(N) for x in range(N) if any(((x-cx)/rx)**2+((y-cy)/ry)**2<=1.0 for cx,cy,rx,ry in BL)}
for x,y in mask:
    edge=any((a,b) not in mask for a,b in [(x+1,y),(x-1,y),(x,y+1),(x,y-1)])
    put(x,y,'o' if edge else 'g')
# shading bottom & highlight top
for y in range(N):
    for x in range(N):
        if g[y][x]=='g' and y>=12 and g[y+1][x]=='o': put(x,y,'d')
for x,y in [(8,3),(9,3),(7,4),(8,4),(4,6),(5,6),(4,7)]:
    if g[y][x]=='g': put(x,y,'h')
# face
for x,y in [(8,9),(8,10),(15,9),(15,10)]: put(x,y,'k')
put(8,9,'w') if False else None
for x,y in [(6,11),(7,11),(16,11),(17,11)]: put(x,y,'p')
for x,y in [(11,11),(12,11)]: put(x,y,'m')
# apples / blossoms
for x,y in [(5,5),(18,6),(14,3)]: put(x,y,'a')
# grass
for x in range(6,18): put(x,21,'G')
for x,y in [(6,20),(7,20),(16,20),(17,20),(5,21),(18,21)]: put(x,y,'G')
for x in range(5,19): put(x,22,'o2')
VAR=[{'g':'#8fd16a','h':'#c6f0a2','d':'#6cb24f','o':'#3f6e34','a':'#f2737f'},
     {'g':'#f6b0c8','h':'#ffdbe6','d':'#e48aa8','o':'#9a4c66','a':'#ffffff'},
     {'g':'#f2b25c','h':'#fdd99a','d':'#d98d3a','o':'#8a5326','a':'#e2563f'},
     {'g':'#7fcfc0','h':'#c4f0e6','d':'#5bb0a0','o':'#2f6b62','a':'#fff3a0'}]
BASE={'t':'#b07a4e','T':'#6b4329','k':'#2e2219','w':'#ffffff','p':'#f39aa2','m':'#6b3a2a','G':'#79b85c','o2':'#4f8a3f'}
def render(v):
    im=Image.new('RGBA',(N,N),(0,0,0,0)); pal={**BASE,**v}
    for y in range(N):
        for x in range(N):
            c=g[y][x]
            if c=='.': continue
            col=pal[c]; im.putpixel((x,y),tuple(int(col[i:i+2],16) for i in (1,3,5))+(255,))
    return im
import sys
out=sys.argv[1] if len(sys.argv)>1 else '.'
for i,v in enumerate(VAR): render(v).save(f'{out}/tree_{i}.png')
