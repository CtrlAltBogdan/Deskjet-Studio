import json,pathlib
root=pathlib.Path('Deskjet Studio.app/Contents/Resources')
entries={}
for line in open('labels'):
 fields=line.strip().split('|')
 if len(fields)==1:continue
 assert len(fields) in (4,5),fields
 entries[fields[0]]=fields[1:] if len(fields)==5 else fields
for i,lang in enumerate(['en','ru','uk','de']):
 path=root/(lang+'.lproj')
 path.mkdir(exist_ok=True)
 def q(x):return json.dumps(x,ensure_ascii=False)
 (path/'Localizable.strings').write_text(''.join(f'{q(k)} = {q(v[i])};\n' for k,v in entries.items()))
