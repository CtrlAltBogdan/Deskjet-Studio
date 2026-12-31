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
missing=sorted(used-set(labels))
assert not missing,('labels missing',missing)
print(len(labels),'labels,',len(used),'used directly')
