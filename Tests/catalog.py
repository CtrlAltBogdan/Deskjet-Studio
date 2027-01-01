"""Checks capabilities.json: complete records, honest statuses, no private data."""
import json,re,collections
text=open('capabilities.json',encoding='utf-8').read()
data=json.loads(text)
STATUS={'source','ready','verified','refused','nodata','unsupported'}
KEYS={'id','group','daily','title','purpose','sources','transport','direction','scope','conditions','consumes','reply','timeout','stop','status','date','note'}
ids=[x['id'] for x in data['items']]
assert len(ids)==len(set(ids)),'duplicate id'
for x in data['items']:
    assert set(x)==KEYS,(x['id'],set(x)^KEYS)
    assert x['status'] in STATUS,x['id']
    assert set(x['title'])=={'en','ru','uk','de'},x['id']
    for k in ('purpose','conditions','stop','note'):assert set(x[k])=={'en','ru'} and all(x[k].values()),(x['id'],k)
    assert x['sources'] and all(s['url'].startswith('https://') and s['ref'] for s in x['sources']),x['id']
    assert re.fullmatch(r'\d{4}-\d\d-\d\d',x['date']),x['id']
    # Everyday features must be usable or at least ready.
    if x['daily']:assert x['status'] in ('ready','verified'),x['id']
assert not re.search(r'SN:|serial=|/Users/',text),'private data'
print(dict(collections.Counter(x['status'] for x in data['items'])))
labels={}
for n,line in enumerate(open('labels',encoding='utf-8'),1):
    f=line.rstrip('\n').split('|')
    if len(f)==1:continue
    assert len(f) in (4,5),(n,line)
    assert f[0] not in labels,('duplicate label',f[0])
    labels[f[0]]=f
import glob
used=set()
for p in glob.glob('*.swift'):used|=set(re.findall(r'\bt\("([^"\\]+)"\)',open(p,encoding='utf-8').read()))
# Keys that reach t() through arrays and conditions.
used|={'cap '+x for x in STATUS}
for name in ('Engineer.swift','Native.swift'):
    body=open(name,encoding='utf-8').read()
    for block in re.findall(r'(?:trialResults|static let tabs|static let steps) = \[(.*?)\]',body,re.S):
        keys=re.findall(r'"([^"]+)"',block);used|=set(keys)
        if 'Trial good' in keys:used|={k+' next' for k in keys}
for p in glob.glob('*.swift'):
    for a,b in re.findall(r'\bt\([^()"\n]*\? "([^"]+)" : "([^"]+)"\)',open(p,encoding='utf-8').read()):used|={a,b}
# Keys built from ids.
used|={'Modern','Classic','Personal'}
art=open('Art.swift',encoding='utf-8').read()
for name in ('scenes','frames'):used|={'art '+x for x in re.findall(r'"(\w+)"',re.search('static let '+name+r' = \[(.*?)\]',art,re.S).group(1))}
used|={'group '+x for x in json.load(open('letters.json',encoding='utf-8'))['groups']}
used|={'post '+x+y for x in ('de','ru','free') for y in ('',' note')}
used|={f'{a} {i}{b}' for a,n in (('Load',range(1,6)),('Tray',(4,5))) for i in n for b in ('',' text')}
studio=open('Studio.swift',encoding='utf-8').read()
used|=set(re.findall(r'"([^"]+)"',re.search(r'let sections = \[(.*?)\n\]',studio,re.S).group(1)))|set(re.findall(r'\("([^"]+)", \[',re.search(r'let areas = (.*)',studio).group(1)))
for block in re.findall(r't\(\[((?:"[^"]+",? ?)+)\]\[',''.join(open(p,encoding='utf-8').read() for p in glob.glob('*.swift'))):used|={k for k in re.findall(r'"([^"]+)"',block) if len(k)>1}
topics=set(re.findall(r'^@(\w+)\|',open('help.txt',encoding='utf-8').read(),re.M))
asked=set()
for p in glob.glob('*.swift'):
    body=open(p,encoding='utf-8').read()
    asked|=set(re.findall(r'HelpMark\("(\w+)"\)',body))|set(re.findall(r'Asked\(.*, "(\w+)"\)',body))|set(re.findall(r'option\("\w+", "(\w+)"\)',body))
asked|=set(re.findall(r'\("(?:Stp\w+|Resolution|ColorModel)", "(\w+)"\)',studio))
assert asked==topics,('help topics',asked^topics)
missing=sorted(used-set(labels))
assert not missing,('labels missing',missing)
print(len(labels),'labels,',len(used),'used directly')
