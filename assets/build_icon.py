from PIL import Image,ImageDraw,ImageFilter
from pathlib import Path
p=Path.cwd(); i=Image.new("RGBA",(1024,1024)); d=ImageDraw.Draw(i)
# Squircle-like tile, vertically varied indigo with a subtle upper-left highlight.
shadow=Image.new("RGBA",i.size); sd=ImageDraw.Draw(shadow);sd.rounded_rectangle((83,99,941,957),radius=198,fill=(14,14,36,145));i.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(26)))
mask=Image.new("L",i.size);ImageDraw.Draw(mask).rounded_rectangle((82,76,942,936),radius=198,fill=255)
tile=Image.new("RGBA",i.size)
for y in range(1024):
 t=max(0,min(1,(y-76)/860))
 c=tuple(round(a*(1-t)+b*t) for a,b in zip((104,98,230),(44,38,122)))
 ImageDraw.Draw(tile).line((0,y,1023,y),fill=(*c,255))
tile.putalpha(mask);i.alpha_composite(tile);d=ImageDraw.Draw(i)
d.rounded_rectangle((85,79,939,933),radius=195,outline=(146,137,243,150),width=4)
# Bear cap, round face, compact brow and warm muzzle.
ink=(48,35,75,255); fur=(255,205,143,255); inside=(215,139,110,255); muzzle=(255,232,184,255)
for x in (310,714):
 d.ellipse((x-91,248,x+91,431),fill=ink);d.ellipse((x-65,273,x+65,405),fill=fur);d.ellipse((x-38,298,x+38,375),fill=inside)
d.ellipse((249,307,775,764),fill=ink);d.ellipse((270,328,754,742),fill=fur)
# Simple downturned brows and amused smile: expressive at small sizes.
d.rounded_rectangle((372,455,420,477),radius=11,fill=ink);d.rounded_rectangle((599,449,647,471),radius=11,fill=ink)
d.ellipse((382,491,417,527),fill=ink);d.ellipse((606,483,641,519),fill=ink)
d.ellipse((398,531,623,673),fill=muzzle);d.rounded_rectangle((485,558,537,588),radius=15,fill=ink)
d.line((511,580,511,611),fill=ink,width=11)
d.arc((475,582,546,638),start=28,end=149,fill=ink,width=11)
# Small mint online/comms accent, drawn as a speech bubble with a symmetric two-dot signal.
d.polygon(((681,768),(706,824),(744,776)),fill=ink);d.rounded_rectangle((659,663,812,795),radius=46,fill=ink)
d.polygon(((701,755),(717,797),(746,762)),fill=(120,243,207));d.rounded_rectangle((677,681,794,777),radius=29,fill=(120,243,207))
for cx in (720,752):d.ellipse((cx-7,721,cx+7,735),fill=ink)
iconset=p/"AppIcon.iconset";iconset.mkdir()
for size in (16,32,128,256,512):
 for k in (1,2):
  tag="" if k==1 else "@2x"
  i.resize((size*k,size*k),Image.Resampling.LANCZOS).save(iconset/f"icon_{size}x{size}{tag}.png")
# Menu-bar template: intentionally bold outline, independently meaningful without color.
t=Image.new("RGBA",(192,192));q=ImageDraw.Draw(t); black=(0,0,0,255); clear=(0,0,0,0)
q.ellipse((26,34,79,89),fill=black);q.ellipse((111,34,164,89),fill=black)
q.rounded_rectangle((30,55,160,157),radius=46,fill=black);q.rounded_rectangle((47,73,143,138),radius=32,fill=clear)
for x in (74,116):q.ellipse((x-7,95,x+7,109),fill=black)
q.rounded_rectangle((82,115,108,127),radius=6,fill=black)
for s in (18,36):t.resize((s,s),Image.Resampling.LANCZOS).save(p/("BearStatus.png" if s==18 else "BearStatus@2x.png"))
