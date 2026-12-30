import ast,struct,pathlib
root=pathlib.Path("Upstream/hplip-3.26.6")
def to_bytes_utf8(x):return x.encode('utf8')
for file in ['base/pml.py','prnt/pcl.py']:
 for n in ast.parse((root/file).read_text()).body:
  if (isinstance(n,ast.FunctionDef) and n.name in ['buildPMLSetPacket','buildEmbeddedPMLSetPacket','buildPCLCmd','buildEmbeddedPML','buildEmbeddedPML2']) or (isinstance(n,ast.Assign) and getattr(n.targets[0],'id',None) in ['TYPE_ENUMERATION','TYPE_SIGNED_INTEGER','TYPE_COLLECTION','TYPE_OBJECT_IDENTIFIER','SET_REQUEST','ESC','RESET','UEL','PJL_ENTER_LANG','PJL_BEGIN_JOB','PJL_END_JOB']):
   exec(compile(ast.Module(body=[n],type_ignores=[]),file,'exec'))
for n in (100,200,300,1100):
 data=buildEmbeddedPMLSetPacket("1.1.5.2" if n==1100 else "1.4.1.5.1.1",n,TYPE_ENUMERATION)
 packet=(buildEmbeddedPML if n==1100 else buildEmbeddedPML2)(buildPCLCmd('&','b','W',data))
 assert packet==pathlib.Path(f"Tests/{n}.prn").read_bytes()
 print(n,len(packet),"OK")
