"""Original procedural Ridge avatar: geometry, palette, and costume.

No model files, reference images, sprites, or game textures are read.
Coordinates are millimetres in the rig's neutral local bone space.
"""
import numpy as np
from math import cos, sin, pi
V=lambda *v:np.array(v,float)
def unit(v): return v/np.maximum(np.linalg.norm(v,axis=-1,keepdims=True),1.e-10)
def rot(x=0,y=0,z=0):
 a,b,c=np.radians([x,y,z])
 return np.array([[cos(c),-sin(c),0],[sin(c),cos(c),0],[0,0,1]])@np.array([[cos(b),0,sin(b)],[0,1,0],[-sin(b),0,cos(b)]])@np.array([[1,0,0],[0,cos(a),-sin(a)],[0,sin(a),cos(a)]])
def signed(x,e):return np.sign(x)*abs(x)**e
parts=[];bone='body'
def surf(color,p,cap=True):
 m,n,_=p.shape
 i=np.arange((m-1)*n);j=i//n*n+(i+1)%n
 f=np.vstack([np.c_[i,j,j+n],np.c_[i,j+n,i+n]])
 if cap:
  t=np.arange(1,n-1)
  f=np.vstack([f,np.c_[t*0,t+1,t],(m-1)*n+np.c_[t*0,t,t+1]])
 parts.append((bone,color,p.reshape(-1,3),f))
def loft(c,rows,n=20,e=1,r=None,o=(0,0,0)):
 a=2*pi*np.arange(n)/n
 rings=[]
 for row in rows:
  y,w,d,x,z=(list(row)+[0,0])[:5]
  rings.append(np.stack([x+w*signed(np.sin(a),e),y+a*0,z+d*signed(np.cos(a),e)],1))
 p=np.array(rings)
 if r is not None:p=p@r.T
 surf(c,p+o)
def orb(c,o,b,n=14,k=9,e=1,r=None):
 w,h,d=b
 rows=[(h*signed(sin(t),e),w*cos(t)**e,d*cos(t)**e) for t in np.linspace(-1.535,1.535,k)]
 loft(c,rows,n,e,r,o)
def rod(c,a,b,width,n=10):
 a=np.array(a); b=np.array(b)
 y=unit(b-a);x=unit(np.cross(y,[0,0,1] if abs(y[2])<.9 else [1,0,0]));z=np.cross(x,y)
 w,v=width if isinstance(width,tuple) else (width,width)
 loft(c,[(0,w,w),(np.linalg.norm(b-a),v,v)],n,r=np.array([x,y,z]).T,o=a)
def line(c,points,width,n=8):
 for a,b in zip(points,points[1:]):rod(c,a,b,width,n)
 for a in points[1:-1]:orb(c,a,[width]*3,n,5)
def spike(c,a,b,w,d):
 a=np.array(a);b=np.array(b);y=unit(b-a);x=unit(np.cross(y,[0,0,1] if abs(y[2])<.87 else [0,1,0]));z=np.cross(x,y)
 L=np.linalg.norm(b-a)
 loft(c,[(-12,w*.66,d*.66),(L*.18,w,d),(L*.55,w*.65,d*.74),(L*.91,w*.18,d*.22),(L,1,1)],10,.83,np.array([x,y,z]).T,a)
# palette
ink='192039';shade='283251';pants='364364';lite='526082';skin='ffbf8d';tan='d87857';hair='402738';h2='593040';dark='11253b'
milk='fffef6';snow='ebf3ff';steel='a8bbd6';fire='ff572e';orange='ff7937';red='bd3631';pine='106257';jade='16af79';leaf='7de459';mint='c1fc7a';gold='ffd258'
bone='head'
# jaw, cranium and ears
loft(skin,[(944,38,36,0,50),(958,82,80,0,40),(993,144,133,0,28),(1042,185,173,0,10),(1116,198,181),(1200,195,179),(1270,166,154),(1325,90,90)],36,.91)
orb(hair,(0,1154,-57),(218,219,168),24,14)
for s in (-1,1):
 orb(skin,(s*194,1076,3),(37,50,29))
 orb(tan,(s*206,1076,20),(16,28,12))
 orb(skin,(s*205,1064,29),(11,11,5),10,6)
 spike(hair,(s*157,1190,87),(s*179,1061,82),34,39)
 for j in range(3):spike(hair,(s*(166-26*j),1090,-75-36*j),(s*(224-44*j),1023-31*j,-133-29*j),43,41)
 # eyes, upper lash, iris and highlights
 r=rot(y=s*19,z=s*-4)
 o=V(s*85,1098,166)
 def eye(c,offset,size):orb(c,o+r@offset,size,18,12,1,r)
 eye(ink,[0,4,0],[43,64,14]);eye(milk,[0,-2,2],[41,59,15])
 eye(ink,[-s*6,1,13],[25,51,9]);eye('207175',[-s*6,-8,17],[20,38,7])
 eye(dark,[-s*6,10,20],[17,34,6]);eye(milk,[-s*6-7,25,26],[8,12,3])
 eye('89ffcc',[-s*6+5,-27,23],[6,5,3])
 line(hair,[(s*45,1165,183),(s*82,1186,170),(s*120,1187,147)],6)
 orb('f79e71',(s*128,1047,143),(20,6,3),12,7,1,rot(y=s*41))
