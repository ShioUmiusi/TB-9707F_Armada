"""Repack an unsigned TB-9707F Android v2 image. Keep kernel, DTB and firmware."""
from pathlib import Path
import gzip, hashlib, struct, sys

template, init, output = map(Path, sys.argv[1:])
sha = lambda b: hashlib.sha256(b).hexdigest()
align = lambda n: (n+4095) & ~4095
def unpack(b):
    assert b[:8] == b'ANDROID!'
    k, _, r, _, second, _, _, page, version = struct.unpack_from('<9I', b, 8)
    assert (second,page,version)==(0,4096,2) and not any(b[1632:1644])
    start=page+align(k)
    pos=start+align(r)
    d=struct.unpack_from('<I', b,1648)[0]
    assert len(b)==pos+align(d) and not any(b[pos+d:])
    return b[:page],b[page:page+k],b[start:start+r],b[pos:pos+d]
def imageid(k,r,d):
    return hashlib.sha1(b''.join(x+struct.pack('<I',len(x)) for x in (k,r,b'',b'',d))).digest().ljust(32,b'\0')
def entries(c):
    i=0
    while True:
        assert c[i:i+6]==b'070701'
        n=int(c[i+94:i+102],16)
        size=int(c[i+54:i+62],16)
        name=c[i+110:i+109+n]
        s=(i+110+n+3)&~3
        e=(s+size+3)&~3
        yield name,i,s,e,c[s:s+size]
        if name==b'TRAILER!!!':
            assert not any(c[e:])
            break
        i=e
base=template.read_bytes()
h,k,rd,d=unpack(base)
assert h[576:608]==imageid(k,rd,d)
c=gzip.decompress(rd)
j=init.read_bytes()
assert j[:6]==b'\x7fELF\x02\x01' and j[18:20]==b'\xb7\0'
[(_,i,s,e,old)]=[x for x in entries(c) if x[0]==b'init']
new=c[:i+54]+b'%08x'%len(j)+c[i+62:s]+j+bytes(-len(j)%4)+c[e:]
new+=bytes(-len(new)%512)
r=gzip.compress(new,mtime=0,compresslevel=9)
header=bytearray(h)
struct.pack_into('<I',header,16,len(r))
header[576:608]=imageid(k,r,d)
out=bytes(header)+b''.join(x.ljust(align(len(x)),b'\0') for x in [k,r,d])
assert len(out)<100663296
output.write_bytes(out)
output.with_suffix('.cpio.gz').write_bytes(r)
hh,kk,rr,dd=unpack(output.read_bytes())
assert (kk,dd)==(k,d) and hh[576:608]==imageid(kk,rr,dd)
assert hh[:16]+hh[20:576]+hh[608:]==h[:16]+h[20:576]+h[608:]
assert [(n,j if n==b'init' else data) for n,_,_,_,data in entries(c)]==[(n,data) for n,_,_,_,data in entries(gzip.decompress(rr))]
for name,data in [('base',base),('Image',gzip.decompress(k)),('dtb',dd),('init',j),('ramdisk',rr),('boot',out)]:
    print(name,len(data),sha(data))
