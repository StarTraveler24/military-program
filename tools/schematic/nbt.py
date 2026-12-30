import gzip,struct,io
# lossless NBT: values are (tag, payload); compounds are lists of [name, tag, payload]
class R:
    def __init__(s,b): s.b=b; s.i=0
    def u(s,f):
        v=struct.unpack_from('>'+f,s.b,s.i)[0]; s.i+=struct.calcsize('>'+f); return v
    def st(s):
        n=s.u('H'); v=s.b[s.i:s.i+n]; s.i+=n; return v.decode('utf-8','surrogateescape')
    def p(s,t):
        if t in(1,2,3,4,5,6): return s.u('_bhiqfd'[t])
        if t==7: n=s.u('i'); v=s.b[s.i:s.i+n]; s.i+=n; return v
        if t==8: return s.st()
        if t==9:
            e=s.u('b'); n=s.u('i'); return [e,[s.p(e) for _ in range(n)]]
        if t==10:
            o=[]
            while 1:
                e=s.u('b')
                if e==0: return o
                nm=s.st(); o.append([nm,e,s.p(e)])
        if t==11: n=s.u('i'); return [s.u('i') for _ in range(n)]
        if t==12: n=s.u('i'); return [s.u('q') for _ in range(n)]
        raise Exception(t)
def load(fn):
    r=R(gzip.open(fn).read()); t=r.u('b'); nm=r.st(); return nm,r.p(t)
def _s(o,x): b=x.encode('utf-8','surrogateescape'); o.write(struct.pack('>H',len(b))+b)
def _w(o,t,v):
    if t in(1,2,3,4,5,6): o.write(struct.pack('>'+'_bhiqfd'[t],v))
    elif t==7: o.write(struct.pack('>i',len(v))+v)
    elif t==8: _s(o,v)
    elif t==9:
        o.write(struct.pack('>bi',v[0],len(v[1])))
        for x in v[1]: _w(o,v[0],x)
    elif t==10:
        for n,e,x in v: o.write(struct.pack('>b',e)); _s(o,n); _w(o,e,x)
        o.write(b'\0')
    else:
        o.write(struct.pack('>i',len(v)))
        for x in v: o.write(struct.pack('>'+('i' if t==11 else 'q'),x))
def dumps(nm,root):
    o=io.BytesIO(); o.write(b'\n'); _s(o,nm); _w(o,10,root); return o.getvalue()
def save(fn,nm,root):
    with open(fn,'wb') as f:
        with gzip.GzipFile('', 'wb', 9, f, mtime=0) as g: g.write(dumps(nm,root))
def get(c,n,d=None):
    for a,t,v in c:
        if a==n: return v
    return d
def simp(t,v):
    if t==10: return {n:simp(e,x) for n,e,x in v}
    if t==9: return [simp(v[0],x) for x in v[1]]
    return v
