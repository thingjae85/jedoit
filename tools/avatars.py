import json, colorsys
from PIL import Image
OUT='assets/avatars/'
def head(name, last):
    im=Image.open(f'assets/space/{name}.png').convert('RGBA')
    return im.crop((0,0,im.width,last+1))
def bunny():
    d=json.load(open('/mnt/project-files/스킨시안/도트원본/bunny_stand.json'))
    pal={k:tuple(int(v[i:i+2],16) for i in (1,3,5,7)) for k,v in d['palette'].items()}
    rows=d['frames'][0]['rows'][:25]
    r24=rows[24]; a0=r24.index('a'); a1=r24.rindex('a')
    rows=rows+['.'*(a0+1)+'a'*(a1-a0-1)+'.'*(24-a1)]
    im=Image.new('RGBA',(24,26),(0,0,0,0))
    for y,r in enumerate(rows):
        for x,c in enumerate(r):
            if c!='.': im.putpixel((x,y),pal[c])
    return im
def square(im, n=26):
    out=Image.new('RGBA',(n,n),(0,0,0,0))
    out.paste(im,((n-im.width)//2,(n-im.height)//2+ (1 if im.height<n-2 else 0)),im)
    return out
def shift(im, test, dh=0, ds=1.0, dv=1.0, fixed=None, maxy=99):
    im=im.copy(); px=im.load()
    for y in range(im.height):
        for x in range(im.width):
            r,g,b,a=px[x,y]
            if a==0 or y>maxy: continue
            h,s,v=colorsys.rgb_to_hsv(r/255,g/255,b/255)
            if test(h*360,s,v):
                if fixed is not None: h=fixed/360
                else: h=(h+dh/360)%1
                s=min(1,s*ds); v=min(1,v*dv)
                r,g,b=[int(c*255) for c in colorsys.hsv_to_rgb(h,s,v)]
                px[x,y]=(r,g,b,a)
    return im
bear=square(head('bear',14)); ham=square(head('hamster',14)); shark=square(head('shark',15)); bun=square(bunny(),28)
isbrown=lambda h,s,v: 15<=h<=45 and s>0.25
isblue=lambda h,s,v: 190<=h<=240 and s>0.12
ispinkrib=lambda h,s,v: (330<=h or h<=355) and s>0.45 and v>0.8
sets={  # 바다·딸기우유는 tile_*.png(참고 그림에서 만든 타일)을 쓴다. 여기서는 나무만 쓴다.
 'wood':[bear, ham, shift(bear,isbrown,fixed=345,ds=0.7,dv=1.05), shift(bear,isbrown,ds=0.25,dv=0.95)],
 'ocean':[shark, shift(shark,isblue,fixed=265), shift(shark,isblue,fixed=170), shift(shark,isblue,fixed=335)],
 'bunny':[bun, shift(bun,ispinkrib,fixed=270,maxy=19), shift(bun,ispinkrib,fixed=205,maxy=19), shift(bun,ispinkrib,fixed=45,ds=0.9,dv=0.95,maxy=19)],
}
for k,ims in sets.items():
    for i,im in enumerate(ims): im.save(f'{OUT}{k}_{i}.png')
# preview
S=10; bgs={'wood':'#f3ece0','ocean':'#e4f2f8','bunny':'#ffe8f0'}
pv=Image.new('RGB',(4*(26*S+20)+20,3*(26*S+20)+20),'white')
for row,(k,ims) in enumerate(sets.items()):
    for i,im in enumerate(ims):
        bg=Image.new('RGBA',(26*S,26*S),bgs[k]); big=im.resize((26*S,26*S),Image.NEAREST); bg.alpha_composite(big)
        pv.paste(bg.convert('RGB'),(20+i*(26*S+20),20+row*(26*S+20)))
pv.save('/tmp/avatars_preview.png')
