"""Build the Windows icon from the game's paired beat markers and four furnace cuts."""
from PIL import Image, ImageDraw
from pathlib import Path
art = Image.new("RGBA",(1024,1024))
draw = ImageDraw.Draw(art)
def polygon(points,color):
    draw.polygon([(x*4,y*4) for x,y in points],fill=color)
ink = (13,16,22,255)
gold = (255,187,59,255)
light = (255,238,206,255)
polygon([(0,38),(33,5),(256,5),(256,216),(222,251),(0,251)],ink)
for side in [-1,1]:
    polygon([(128+side*x,128+y) for x,y in [(104,-69),(78,-69),(48,0),(78,69),(104,69),(74,0)]],gold)
polygon([(94,212),(136,44),(165,44),(123,212)],light)
for i in range(4):
    x=30+i*14
    polygon([(x,15),(x+8,15),(x+4,29),(x-4,29)],gold)
art.save(Path("Tools/ZergRush.ico"),format="ICO",sizes=[(i,i) for i in [16,24,32,48,64,128,256]])
