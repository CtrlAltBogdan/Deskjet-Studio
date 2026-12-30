from pathlib import Path
import re,hashlib,collections
root=Path('Upstream/hplip-3.26.6')
key=re.compile(rb'(?i)deskjet[ _-]?980c|C6500A|OID_AUTO_ALIGNMENT|OID_CLEAN|parseSStatus|buildEmbeddedPML|GET_DEVICE_ID|Paper.Stall|linefeed.calibration|\broller\b')
groups=collections.Counter()
with open('Tests/inventory.tsv','w') as f:
 print('path','bytes','sha256','references',sep='\t',file=f)
 for p in sorted(root.rglob('*')):
  if p.is_file():
   b=p.read_bytes()
   rel=p.relative_to(root)
   groups[rel.parts[0] if len(rel.parts)>1 else '.']+=1
   refs=sorted(set(x.decode('latin1') for x in key.findall(b))) if b'\x00' not in b else []
   print(rel,len(b),hashlib.sha256(b).hexdigest(),','.join(refs),sep='\t',file=f)
print(sum(groups.values()),groups)
