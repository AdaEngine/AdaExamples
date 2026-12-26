from PIL import Image,ImageFont,ImageDraw
from pathlib import Path
import struct
# Baseline at 118, capital height 78. Advance is kept separately from the cell.
font=ImageFont.truetype('Tools/Oswald.ttf',96)
font.set_variation_by_axes([640])
atlas=Image.new("RGB",(2048,2048))
canvas=ImageDraw.Draw(atlas)
adv=[]
for i in range(256):
    ch=chr(i) if i<128 else chr(i-128+1024)
    if i < 32: ch=" "
    x=i%16*128; y=i//16*128
    canvas.text((x+4,y+107),ch,font=font,fill="white",anchor='ls')
    adv.append(font.getlength(ch))
atlas.save("Assets/Type.png")
Path("Assets/Widths.bin").write_bytes(struct.pack("<256f",*adv))
print(font.getbbox('H',anchor='ls'),font.getbbox('Щ',anchor='ls'),max(adv))
