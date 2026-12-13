import sys
a=open(sys.argv[1]).read().split('\n'); b=open(sys.argv[2]).read().split('\n')
d=[(x,y) for x,y in zip(a,b) if x!=y]
if d or len(a)!=len(b):
    print("DIFERENCAS (ref | rtl):", d[:8]); sys.exit(1)
