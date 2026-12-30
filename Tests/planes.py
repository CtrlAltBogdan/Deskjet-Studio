"""Count set raster bits per plane in Gutenprint Deskjet mode 2 output."""
import re,sys,pathlib
for path in sys.argv[1:]:
 data=pathlib.Path(path).read_bytes()
 assert b'\x1b*b2M' in data
 N=4 if b'\x1b*r-4U' in data else 1
 totals=[0]*N
 pos=data.index(b'\x1b*r1A')+5
 plane=0
 while True:
  m=re.search(rb'\x1b\*b(\d+)([VW])',data[pos:])
  if not m:break
  pos+=m.end()
  end=pos+int(m[1])
  while pos<end:
   a=data[pos];pos+=1
   if a<128:
    totals[plane]+=sum(bin(x).count('1') for x in data[pos:pos+a+1]);pos+=a+1
   elif a>128:
    totals[plane]+=(257-a)*bin(data[pos]).count('1');pos+=1
  assert pos==end
  plane+=1
  if m[2]==b'W':
   assert plane==N
   plane=0
 print(path,totals)