orb(skin,(0,1066,182),(9,9,10),10,7)
line('842f32',[(-44,1029,176),(-28,1023,178),(-10,1021,179),(13,1022,179),(34,1028,177),(46,1035,176)],3.6)
# fitted visor band and asymmetric swept crown
loft(snow,[(1155,188,183,0,-12),(1220,223,213,0,-12),(1307,230,224,0,-19),(1380,206,211,0,-34),(1441,164,179,-5,-48),(1482,100,119,-9,-64),(1501,43,61,-14,-77),(1506,3,6,-14,-79)],32)
for s in (-1,1):
 spike(snow,(s*136,1302,-127),(s*271,1302,-267),104,86)
 spike(snow,(s*95,1263,-146),(s*175,1125,-295),97,101)
spike(snow,(-12,1405,-96),(-99,1554,-199),113,116)
spike(snow,(40,1361,-137),(89,1440,-336),121,108)
spike(snow,(0,1263,-157),(4,1193,-333),104,98)
# arcing contrast trim
def band(c,rows):
 a=np.arange(48)*pi/24
 p=[]
 for y,w,d in rows:
  p.append(np.stack([w*np.sin(a),y+53*np.cos(a)+14*np.cos(2*a),-9+d*np.cos(a)],1))
 surf(c,np.array(p),False)
band(ink,[(1131,216,211),(1142,222,215),(1254,241,231),(1263,233,226)])
band(jade,[(1141,224,217),(1150,228,221),(1247,241,232),(1257,237,230)])
band(leaf,[(1154,229,223),(1161,232,225),(1243,243,235),(1252,241,233)])
# Twin ridge patch
orb(pine,(0,1270,218),(66,48,13),22,10,.68)
line(mint,[(-43,1260,229),(-16,1287,232),(6,1265,232),(24,1283,232),(42,1264,229)],7)
orb(gold,(23,1299,231),(8,8,4),10,6)
bone='body'
loft(skin,[(844,86,79),(989,78,79)])
loft(ink,[(551,159,111),(585,171,115),(694,153,112),(814,184,121),(870,169,102),(910,86,75)],24,.84)
loft(fire,[(708,165,116),(794,186,125),(860,178,116),(887,136,94),(906,93,76)],24,.84)
loft(ink,[(870,100,84),(888,115,98),(953,132,110)],22)
loft(orange,[(935,130,110),(955,135,114),(963,132,109)],24)
loft(pants,[(475,160,91),(499,175,112),(560,163,111),(580,154,107)],20,.76)
loft(dark,[(551,166,115),(576,171,119)],20,.8)
for s in [-1,1]:
 orb(fire,(s*126,658,1),(42,92,91),16,10,.6)
