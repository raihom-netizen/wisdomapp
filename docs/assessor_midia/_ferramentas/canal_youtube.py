"""Capa (2560x1440) e icone (800x800) do canal do YouTube - padrao Raio + WISDOMAPP."""
import os
from PIL import Image, ImageDraw, ImageFont, ImageFilter
AQUI=os.path.dirname(os.path.abspath(__file__)); RAIZ=os.path.join(AQUI,"..","..","..")
RAIO=os.path.join(RAIZ,"assets","images","raio_assessor.png")
ICONE=os.path.join(RAIZ,"assets","images","icon_no_bg.png")
OUT=os.path.join(AQUI,"..","_canal")
FB=r"C:\Windows\Fonts\segoeuib.ttf"; FR=r"C:\Windows\Fonts\segoeui.ttf"
f=lambda p,s: ImageFont.truetype(p,s)

def _logo_limpa(p):
    from PIL import Image as _I
    im=_I.open(p).convert("RGBA"); a=im.split()[3].point(lambda v:255 if v>200 else 0)
    im.putalpha(_I.composite(im.split()[3],_I.new("L",im.size,0),a))
    return im.crop(a.getbbox())
W,H=2560,1440
# fundo: degrade marinho diagonal (numpy, sem bordas de rotacao)
import numpy as np
yy,xx=np.mgrid[0:H,0:W]; t=((xx/W)*0.6+(yy/H)*0.4)[...,None]
c0=np.array([8,20,52]); c1=np.array([24,62,140])
bg=Image.fromarray((c0+(c1-c0)*t).astype("uint8"),"RGB").convert("RGBA")
glow=Image.new("RGBA",(W,H),(0,0,0,0)); gd=ImageDraw.Draw(glow)
gd.ellipse((1600,150,2800,1250),fill=(255,190,60,80)); gd.ellipse((-300,250,900,1350),fill=(60,160,255,70))
bg=Image.alpha_composite(bg,glow.filter(ImageFilter.GaussianBlur(180)))
# cartao central dentro da area segura (1546x423: x 507..2053, y 508..931)
cx0,cy0,cx1,cy1=540,525,2020,915; cy=(cy0+cy1)//2
sh=Image.new("RGBA",(W,H),(0,0,0,0)); ImageDraw.Draw(sh).rounded_rectangle((cx0+8,cy0+20,cx1+8,cy1+20),56,fill=(0,0,0,150))
bg=Image.alpha_composite(bg,sh.filter(ImageFilter.GaussianBlur(28)))
card=Image.new("RGBA",(W,H),(0,0,0,0)); cd=ImageDraw.Draw(card)
cd.rounded_rectangle((cx0,cy0,cx1,cy1),56,fill=(255,255,255,255),outline=(232,178,60,255),width=6)
bg=Image.alpha_composite(bg,card); d=ImageDraw.Draw(bg)
r=Image.open(RAIO).convert("RGBA"); r.thumbnail((350,350)); bg.alpha_composite(r,(cx0+30,cy-r.height//2))
ic=_logo_limpa(ICONE); ic.thumbnail((330,330)); _b=Image.new("RGBA",(330,330),(10,26,66,255)); _b.alpha_composite(ic,((330-ic.width)//2,(330-ic.height)//2)); ic=_b
m=Image.new("L",ic.size,0); ImageDraw.Draw(m).rounded_rectangle((0,0,329,329),64,fill=255)
bg.paste(ic,(cx1-30-330,cy-165),m); d=ImageDraw.Draw(bg)
tx=cx0+410
d.text((tx,cy0+16),"Johnathan Tarley",font=f(FB,52),fill=(20,48,110))
d.text((tx-4,cy0+66),"WISDOMAPP",font=f(FB,104),fill=(12,30,80))
d.text((tx,cy0+212),"Sabedoria financeira bíblica",font=f(FB,40),fill=(200,140,20))
d.text((tx,cy0+260),"Finanças, agenda, metas e cursos · com o Raio",font=f(FR,34),fill=(60,70,90))
s2="wisdomapp.com.br"; fs=f(FB,32); tw=d.textlength(s2,font=fs)
d.rounded_rectangle((tx,cy0+314,tx+tw+50,cy0+362),24,fill=(232,178,60))
d.text((tx+25,cy0+318),s2,font=fs,fill=(12,30,80))
os.makedirs(OUT,exist_ok=True)
bg.convert("RGB").save(os.path.join(OUT,"capa_youtube.jpg"),quality=92)
_ic=Image.new("RGBA",(800,800),(10,26,66,255)); _l=_logo_limpa(ICONE); _l.thumbnail((600,600))
_ic.alpha_composite(_l,((800-_l.width)//2,(800-_l.height)//2)); _ic.convert("RGB").save(os.path.join(OUT,"icone_youtube.png"))
print("ok")