line(ink,[(0,575,116),(0,690,115),(0,819,127),(0,899,94),(0,951,113)],5)
rod(gold,(0,875,110),(0,916,112),9)
# side sling, over shoulder webbing
orb(pine,(3,719,-164),(182,189,92),24,14,.79,rot(z=30))
orb(jade,(6,722,-184),(175,175,90),24,14,.75,rot(z=30))
orb(pine,(16,703,-239),(142,109,48),20,12,.73,rot(z=30))
orb(leaf,(17,708,-244),(137,102,49),20,12,.72,rot(z=30))
line(pine,[(-91,707,-274),(-38,684,-294),(36,648,-289),(105,614,-255)],6)
rod(gold,(86,635,-279),(94,609,-279),8)
def strap(pts,width,c):
 pts=np.array(pts,float)
 for _ in range(2):
  pts=np.vstack([pts[0],np.stack([pts[:-1]*.75+pts[1:]*.25,pts[:-1]*.25+pts[1:]*.75],1).reshape(-1,3),pts[-1]])
 a=np.arange(12)*pi/6
 rings=[]
 for i,p in enumerate(pts):
  v=unit(pts[min(i+1,len(pts)-1)]-pts[max(i-1,0)])
  normal=unit((p-[0,735,0])*[.5,.58,1.3])
  x=unit(np.cross(v,normal));z=np.cross(x,v)
  rings.append(p+x*width*signed(np.sin(a),.38)[:,None]+z*11*signed(np.cos(a),.38)[:,None])
 surf(c,np.array(rings))
strap([(-123,835,-159),(-120,885,-85),(-123,905,-15),(-121,897,56),(-105,859,110),(-51,786,136),(28,698,126),(94,625,109),(144,583,83),(167,569,39),(171,571,-32),(155,591,-85),(133,632,-159)],32,leaf)
orb(pine,(-55,791,147),(36,34,8),12,8,.35,rot(z=40))
orb(gold,(-55,791,154),(23,19,6),12,8,.35,rot(z=40))
for s in (-1,1):
 bone='arm'+str(s)
 loft(shade,[(-170,61,65),(-151,70,72),(-35,80,78),(5,71,69),(34,49,54),(46,23,26)],16)
 loft(ink,[(-165,68,70),(-137,71,74)],16)
 loft(fire,[(-149,71,74),(-139,72,75)],16)
 orb(skin,(0,-165,0),(50,61,52))
 bone='fore'+str(s)
 loft(skin,[(-167,39,42),(-60,51,52),(0,48,48),(17,35,35)],14)
 loft(ink,[(-180,54,55),(-167,58,58),(-89,55,56),(-79,51,54)],16)
 loft(jade,[(-159,59,59),(-113,57,58)],16)
 loft(leaf,[(-141,60,61),(-120,59,60)],16)
 if s==1:
  orb(ink,(54,-128,0),(18,50,45),14,9,.59)
  orb(gold,(70,-128,0),(9,33,30),12,8,.54)
  orb(pine,(77,-128,0),(6,25,22),12,8,.55)
 orb(red,(0,-205,0),(55,64,61),14,10,.8)
 orb(fire,(s*19,-209,1),(44,48,63),12,9,.72)
 for j in range(4):orb(skin,(-9,-241,36-j*24),(35,31-(j==3)*9,16),10,7)
 orb(skin,(-s*36,-208,40),(23,36,26),12,8,.9,rot(x=20))
 bone='thigh'+str(s)
 loft(pants,[(-239,91,97),(-225,97,102),(-75,91,99),(-23,91,100),(30,80,91)],18,.79)
 loft(shade,[(-243,96,102),(-219,99,105)],18,.79)
 orb(lite,(s*87,-114,2),(11,86,47),12,8,.52)
 orb(shade,(s*95,-126,1),(10,56,46),12,8,.5)
 orb(orange,(s*106,-98,1),(5,7,29),10,6,.5)
 bone='shin'+str(s)
 loft(ink,[(-196,48,51),(-164,58,59),(-79,59,64),(0,66,67),(40,60,63)],16)
 loft(shade,[(-177,56,59),(-159,63,64),(-137,54,56)],16)
 bone='shoe'+str(s)
 loft(ink,[(-86,70,115,0,32),(-74,80,130,0,32),(-49,82,131,0,32)],20,.72)
 loft(milk,[(-64,82,132,0,32),(-44,83,133,0,32),(-32,80,128,0,32)],20,.72)
 loft(fire,[(-34,81,129,0,32),(-7,80,119,0,27),(10,75,92,0,8),(41,64,73,0,-5)],20,.75)
 loft(pine,[(19,71,76,0,-4),(43,70,75,0,-4)],16)
 loft(leaf,[(32,73,78,0,-3),(57,70,74,0,-3)],16)
 orb(ink,(0,-21,113),(73,28,51),16,8,.8)
 for j in range(2):rod(mint,(-44,21-j*12,83+j*18),(44,21-j*12,83+j*18),9)
